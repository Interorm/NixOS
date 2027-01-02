# Sunshine game streaming (Moonlight host) on the workstation.
{
    ...
}: {
    services.sunshine = {
        enable = true;

        virtualDisplay = {
            enable = true;
            connector = "DP-3";
        };
    };


    services.displayManager.autoLogin = {
        enable = true;
        user = "karl";
    };

}
