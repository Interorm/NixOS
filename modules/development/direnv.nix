{ pkgs, inputs, ... }: {
    programs.direnv = {
        enable = true;
        nix-direnv.enable = true;
    };

    nix = {
        registry.nixpkgs.flake = inputs.nixpkgs;
        nixPath = [ "nixpkgs=${inputs.nixpkgs}" ];
    }; 
}