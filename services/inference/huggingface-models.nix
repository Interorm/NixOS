{
    config, lib, pkgs,
    ...
}: let
    cfg = config.services.huggingface-models;

    hfCli = pkgs.python3.withPackages (ps: [ ps.hf-transfer ps.huggingface-hub ]);

    modelPath = name: model: "${cfg.directory}/${model.target}";

    downloadUnit = name: model: lib.nameValuePair "hf-model-${name}" (let
        target = modelPath name model;

        staging = "${cfg.directory}/.staging/${name}";
        collected = "${staging}.collected";
        src = if model.files == [] then staging else collected;
    in {
        description = "Fetch ${model.repo}";

        wantedBy = [ "multi-user.target" ];
        wants    = [ "network-online.target" ];
        after    = [ "network-online.target" ];

        unitConfig.ConditionPathExists = "!${target}";

        path = [ hfCli pkgs.coreutils ];
        environment = {
            HF_HOME = "${cfg.directory}/.cache";
            #HF_XET_HIGH_PERFORMANCE="1";
            HF_HUB_DISABLE_XET="1";
            HF_HUB_ENABLE_HF_TRANSFER="1";
            HF_HUB_DISABLE_TELEMETRY = "1";
        };

        serviceConfig = {
            Type = "oneshot";

            # Without this the unit would flap back to "inactive" and any
            # `Requires=` on it would re-trigger the download.
            RemainAfterExit = true;

            TimeoutStartSec = "infinity";
            Restart = "on-failure";
            RestartSec = "60";
        } // lib.optionalAttrs (cfg.tokenFile != null) {
            EnvironmentFile = cfg.tokenFile;
        };

        script = ''
            set -euo pipefail

            # Always start from a clean staging dir: a half-finished previous attempt must never be promoted to the final path.
            rm -rf ${lib.escapeShellArg staging}
            mkdir -p ${lib.escapeShellArg staging}

            hf download \
                ${lib.escapeShellArg model.repo} \
                ${lib.escapeShellArgs model.files} \
                ${lib.concatMapStringsSep " " (p: "--include ${lib.escapeShellArg p}") model.include} \
                --revision ${lib.escapeShellArg model.revision} \
                --local-dir ${lib.escapeShellArg staging}

            # rename(2) within one filesystem is atomic, so `target` either does not exist or is a complete file.  That is exactly the invariant ConditionPathExists on the *server* units relies on.
            ${lib.optionalString (model.files != []) ''
                # Flatten the listed files into one directory.
                rm -rf ${lib.escapeShellArg collected}
                mkdir -p ${lib.escapeShellArg collected}
                ${lib.concatMapStringsSep "\n" (f:
                    "mv -n ${lib.escapeShellArg "${staging}/${f}"} ${lib.escapeShellArg "${collected}/${baseNameOf f}"}"
                ) model.files}
            ''}
            mv -fT ${lib.escapeShellArg src} ${lib.escapeShellArg target}

            rm -rf ${lib.escapeShellArg staging}
        '';
    });
in {
    options.services.huggingface-models = {
        directory = lib.mkOption {
            type = lib.types.str;
            default = "/var/lib/llama/models";
        };

        tokenFile = lib.mkOption {
            type = lib.types.nullOr lib.types.path;
            default = null;
            example = "/etc/hf-token.env";
        };

        models = lib.mkOption {
            default = {};
            description = "Models to fetch from the Hugging Face Hub.";
            example = lib.literalExpression ''
                {
                  qwen-coder = {
                    repo   = "Qwen/Qwen2.5-Coder-7B-Instruct-GGUF";
                    file   = "qwen2.5-coder-7b-instruct-q4_k_m.gguf";
                    target = "Qwen2.5-Coder-7B-Q4.gguf";
                  };
                }
            '';
            type = lib.types.attrsOf (lib.types.submodule ({ name, ... }: {
                options = {
                    repo = lib.mkOption {
                        type = lib.types.str;
                        description = "Hub repo id, e.g. \"Qwen/Qwen3-8B-GGUF\".";
                    };

                    files = lib.mkOption {
                        type = lib.types.listOf lib.types.str;
                        default = [];
                        example = [
                            "UD-IQ4_XS/model-UD-IQ4_XS-00001-of-00002.gguf"
                            "UD-IQ4_XS/model-UD-IQ4_XS-00002-of-00002.gguf"
                        ];
                        description = "Files to be downloaded from the repo. Pass the original names of the files as they appear in the repo on huggingface.com. They will be stored flattend in the target folder.";
                    };

                    include = lib.mkOption {
                        type = lib.types.listOf lib.types.str;
                        default = [];
                        example = [ "*.json" "ckpts/model_a.*" ];
                        description = "
                            Glob patterns passed to `hf download --include` when fetching a whole repo.";
                    };

                    revision = lib.mkOption {
                        type = lib.types.str;
                        default = "main";
                        description = "Branch, tag or commit sha";
                    };

                    target = lib.mkOption {
                        type = lib.types.str;
                        default = name;
                        description = "Filename under `directory`.  This is the constant path your server units point at.";
                    };
                };
            }));
        };

        filePaths = lib.mkOption {
            type = lib.types.attrsOf (lib.types.listOf lib.types.str);
            readOnly = true;
            description = ''
                Read-only map from model name to the absolute on-disk paths of
                its `files`, in the order they were declared (so index 0 is
                the shard-1 anchor).  Empty for single-file/whole-repo models.
            '';
        };

        paths = lib.mkOption {
            type = lib.types.attrsOf lib.types.str;
            readOnly = true;
            description = ''
                Read-only map from model name to its absolute on-disk path.
                Consume it from service modules:
                  config.services.huggingface-models.paths.qwen-coder
            '';
        };
    };

    config = {
        services.huggingface-models.paths = lib.mapAttrs modelPath cfg.models;
        services.huggingface-models.filePaths = lib.mapAttrs (name: model:
            map (f: "${modelPath name model}/${baseNameOf f}") model.files
        ) cfg.models;

        assertions = lib.concatLists (lib.mapAttrsToList (name: model: [
            {
                assertion = let b = map baseNameOf model.files; in b == lib.unique b;
                message = "services.huggingface-models.models.${name}: `files` must have unique basenames (they are stored flattened in one directory).";
            }
        ]) cfg.models);

        systemd.tmpfiles.rules = [
            "d ${cfg.directory}          0755 root root - -"
            "d ${cfg.directory}/.cache   0700 root root - -"
            "d ${cfg.directory}/.staging 0700 root root - -"
        ];

        systemd.services = lib.mapAttrs' downloadUnit cfg.models;
    };
}
