{
    pkgs,
    ...
}: {
    services = {
        desktopManager.cinnamon.enable = true;
        displayManager.defaultSession = "cinnamon-wayland";

        # The greeter itself runs on X11; the session it starts is Wayland.
        xserver = {
            enable = true;
            displayManager.lightdm.enable = true;
            xkb.layout = "de";
            xkb.variant = "";
        };
    };

    # Run Electron/Chromium apps (VS Code, Discord) natively on Wayland.
    environment.sessionVariables.NIXOS_OZONE_WL = "1";
}
