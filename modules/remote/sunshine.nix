# Sunshine game-stream host: optionised glue around nixpkgs' services.sunshine.
#
# nixpkgs already declares the upstream option tree
# (services.sunshine.{enable,package,openFirewall,capSysAdmin,autoStart,
# settings,applications}).  This module adds the host wiring on the same tree:
#
#   * KMS capture: the one capture backend that works in both Wayland and X11
#     sessions and does not depend on the desktop environment.  Needs
#     CAP_SYS_ADMIN (nixpkgs' capSysAdmin wrapper) and nvidia_drm.modeset=1 on
#     NVIDIA (hardware.nvidia.modesetting.enable).
#   * virtualDisplay: a permanent fake monitor made from an EDID on a spare
#     DRM connector.  KMS only enumerates outputs that are lit; when the real
#     monitor is switched off or unplugged the desktop still has a lit output,
#     so streaming keeps working.  This is kernel/DRM level and therefore
#     independent of the desktop (KDE Plasma, GNOME, ...).
#   * keepAwake: a user service holding the standard desktop idle inhibitors
#     while Sunshine runs, so the compositor does not blank the outputs
#     (including the virtual one) on the idle timeout.
#   * Desktop and Steam Big Picture entries in apps.json.
{
    config,
    lib,
    pkgs,
    ...
}: let
    cfg = config.services.sunshine;
    vd = cfg.virtualDisplay;

    keepAwakePython = pkgs.python3.withPackages (ps: [ ps.dbus-python ]);

    # Headless idle inhibitor.  It walks the inhibition interfaces the common
    # desktops expose (the same set caffeine-ng uses), then falls back to
    # logind and X11 DPMS.  Everything is best-effort: an interface that is
    # missing or fails is logged and skipped.
    keepAwake = pkgs.writeScriptBin "sunshine-keep-awake" ''
        #!${keepAwakePython}/bin/python3
        import os
        import signal
        import subprocess
        import time

        import dbus

        APP = "sunshine"
        REASON = "Sunshine game streaming host"
        RUNNING = True


        def stop(_signum, _frame):
            global RUNNING
            RUNNING = False


        signal.signal(signal.SIGTERM, stop)
        signal.signal(signal.SIGINT, stop)


        def main():
            releases = []
            procs = []

            try:
                bus = dbus.SessionBus()
                names = set(bus.list_names())
            except Exception as err:
                print(f"sunshine-keep-awake: no session bus ({err})", flush=True)
                bus = None
                names = set()

            if bus is not None:
                # org.freedesktop.ScreenSaver: Cinnamon, MATE, XFCE, KDE.
                if "org.freedesktop.ScreenSaver" in names:
                    try:
                        obj = dbus.Interface(
                            bus.get_object("org.freedesktop.ScreenSaver", "/ScreenSaver"),
                            "org.freedesktop.ScreenSaver",
                        )
                        cookie = obj.Inhibit(APP, REASON)
                        releases.append(lambda o=obj, c=cookie: o.UnInhibit(c))
                        print("sunshine-keep-awake: org.freedesktop.ScreenSaver", flush=True)
                    except Exception as err:
                        print(f"sunshine-keep-awake: org.freedesktop.ScreenSaver failed: {err}", flush=True)

                # org.gnome.SessionManager: GNOME.  Flags: 4 = suspend, 8 = idle.
                if "org.gnome.SessionManager" in names:
                    try:
                        obj = dbus.Interface(
                            bus.get_object("org.gnome.SessionManager", "/org/gnome/SessionManager"),
                            "org.gnome.SessionManager",
                        )
                        cookie = obj.Inhibit(APP, dbus.UInt32(0), REASON, dbus.UInt32(12))
                        releases.append(lambda o=obj, c=cookie: o.UnInhibit(c))
                        print("sunshine-keep-awake: org.gnome.SessionManager", flush=True)
                    except Exception as err:
                        print(f"sunshine-keep-awake: org.gnome.SessionManager failed: {err}", flush=True)

                if "org.mate.ScreenSaver" in names:
                    try:
                        obj = dbus.Interface(
                            bus.get_object("org.mate.ScreenSaver", "/org/mate/ScreenSaver"),
                            "org.mate.ScreenSaver",
                        )
                        cookie = obj.Inhibit(APP, REASON)
                        releases.append(lambda o=obj, c=cookie: o.UnInhibit(c))
                        print("sunshine-keep-awake: org.mate.ScreenSaver", flush=True)
                    except Exception as err:
                        print(f"sunshine-keep-awake: org.mate.ScreenSaver failed: {err}", flush=True)

                # XDG Desktop Portal Inhibit (flags 8 = idle).  Backends map it
                # to GNOME/KDE/Cinnamon (xdg-desktop-portal-xapp) inhibition.
                if "org.freedesktop.portal.Desktop" in names:
                    try:
                        portal = dbus.Interface(
                            bus.get_object(
                                "org.freedesktop.portal.Desktop",
                                "/org/freedesktop/portal/desktop",
                            ),
                            "org.freedesktop.portal.Inhibit",
                        )
                        options = dbus.Dictionary(
                            {
                                "reason": dbus.String(REASON, variant_level=1),
                                "handle_token": dbus.String(
                                    f"sunshine_keep_awake_{os.getpid()}", variant_level=1
                                ),
                            },
                            signature="sv",
                        )
                        handle = portal.Inhibit("", dbus.UInt32(8), options)
                        request = dbus.Interface(
                            bus.get_object("org.freedesktop.portal.Desktop", handle),
                            "org.freedesktop.portal.Request",
                        )
                        releases.append(request.Close)
                        print("sunshine-keep-awake: org.freedesktop.portal.Inhibit", flush=True)
                    except Exception as err:
                        print(f"sunshine-keep-awake: portal Inhibit failed: {err}", flush=True)

            # logind: idle + sleep inhibitor, independent of the desktop.
            try:
                proc = subprocess.Popen(
                    [
                        "${config.systemd.package}/bin/systemd-inhibit",
                        "--what=idle:sleep",
                        "--who=" + APP,
                        "--why=" + REASON,
                        "--mode=block",
                        "${pkgs.coreutils}/bin/sleep",
                        "infinity",
                    ],
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                )
                procs.append(proc)
                releases.append(proc.terminate)
                print("sunshine-keep-awake: systemd-logind", flush=True)
            except Exception as err:
                print(f"sunshine-keep-awake: systemd-inhibit failed: {err}", flush=True)

            # X11: switch off the X server's own screensaver and DPMS timers.
            # Skipped on Wayland so a stray XWayland DISPLAY is left alone.
            if os.environ.get("DISPLAY") and not os.environ.get("WAYLAND_DISPLAY"):
                xset = "${pkgs.xset}/bin/xset"
                try:
                    if subprocess.run([xset, "s", "off", "-dpms"]).returncode == 0:
                        releases.append(lambda: subprocess.run([xset, "s", "on", "+dpms"]))
                        print("sunshine-keep-awake: X11 DPMS off", flush=True)
                    else:
                        print("sunshine-keep-awake: xset failed", flush=True)
                except Exception as err:
                    print(f"sunshine-keep-awake: xset failed: {err}", flush=True)

            while RUNNING:
                time.sleep(1)

            for release in reversed(releases):
                try:
                    release()
                except Exception:
                    pass
            for proc in procs:
                try:
                    proc.terminate()
                except Exception:
                    pass


        if __name__ == "__main__":
            main()
    '';

    steamBin = "${config.programs.steam.package}/bin/steam";
    setsidBin = "${pkgs.util-linux}/bin/setsid";
in {
    options.services.sunshine = {
        virtualDisplay = {
            enable = lib.mkEnableOption "a permanent virtual monitor (EDID on a spare DRM connector) so KMS capture works with the real display off";

            connector = lib.mkOption {
                type = lib.types.str;
                example = "DP-3";
                description = ''
                    DRM connector the virtual monitor appears on, e.g. "DP-3" or
                    "HDMI-A-2".  Must be a free output on the GPU; list the
                    current connectors with:

                        for p in /sys/class/drm/card*-*/status; do
                          c=$(basename "$(dirname "$p")")
                          echo "''${c#*-}: $(cat "$p")"
                        done

                    On the workstation the Radeon iGPU is blacklisted
                    (`boot.blacklistedKernelModules = [ "amdgpu" ]`), so only
                    the RTX 5090 registers DRM connectors — the listing above
                    shows just that card's outputs.

                    The connector is force-enabled (`video=<connector>:e`) and
                    given the EDID below (needed on the NVIDIA proprietary
                    driver, which silently ignores `drm.edid_firmware` alone).
                    The desktop then sees a monitor that is always connected.
                '';
            };

            edidName = lib.mkOption {
                type = lib.types.str;
                default = "sunshine";
                description = ''
                    Name of the generated EDID firmware file
                    (`edid/<edidName>.bin`).  edid-generator limits this to 12
                    characters and also uses it as the timing name.
                '';
            };

            modeline = lib.mkOption {
                type = lib.types.str;
                default = "148.50 1920 2008 2052 2200 1080 1084 1089 1125 +hsync +vsync";
                example = "241.50 2560 2608 2640 2720 1440 1443 1448 1481 +hsync -vsync";
                description = ''
                    XFree86 modeline (without the leading `Modeline "<name>"`)
                    of the virtual monitor's preferred mode.  The default is
                    standard 1920x1080@60 (CEA-861).  Generate others with
                    `cvt <w> <h> <fps>` and drop the name column.
                '';
            };
        };

        keepAwake.enable = lib.mkOption {
            type = lib.types.bool;
            default = true;
            description = ''
                Hold the standard desktop idle inhibitors while Sunshine is
                running (org.freedesktop.ScreenSaver, org.gnome.SessionManager,
                org.mate.ScreenSaver, xdg-desktop-portal Inhibit, logind idle and
                sleep, X11 DPMS).  Without this the compositor blanks every
                output after the idle timeout, including the virtual monitor,
                and KMS capture finds no lit display.  Manual locking still
                works; only automatic idle blanking is inhibited.
            '';
        };

        keepAwake.package = lib.mkOption {
            type = lib.types.package;
            readOnly = true;
            default = keepAwake;
            description = "The generated sunshine-keep-awake user service executable.";
        };

        steam.enable = lib.mkOption {
            type = lib.types.bool;
            default = config.programs.steam.enable;
            defaultText = lib.literalExpression "config.programs.steam.enable";
            description = ''
                Expose a "Steam Big Picture" application entry.  Derived from
                programs.steam.enable by default.
            '';
        };
    };

    config = lib.mkIf cfg.enable (lib.mkMerge [
        {
            services.sunshine = {
                capSysAdmin = lib.mkDefault true;
                openFirewall = lib.mkDefault true;

                # KMS is the only backend shared by Wayland and X11 sessions on
                # every desktop environment.  Auto-probing would pick wlr/kwin/
                # portal/x11 depending on the session, or fail when the display
                # was off at startup.
                settings = {
                    capture = lib.mkDefault "kms";

                    # The web UI is opened via the host's name/IP, not
                    # localhost.  CSRF protection only pre-allows localhost
                    # origins, so whitelist the host's own names here; a host
                    # can override this to add its IP or other names.
                    csrf_allowed_origins = lib.mkDefault "https://${config.networking.hostName},https://${config.networking.hostName}.local";
                };

                applications.apps =
                    [{ name = "Desktop"; }]
                    ++ lib.optional cfg.steam.enable {
                        name = "Steam Big Picture";
                        detached = [
                            "${setsidBin} ${steamBin} steam://open/bigpicture"
                        ];
                        "prep-cmd" = [
                            { undo = "${setsidBin} ${steamBin} steam://close/bigpicture"; }
                        ];
                    };
            };

            assertions = [
                {
                    assertion =
                        !(lib.elem "nvidia" config.services.xserver.videoDrivers)
                        || config.hardware.nvidia.modesetting.enable;
                    message = "services.sunshine: KMS capture on NVIDIA needs nvidia_drm.modeset=1 (hardware.nvidia.modesetting.enable = true).";
                }
            ];
        }

        (lib.mkIf vd.enable {
            hardware.display.edid.modelines.${vd.edidName} = vd.modeline;
            hardware.display.outputs.${vd.connector} = {
                edid = "${vd.edidName}.bin";
                mode = "e";
            };
        })

        (lib.mkIf cfg.keepAwake.enable {
            systemd.user.services.sunshine-keep-awake = {
                description = "Inhibit idle screen blanking while Sunshine is available";
                wantedBy = ["graphical-session.target"];
                partOf = ["graphical-session.target"];
                wants = ["graphical-session.target"];
                after = ["graphical-session.target"];

                serviceConfig = {
                    ExecStart = "${keepAwake}/bin/sunshine-keep-awake";
                    Restart = "on-failure";
                    RestartSec = "5s";
                };
            };
        })
    ]);
}
