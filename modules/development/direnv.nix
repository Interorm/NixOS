{ pkgs, nixpkgs, ... }: {
    programs.direnv = {
        enable = true;
        nix-direnv.enable = true;
    };

    nix = {
        registry.nixpkgs.flake = nixpkgs;
        nixPath = [ "nixpkgs=${nixpkgs}" ];
    }; 
}