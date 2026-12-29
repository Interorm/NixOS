{ 
    pkgs, 
    ... 
}: {
    services.xrdp = {
        enable = true;
        openFirewall = true;
        defaultWindowManager = "cinnamon-session-cinnamon";
    };
}