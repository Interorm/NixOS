{
    pkgs,
    ...
}: {
    nixpkgs.config.allowUnfree = true;

    environment.systemPackages = with pkgs; [
        pciutils iputils
        uv nodejs
        (btop.override {cudaSupport = true;})
        yazi gdu
        tmux
    ];
}