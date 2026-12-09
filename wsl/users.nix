{ ... }: {
    users.users.nixos.extraGroups = [ "docker" ];

    users.users = {
        nixos = {
            isNormalUser = true;
            description = "NixOS WSL user";

            extraGroups = [ "docker" "wheel" "networkmanager" "docker" ];
            packages = with pkgs; [];


        };
    };
}