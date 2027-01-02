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

        # Web UI is reached at https://192.168.42.42:47990 (or the host name);
        # whitelist those origins so CSRF protection accepts the login/pairing
        # requests.  Overrides the module's hostname-only default.
        settings.csrf_allowed_origins = "https://192.168.42.42,https://workstation,https://workstation.local";
    };


    services.displayManager.autoLogin = {
        enable = true;
        user = "karl";
    };

}
