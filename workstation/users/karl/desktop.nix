# Windows-11-like Cinnamon: centred taskbar, Fluent theme, buttons on the right.
# These keys are re-applied on every rebuild, overriding changes made in the GUI.
{
    pkgs,
    lib,
    ...
}: let
    inherit (lib.hm.gvariant) mkTuple;

    gtkTheme = "Fluent-Light";
    iconTheme = "Fluent";
    cursorTheme = "Bibata-Modern-Ice";
    cursorSize = 24;
    font = "Inter 10";

    # Optional wallpaper next to this file. It must be tracked by git,
    # otherwise the flake does not see it.
    wallpaper = lib.findFirst builtins.pathExists null [
        ./wallpaper.png
        ./wallpaper.jpg
    ];
in {
    home.pointerCursor = {
        enable = true;
        package = pkgs.bibata-cursors;
        name = cursorTheme;
        size = cursorSize;
        gtk.enable = true;
        x11.enable = true;
    };

    # GTK apps read these; the Cinnamon shell reads the dconf keys below.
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
    };

    dconf.settings = {
        "org/cinnamon" = {
            # Taskbar
            panels-enabled = [ "1:0:bottom" ];
            panels-height = [ "1:48" ];
            panel-zone-icon-sizes = builtins.toJSON [
                { panelId = 1; left = 24; center = 32; right = 24; }
            ];
            panel-zone-symbolic-icon-sizes = builtins.toJSON [
                { panelId = 1; left = 24; center = 28; right = 16; }
            ];

            # panel:zone:position:applet:id
            enabled-applets = [
                "panel1:center:0:menu@cinnamon.org:0"
                "panel1:center:1:grouped-window-list@cinnamon.org:1"
                "panel1:right:0:systray@cinnamon.org:2"
                "panel1:right:1:xapp-status@cinnamon.org:3"
                "panel1:right:2:removable-drives@cinnamon.org:4"
                "panel1:right:3:keyboard@cinnamon.org:5"
                "panel1:right:4:network@cinnamon.org:6"
                "panel1:right:5:sound@cinnamon.org:7"
                "panel1:right:6:calendar@cinnamon.org:8"
                "panel1:right:7:notifications@cinnamon.org:9"
                "panel1:right:8:cornerbar@cinnamon.org:10"
            ];
            next-applet-id = 11;
        };

        "org/cinnamon/theme".name = gtkTheme;

        "org/cinnamon/desktop/interface" = {
            gtk-theme = gtkTheme;
            icon-theme = iconTheme;
            cursor-theme = cursorTheme;
            cursor-size = cursorSize;
            font-name = font;
            clock-show-date = true;
        };

        "org/cinnamon/desktop/wm/preferences" = {
            button-layout = ":minimize,maximize,close";
            theme = gtkTheme;
        };

        "org/cinnamon/desktop/input-sources".sources = [ (mkTuple [ "xkb" "de" ]) ];

        "org/nemo/desktop" = {
            computer-icon-visible = true;
            home-icon-visible = true;
            trash-icon-visible = true;
        };
    } // lib.optionalAttrs (wallpaper != null) {
        "org/cinnamon/desktop/background" = {
            picture-uri = "file://${wallpaper}";
            picture-options = "zoom";
        };
    };
}
