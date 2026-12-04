{
    pkgs, config, lib,
    cudaPackages,
    ...
}: let

    cfg = config.services.llama-cpp;

    # Qwen4 (arch `qwen4exp`, per-layer n-gram table via --ple, --lazy-mode) landed in
    # ggml-org/llama.cpp#33626 on 2026-12-03 -- newer than any release and than
    # nixpkgs' llama-cpp, so the source is pinned to a master commit.  Bump `rev` +
    # `hash` (nix flake prefetch github:ggml-org/llama.cpp/<rev>) to move it; drop the
    # whole pin once nixpkgs ships a release containing the PR.
    qwen4Src = pkgs.fetchFromGitHub {
        owner = "ggml-org";
        repo = "llama.cpp";
        rev = "1579b02545274244eb159d204218d8dfab37baf0";
        hash = "sha256-TbaztJwADE4M3BsdAQ/tz44UuzHWDRU6uWZWInzjgLw=";
    };

    llamacpp = (pkgs.llama-cpp.override {
        cudaSupport = true;
        inherit cudaPackages;
    }).overrideAttrs (oldAttrs: {
        version = "1.1.1-unstable-2026-12-04";
        src = qwen4Src;

        # nixpkgs' patch (initialise backends in tests) targets the old tree.
        patches = [];

        # Upstream moved the chat UI from tools/ui to ui/apps/chat (several lockfiles), which
        # nixpkgs' `npmRoot = "tools/ui"` build cannot follow.  Build the server headless
        # (API only -- Hermes and the model-gateway never use the embedded UI) instead of
        # re-deriving npm hashes; with both UI switches OFF upstream embeds nothing and
        # does not try to download a prebuilt UI inside the sandbox.
        nativeBuildInputs = lib.filter
            (p: !(lib.elem (p.outPath or "") [ pkgs.npmHooks.npmConfigHook.outPath pkgs.nodejs_latest.outPath ]))
            (oldAttrs.nativeBuildInputs or []);
        preConfigure = "";

        npmDeps = null;
        npmRoot = null;
        npmDepsHash = null;

        # nixpkgs enables upstream's ctest suite for this package.  Four of its tests need the
        # network (huggingface download) or extra Python modules, neither of which exists in the
        # sandbox, and none exercise the CUDA backend (no GPU in the sandbox) -- they only cost
        # build time and fail the whole derivation.
        doCheck = false;

        # Master's ggml-cuda.cu includes <nvml.h> (the library itself is dlopen'ed at runtime
        # via ggml-backend-dl.h, so only the header is needed -- no link flag, no stub lib).
        # nixpkgs' 1.1.0 recipe predates that.  The header lives in the `include` output.
        buildInputs = (oldAttrs.buildInputs or []) ++ [ cudaPackages.cuda_nvml_dev.include ];

        cmakeFlags = (oldAttrs.cmakeFlags or []) ++ [
            ("-DGGML_CUDA=" + (if cfg.cuda then "ON" else "OFF"))
            "-DGGML_CUDA_F16=OFF"
            "-DLLAMA_BUILD_TESTS=OFF"
            ("-DCMAKE_CUDA_ARCHITECTURES=" + (toString cfg.cuda_architecture))
            "-DLLAMA_BUILD_UI=OFF"
            "-DLLAMA_USE_PREBUILT_UI=OFF"
            # nixpkgs bakes its own (old) commit into `--version`; later flags win.
            "-DLLAMA_BUILD_COMMIT=${builtins.substring 0 7 qwen4Src.rev}"
        ];
    });

    hf = config.services.huggingface-models;
    modelFiles = m: m.model.shards ++ lib.optional (m.model.ple != null) m.model.ple;
    # Anchor shard (index 0) is what --model gets; the table, when separate, is last.
    modelPath = name: m: if m.model.shards != [] then lib.head hf.filePaths.${name} else hf.paths.${name};
    plePath = name: m: lib.last hf.filePaths.${name};

    argPairs = attrs: lib.concatLists (lib.mapAttrsToList (name: value:
        if value == true then [ "--${name}" ]
        else if value == false then [ "--no-${name}" ]
        else if lib.isList value then lib.concatMap (v: [ "--${name}" (toString v) ]) value
        else [ "--${name}" (toString value) ]
    ) attrs);

in {
    imports = [ ../huggingface-models.nix ];

    options.services.llama-cpp = {
        cuda = lib.mkOption { type = lib.types.bool; default = true; };

        cuda_architecture = lib.mkOption {
            type = lib.types.nullOr lib.types.int;
            default = null; #For older GPUs
            description = "Set the cuda architecture to get the correct llama-cpp version";
        };


        modelGateway = lib.mkOption {
            type = lib.types.bool;
            default = config.services.model-gateway.enable or false;
            description = "Automatically add all models from llama-cpp to model-gateway";
        };


        instances = lib.mkOption {
            default = {};
            description = "List of all models provided by llama-cpp";
            type = lib.types.attrsOf (lib.types.submodule ({names, ...}: {
                options = {
                    host = lib.mkOption { type = lib.types.str; default = "127.0.0.1"; };

                    port = lib.mkOption { type = lib.types.port; };


                    model = {
                        repo = lib.mkOption { type = lib.types.str; };
                        file = lib.mkOption {
                            type = lib.types.nullOr lib.types.str;
                            default = null;
                            description = "A single-file GGUF, as named inside the repo. Mutually exclusive with `shards`.";
                        };
                        shards = lib.mkOption {
                            type = lib.types.listOf lib.types.str;
                            default = [];
                            example = [ "UD-IQ4_XS/Qwen4-35B-A3B-UD-IQ4_XS-00001-of-00002.gguf" ];
                            description = ''
                                Shards of a split GGUF, as named inside the repo, in order; the
                                first is the one passed to --model (llama.cpp locates "-0000N-of-0000M"
                                siblings next to it by name, which is why the download module keeps
                                basenames). List only shard 1 when the n-gram table comes from `ple`.
                            '';
                        };
                        ple = lib.mkOption {
                            type = lib.types.nullOr lib.types.str;
                            default = null;
                            example = "engram/Qwen4-35B-A3B-engram-IQ4_NL.gguf_file";
                            description = ''
                                Per-layer n-gram table (Qwen4 "engram") as a separate file, passed as
                                --ple. Replaces the quant's own table shard, so any precision from the
                                repo's engram/ folder can be mixed with any quant.
                            '';
                        };
                        mtp = lib.mkOption { type = lib.types.nullOr lib.types.str; default = null; };
                        mmproj = lib.mkOption { type = lib.types.nullOr lib.types.str; default = null; };
                    };

                    device = lib.mkOption { type = lib.types.nullOr lib.types.int; };

                    arguements = lib.mkOption {
                        default = {};
                        type = lib.types.attrsOf (lib.types.oneOf [
                            lib.types.str
                            lib.types.int
                            lib.types.bool
                            (lib.types.listOf lib.types.str)
                        ]);
                        description = "Arguements used to serve the model";
                    };
                };
            }));
        };
    };

    config = lib.mkIf (cfg.instances != {})  {

        assertions = [{
            assertion = lib.all (m: (m.model.file != null) != (m.model.shards != [])) (lib.attrValues cfg.instances);
            message = "services.llama-cpp: every instance needs exactly one of model.file or model.shards.";
        } {
            assertion = lib.all (m: m.model.ple == null || m.model.shards != []) (lib.attrValues cfg.instances);
            message = "services.llama-cpp: model.ple needs model.shards (the table is stored beside the shards).";
        } {
            assertion = lib.length (map (i: i.port) (lib.attrValues cfg.instances)) == lib.length (lib.unique (map (i: i.port) (lib.attrValues cfg.instances)));
            message = "All llama-cpp instances must have unique ports";
        }];

        environment.systemPackages = [ llamacpp ];
        
        services.huggingface-models.models = lib.mkMerge (lib.mapAttrsToList (name: m:
            (if m.model.shards != []
                # Multi-file model: one fetch, one directory named after the instance, every
                # file kept under its repo basename (see huggingface-models `files`).
                then { ${name} = { repo = m.model.repo; files = modelFiles m; target = name; }; }
                else { ${name} = { repo = m.model.repo; file = m.model.file; target = "${name}.gguf"; }; }) //
            lib.optionalAttrs (m.model.mtp != null) { "${name}-mtp" = { repo = m.model.repo; file = m.model.mtp; target = "${name}-mtp.gguf"; }; } //
            lib.optionalAttrs (m.model.mmproj != null) { "${name}-mmproj" = { repo = m.model.repo; file = m.model.mmproj; target = "${name}-mmproj.gguf"; }; }
        ) cfg.instances);

        systemd.services = lib.mapAttrs (name: m: {
            description = "llama.cpp server (${name})";
            wantedBy = [ "multi-user.target" ];
            after = [ "network.target" "hf-model-${name}.service" ] 
                ++ ( if m.model.mtp != null then ["hf-model-${name}-mtp.service"] else [] ) 
                ++ ( if m.model.mmproj != null then ["hf-model-${name}-mmproj.service"] else [] );
            wants = [ "hf-model-${name}.service" ]  
                ++ ( if m.model.mtp != null then ["hf-model-${name}-mtp.service"] else [] ) 
                ++ ( if m.model.mmproj != null then ["hf-model-${name}-mmproj.service"] else [] );

            serviceConfig = {
                Type = "simple";
                Environment = if m.device != null then "CUDA_VISIBLE_DEVICES=${toString m.device}" else "";
                ExecStart = lib.escapeShellArgs (
                    [ "${llamacpp}/bin/llama-server" "--model" (modelPath name m) ]
                    ++ lib.optionals (m.model.ple != null) [ "--ple" (plePath name m) ]
                    ++ lib.optionals (m.model.mtp != null) [ "--model-draft" config.services.huggingface-models.paths."${name}-mtp" ]
                    ++ lib.optionals (m.model.mmproj != null) [ "--mmproj" config.services.huggingface-models.paths."${name}-mmproj" ]
                    ++ [ "--alias" "${name}" ]
                    ++ [ "--host" m.host "--port" "${toString m.port}" ]
                    ++ argPairs m.arguements
                );
                Restart = "always";
                RestartSec = "5";
            };
        }) cfg.instances;

        networking.firewall.allowedTCPPorts = lib.mapAttrsToList (_: m: m.port)
            (lib.filterAttrs (_: m: !lib.elem m.host [ "127.0.0.1" "::1" "localhost" ]) cfg.instances);

        services.model-gateway.endpoints = lib.mkMerge (lib.mapAttrsToList (name: m: {
            ${name} = { url = "http://${m.host}:${toString m.port}"; };
        }) cfg.instances);

    };
}