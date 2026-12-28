{
    pkgs, 
    ...
}: {
    networking = {
        networkmanager.enable = true;

        firewall = {
            enable = true;
            allowPing = true;
            
            allowedTCPPorts = [ 22 ];
            # allowedUDPPorts = [ ... ];
        };
    };


    environment.systemPackages = with pkgs; [
        iputils curl
        openssh tmux
        unison 
    ];

    services.openssh = {
        enable = true;
        settings.PasswordAuthentication = false;
    };
}
