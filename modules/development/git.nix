{
    pkgs,
    ...
}:  {
    nixpkgs.config.allowUnfree = true;

    programs.git = {
        enable = true;
        lfs.enable = true;
    };
}