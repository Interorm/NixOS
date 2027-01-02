# Windows-11-like KDE Plasma: Fluent icons/GTK theme, Bibata cursor, Inter font.
# The kdeglobals keys below are re-applied on every rebuild (GUI changes to
# these keys are overwritten; everything else stays as configured in the GUI).
{
    pkgs,
    ...
}: let
    gtkTheme = "Fluent-Light";
    iconTheme = "Fluent";
    cursorTheme = "Bibata-Modern-Ice";
    cursorSize = 24;
in {
    home.pointerCursor = {
        enable = true;
        package = pkgs.bibata-cursors;
        name = cursorTheme;
        size = cursorSize;
        gtk.enable = true;
        x11.enable = true;
    };

    services.displayManager.autoLogin = {
        enable = true;
        user = "karl";
    };


    # GTK apps (Firefox, …) read these; Plasma reads kdeglobals below.
    gtk = {
        enable = true;
        theme = {
            package = pkgs.fluent-gtk-theme;
            name = gtkTheme;
        };
        iconTheme = {
            package = pkgs.fluent-icon-theme;
            name = iconTheme;
        };
        font = {
            package = pkgs.inter;
            name = "Inter";
            size = 10;
        };
        gtk3.extraConfig = {
            "gtk-decoration-layout" = ":minimize,maximize,close";
        };
    };

    fonts.fontconfig.enable = true;
    home.packages = with pkgs; [
        kdePackages.kate
        inter
        jetbrains-mono
        noto-fonts
    ];

    # Plasma reads icons and fonts from kdeglobals.
    xdg.configFile."kdeglobals".text = ''
        [General]
        font=Inter,10,-1,5,50,0,0,0,0,0
        fixed=JetBrains Mono,10,-1,5,50,0,0,0,0,0

        [Icons]
        Theme=${iconTheme}

        [WM]
        activeFont=Inter,10,-1,5,75,0,0,0,0,0
    '';
}
