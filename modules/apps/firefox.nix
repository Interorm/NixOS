{
    pkgs,
    inputs,
    ...
}: let
    # With the global cudaSupport, Firefox pulls in CUDA builds of onnxruntime,
    # openvino and opencv, which no binary cache has and which fail to build.
    pkgs_noCuda = import inputs.nixpkgs {
        system = pkgs.stdenv.hostPlatform.system;
        config.allowUnfree = true;
        config.cudaSupport = false;
    };
in {
    nixpkgs.config.allowUnfree = true;

    programs.firefox = {
        enable = true;
        package = pkgs_noCuda.firefox;
    };
}
