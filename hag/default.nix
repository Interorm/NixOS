{
    pkgs, config, lib, inputs,
    ...
}: {

    nix.settings.experimental-features = [ "nix-command" "flakes" ];

    imports = [
        ./hardware.nix

        ../modules/hardware/localization.nix
        ../modules/hardware/networking.nix

        ../modules/development
    ];

    # modules/development/docker.nix sets this unconditionally; the HAG has no
    # NVIDIA GPU, so the container-toolkit driver assertion must not fire.
    hardware.nvidia-container-toolkit.enable = lib.mkForce false;

    networking.hostName = "hag";

    users.users.root.openssh.authorizedKeys.keys = [
            "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMH2S3ZA0agXgsNM8RWJ1JvJrfe2Bq00Zc2mQwmjhAjX karli@Karls-Surface" 
    ];

    system.stateVersion = "26.05";
}
