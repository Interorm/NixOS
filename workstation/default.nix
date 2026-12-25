{
    pkgs, lib, inputs,
    ...
}: {

    nix.settings.experimental-features = [ "nix-command" "flakes" ];

    imports = [
        ./hardware-configuration.nix
        ../modules
        ../modules/desktop
        ../modules/nvidia

        ./users/users.nix

        ../modules/development/vscode.nix
        ../modules/development/claude-code.nix
        ../modules/development/latex.nix

        ../modules/remote
        ../services/tailscale.nix

        ../modules/apps
        ../modules/gaming

        ./inference.nix
    ];

    networking.hostName = "Karls-PC";

    age.identityPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];

    # Pinned Syncthing identity for Karl's two vaults (see
    # users/karl/syncthing.nix). Owner is Karl so the HM user service can read it.
    age.secrets."syncthing-workstation-key" = {
        file = ../secrets/syncthing-workstation-key.age;
        owner = "karl";
        group = "karl";
        mode = "0400";
    };

    environment.systemPackages = [
        inputs.agenix.packages.${pkgs.stdenv.hostPlatform.system}.default

        pkgs.efibootmgr
        (pkgs.writeShellScriptBin "boot-windows" ''
            set -euo pipefail
            sudo efibootmgr --bootnext 0000
            sudo reboot
        '')
    ];

    system.stateVersion = "26.05";
}
