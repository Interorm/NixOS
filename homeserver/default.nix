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

        # Karl's personal Obsidian vault (own Syncthing instance, tailnet only)
        ../services/obsidian-notes
        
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
        dataDir = "/mnt/pihole";

        revServers = [
            {
                subnet = "192.168.42.0/24";
                router = "192.168.42.1";
            }
        ];

        passwordFile = config.age.secrets."pihole-webpass".path;
    };

    services.obsidian-notes = {
        enable = true;

        # Paired peers of the notes folder. The workstation identity is pinned
        # in workstation/users/karl/syncthing.nix (same device ID).
        # Phone/tablet: pair once over the loopback GUI
        # (ssh -L 8384:localhost:8384 homeserver@100.85.69.106) and record the
        # ID here afterwards.
        devices = {
            karls-pc = {
                id = "KX4TJC4-EPAOWZQ-3XTXZDP-QEYJFGX-QRQQ662-Y4NPH4H-SAPS2KS-EQYL6AJ";
                addresses = [ "tcp://100.77.210.123:22000" ];
            };
        };
    };

    system.stateVersion = "26.05";
}
