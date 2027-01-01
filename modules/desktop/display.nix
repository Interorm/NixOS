{
    pkgs,
    ...
}: {
    services = {
        desktopManager.plasma6.enable = true;
        displayManager.sddm = {
            enable = true;
            wayland.enable = true;
        };

        # Fallback for X11
        xserver = {
            enable = true;
            xkb.layout = "de";
            xkb.variant = "";
        };
    };

    environment.plasma6.excludePackages = with pkgs.kdePackages; [
        qrca
        elisa
    ];

    # Run Electron/Chromium apps (VS Code, Discord) natively on Wayland.
    environment.sessionVariables.NIXOS_OZONE_WL = "1";
}
