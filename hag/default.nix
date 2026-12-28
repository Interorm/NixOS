{
    pkgs, config, lib, inputs,
    ...
}: {

    nix.settings.experimental-features = [ "nix-command" "flakes" ];

    imports = [
        ./hardware.nix

        # generic, board-independent modules only: modules/hardware/bootloader.nix
        # (systemd-boot) does not apply to this board - its bootloader config
        # lives in ./hardware.nix.
        ../modules/hardware/localization.nix
        ../modules/hardware/networking.nix
    ];

    networking.hostName = "hag";

    users.users.karl = {
        isNormalUser = true;
        description = "Karl";
        extraGroups = [ "wheel" ];

        openssh.authorizedKeys.keys = [
            "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMH2S3ZA0agXgsNM8RWJ1JvJrfe2Bq00Zc2mQwmjhAjX karli@Karls-Surface"
        ];
    };

    # Remote rebuilds from the WSL (`nixos-rebuild switch --target-host
    # karl@hag --use-remote-sudo`) run sudo over a non-interactive ssh session.
    security.sudo.wheelNeedsPassword = false;

    services.openssh.settings.PasswordAuthentication = false;

    environment.systemPackages = with pkgs; [
        git vim tmux htop curl
    ];

    system.stateVersion = "26.05";
}
