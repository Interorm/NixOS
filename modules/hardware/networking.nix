{
    pkgs, 
    ...
}: {
    networking = {
        networkmanager.enable = true;

        firewall = {
            enable = true;
            allowPing = true;
            
            allowedTCPPorts = [ 22 8765 ];   # 8765 = CNA dashboard (cna-engine ui/serve.py)
            # allowedUDPPorts = [ ... ];
        };
    };


    environment.systemPackages = with pkgs; [
        iputils
        openssh tmux
    ];

    services.openssh.enable = true;
}
