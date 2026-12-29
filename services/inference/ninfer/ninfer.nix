{
    pkgs, config, lib,
    ...
}: let
    cfg = config.services.ninfer;

    argPairs = attrs: lib.concatLists (lib.mapAttrsToList (name: value:
        if value == true then [ "--${name}" ]
        else if value == false then [ "--no-${name}" ]
        else if lib.isList value then lib.concatMap (v: [ "--${name}" (toString v) ]) value
        else [ "--${name}" (toString value) ]
    ) attrs);

    hf = config.services.huggingface-models;
    modelFiles = m: m.model.files ++ lib.attrValues m.model.auxillaries;
    localPath = name: file: "${hf.paths.${name}}/${baseNameOf file}";
    modelPath = name: m: localPath name (lib.head m.model.files);

    unitName = name: "ninfer-${lib.replaceStrings ["/" " "] ["-" "-"] name}";

    defaultInstances = lib.attrNames (lib.filterAttrs (_: m: m.isDefault) cfg.instances);
    defaultInstance =
        if defaultInstances != [] then lib.head defaultInstances
        else if lib.length (lib.attrNames cfg.instances) == 1
        then lib.head (lib.attrNames cfg.instances)
        else null;


    cudaPackages = pkgs.cudaPackages_13_2;
    ninfer = pkgs.stdenv.mkDerivation (finalAttrs: {
        pname = "ninfer";
        version = "unstable-2026-12-16";
        src = pkgs.fetchFromGitHub {
            owner = "Neroued";
            repo = "ninfer";
            rev = "06013e643f84b02ed73b3b01a21ff26dfb3aa224";
            hash = "sha256-TEIJzySdPwcaR8Fd0jvQD8DpAtOssAWeIyh2o2JajsM=";
        };

        nativeBuildInputs = with pkgs; [
            cmake
            ninja
            pkg-config
            cudaPackages.cuda_nvcc
            autoAddDriverRunpath
        ];

        buildInputs = with pkgs; [
            curl
            libjpeg
            hwloc
            liburing
            ffmpeg
        ] ++ (with cudaPackages; [
            cuda_cudart
            cccl
            libcublas
            cuda_nvtx
            # measurement.cpp includes <cuda_profiler_api.h>; CUDA 13 ships that
            # header in its own redist component, not in cuda_cudart.
            cuda_profiler_api
        ]);

        cmakeFlags = [
            "-DCMAKE_BUILD_TYPE=Release"
            "-DCMAKE_CUDA_ARCHITECTURES=${cfg.cuda_architecture}"
        ];

        # Upstream ships no `install` target, so the generic installPhase would
        # produce an empty $out.  cwd here is the cmake build dir.
        installPhase = ''
            runHook preInstall
            install -Dm755 apps/ninfer       "$out/bin/ninfer"
            install -Dm755 apps/ninfer-serve "$out/bin/ninfer-serve"
            # SHARED targets (ninfer_ops, ninfer_core, ninfer_cpu, ...) land in
            # the build tree's lib/ (CMAKE_LIBRARY_OUTPUT_DIRECTORY).  The
            # binaries carry $ORIGIN/../lib build RPATHs, so preserving the
            # bin/ + lib/ layout lets the loader find them.
            mkdir -p "$out/lib"
            install -m755 lib/*.so* "$out/lib/"
            runHook postInstall
        '';

        meta = {
            description = "From-scratch single-GPU CUDA inference engine";
            homepage = "https://github.com/Neroued/ninfer";
            license = lib.licenses.asl20;
            platforms = [ "x86_64-linux" ];
        };
    });

    # Remote control surface for the homeserver's llama-proxy.  The proxy SSHes
    # in and runs `sudo ninferctl <verb>`; everything it is allowed to do is
    # enumerated here, so the sudo rule below can be a single NOPASSWD entry on
    # one binary instead of blanket root.
    ninferctl = pkgs.writeShellScriptBin "ninferctl" ''
        set -euo pipefail
        # Generated from services.ninfer.instances -- the only units this tool
        # may touch.  $2 is used solely as a key into this map, never spliced
        # into a unit name, so the broad NOPASSWD rule cannot be turned into
        # "systemctl anything".
        declare -A units=(
            ${lib.concatStringsSep "\n            " (lib.mapAttrsToList
                (name: _: "[${lib.escapeShellArg name}]=${lib.escapeShellArg "${unitName name}.service"}")
                cfg.instances)}
        )
        default_instance=${lib.escapeShellArg (if defaultInstance == null then "" else defaultInstance)}
        verb="''${1:-}"; inst="''${2:-$default_instance}"
        usage() {
            echo "usage: ninferctl {start|stop|restart|status} [instance]" >&2
            echo "       ninferctl {list|poweroff}" >&2
            echo "instances: ''${!units[*]}" >&2
            exit 2
        }
        case "$verb" in
            list)     printf '%s\n' "''${!units[@]}"; exit 0 ;;
            poweroff) exec systemctl poweroff ;;
            start|stop|restart|status) ;;
            *) usage ;;
        esac
        [ -n "$inst" ] || {
            echo "ninferctl: no instance given and no instance sets isDefault" >&2
            usage
        }
        unit="''${units[$inst]:-}"
        [ -n "$unit" ] || { echo "ninferctl: unknown instance '$inst'" >&2; usage; }
        case "$verb" in
            status) exec systemctl is-active "$unit" ;;
            *)      exec systemctl "$verb" "$unit" ;;
        esac
    '';
in {
    imports = [ ../huggingface-models.nix ];

    options.services.ninfer = {
        enable = lib.mkEnableOption "Enable NInfer inference server";

        cuda_architecture = lib.mkOption {
            type = lib.types.str;
            default = "120a";
            description = "Set the cuda architecture to get the correct NInfer version";
        };

        modelGateway = lib.mkOption {
            type = lib.types.bool;
            default = config.services.model-gateway.enable or false;
            description = "Automatically add all models from llama-cpp to model-gateway";
        };

        instances = lib.mkOption {
            default = {};
            description = "List of all models provided by llama-cpp";
            type = lib.types.attrsOf (lib.types.submodule ({name, ...}: {
                options = {
                    host = lib.mkOption { type = lib.types.str; default = "127.0.0.1"; };
                    port = lib.mkOption { type = lib.types.port; };

                    isDefault = lib.mkOption { type = lib.types.bool; default = false; };

                    model = {
                        repo = lib.mkOption { type = lib.types.str; };
                        files = lib.mkOption {
                            type = lib.types.listOf lib.types.str;
                            default = [];
                            example = [ "neroued/Qwen4-35B-A3B-NInfer" ];
                            description = "Model files for the base LLM. The first entry will be used for the --model keyword and lead to automatic discovery";
                        };
                        auxillaries = lib.mkOption {
                            type = lib.types.attrsOf lib.types.str;
                            default = { };
                            example = { ngram-table = "qwen4_35b_a3b.ngram-q8.ninfer"; };
                            description = "Named filepaths that allow mmproj, mtp and ple specific files to be loaded. The name informs the --option for llama.cpp";
                        };
                    };

                    device = lib.mkOption { type = lib.types.nullOr lib.types.int; default = null; };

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

    config = lib.mkIf (cfg.enable && cfg.instances != {}) {
        assertions = [{
            assertion = lib.length defaultInstances <= 1;
            message = "services.ninfer: only one instance may set isDefault = true, but these do: "
                + lib.concatStringsSep ", " defaultInstances;
        }];
        environment.systemPackages = [ ninfer ninferctl ];

        services.huggingface-models.models = lib.mkMerge (lib.mapAttrsToList (name: m:
            { ${name} = { repo = m.model.repo; files = modelFiles m; target = name; }; }
        ) cfg.instances);

        systemd.services = lib.mapAttrs' (name: m:
            lib.nameValuePair (unitName name) {
                description = "NInfer inference server for model ${name}";

                after = [ "network.target" "hf-model-${name}.service" ];
                wants = [ "hf-model-${name}.service" ];

                unitConfig.ConditionPathExists = config.services.huggingface-models.paths.${name};

                serviceConfig = {
                    Type = "simple";

                    Environment = lib.optional (m.device != null) "CUDA_VISIBLE_DEVICES=${toString m.device}";

                    ExecStart = lib.escapeShellArgs (
                        [ "${ninfer}/bin/ninfer-serve" ]
                        ++ [ (modelPath name m) ]
                        ++ [ "--model-id" name ]
                        ++ argPairs (lib.mapAttrs (_: localPath name) m.model.auxillaries)
                        ++ [ "--host" m.host "--port" (toString m.port) ]
                        ++ (argPairs m.arguements)
                    );
                };
        }) cfg.instances;

        networking.firewall.allowedTCPPorts = lib.mapAttrsToList (_: m: m.port)
            (lib.filterAttrs (_: m: !lib.elem m.host [ "127.0.0.1" "::1" "localhost" ]) cfg.instances);


        security.sudo.extraRules = [{
            users = [ "ALL" ];
            commands = [{
                command = "/run/current-system/sw/bin/ninferctl";
                options = [ "NOPASSWD" ];
            }];
        }];
    };
}