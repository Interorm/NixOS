{
description = "Interorm's NixOS configuration";

inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    home-manager = {
        url = "github:nix-community/home-manager";
        inputs.nixpkgs.follows = "nixpkgs";
    };

    hermes-agent.url = "github:NousResearch/hermes-agent";

    nixos-wsl = {
        url = "github:nix-community/NixOS-WSL/main";
        inputs.nixpkgs.follows = "nixpkgs";
    };


    agenix = {
        url = "github:ryantm/agenix";
        inputs.nixpkgs.follows = "nixpkgs";
    };
};

outputs = { self, nixpkgs, home-manager, ... }@inputs:
let
    pkgs = import nixpkgs {
        system = "x86_64-linux";
        config.allowUnfree = true;
    };
    pkgs_aarch = import nixpkgs {
        system = "aarch64-linux";
        config.allowUnfree = true;
    };
in
{
    nixosConfigurations = {
        workstation = nixpkgs.lib.nixosSystem {
            system = "x86_64-linux";
            specialArgs = { inherit inputs; };

            modules = [
                ./workstation

                inputs.agenix.nixosModules.default

                home-manager.nixosModules.home-manager
                {
                    home-manager.useGlobalPkgs = true;
                    home-manager.useUserPackages = true;
                    home-manager.extraSpecialArgs = { inherit inputs; };
                    home-manager.backupFileExtension = "hm-bak";
                }
            ];
        };

        homeserver = nixpkgs.lib.nixosSystem {
            system = "x86_64-linux";
            specialArgs = { inherit inputs; };

            modules = [
                ./homeserver

                inputs.agenix.nixosModules.default

                home-manager.nixosModules.home-manager
                {
                    home-manager.useGlobalPkgs = true;
                    home-manager.useUserPackages = true;
                    home-manager.extraSpecialArgs = { inherit inputs; };
                    home-manager.backupFileExtension = "hm-bak";
                }
            ];
        };

        wsl = nixpkgs.lib.nixosSystem {
            system = "aarch64-linux";
            specialArgs = { inherit inputs; };

            modules = [
                ./wsl
                inputs.nixos-wsl.nixosModules.default

                inputs.agenix.nixosModules.default

                home-manager.nixosModules.home-manager
                {
                    home-manager.useGlobalPkgs = true;
                    home-manager.useUserPackages = true;
                    home-manager.extraSpecialArgs = { inherit inputs; };
                    home-manager.backupFileExtension = "hm-bak";
                }
            ];
        };
    };
};
}
