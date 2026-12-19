{
    pkgs, config, lib, inputs,
    ...
}: {

    nix.settings.experimental-features = [ "nix-command" "flakes" ];

    imports = [
        ./hardware-configuration.nix
        ../modules
        ../modules/nvidia

        ./users.nix
        ../services/backup.nix

        ../services/tailscale.nix
        
        # Minecraft Servers
        ../services/minecraft

        # Pi-hole DNS
        ../services/pi-hole
        
        # Hermes and AI
        ./hermes
        ./inference.nix
    ];

    networking.hostName = "homeserver";

    programs.nix-ld.enable = true;
    
    environment.systemPackages = [
        inputs.agenix.packages.${pkgs.stdenv.hostPlatform.system}.default
    ];
    age.identityPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];

    _module.args.cudaPackages = pkgs.cudaPackages_12_9;
    hardware.nvidia = {
        package = config.boot.kernelPackages.nvidiaPackages.legacy_580;
        open = false;
    };

    services.homelab-backup = {
        enable = true;
        passwordFile = config.age.secrets."restic-homeserver".path;
    };

    age.secrets."pihole-webpass" = {
        file = ../secrets/pihole-webpass.age;
        owner = "root";
        group = "root";
        mode = "0400";
    };

    services.pi-hole = {
        enable = true;

        # FRITZ!Box (192.168.42.1) stays the DHCP server; Pi-hole gets
        # forwarded the PTR lookups and fritz.box queries it cannot answer.
        revServers = [
            {
                subnet = "192.168.42.0/24";
                router = "192.168.42.1";
            }
        ];

        passwordFile = config.age.secrets."pihole-webpass".path;
    };

    system.stateVersion = "26.05";
}
