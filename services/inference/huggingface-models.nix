{
    config, lib, pkgs,
    ...
}: let
    cfg = config.services.huggingface-models;

    # The `hf` CLI ships inside the huggingface-hub Python package; wrapping it
    # in a withPackages env gives us a stable store path with `bin/hf` in it.
    #
    # If you want saturated downloads, add `ps.hf-transfer` here as well and the
    # HF_HUB_ENABLE_HF_TRANSFER=1 below starts doing something.  It is left out
    # by default so that a missing/renamed attribute cannot break evaluation of
    # the whole system.
    hfCli = pkgs.python3.withPackages (ps: [ ps.hf-transfer ps.huggingface-hub ]);

    # The stable, constant path a server module points at.  Note this depends
    # only on `directory` and `models`, never on `paths` itself -- no cycle.
    modelPath = name: model: "${cfg.directory}/${model.target}";

    downloadUnit = name: model: lib.nameValuePair "hf-model-${name}" (let
        target  = modelPath name model;
        staging = "${cfg.directory}/.staging/${name}";
        # With --local-dir, hf reproduces the repo's internal layout, so a repo
        # path like "gguf/model-q4.gguf" lands at "$staging/gguf/model-q4.gguf".
        src     = if model.file == null then staging else "${staging}/${model.file}";
        multi   = model.files != [];
        # Multi-file models (sharded GGUFs, a weights file plus its n-gram
        # table, ...) end up FLATTENED into one directory under their original
        # basenames.  Engines find sibling shards by filename
        # ("-00001-of-00002.gguf" -> "-00002-of-00002.gguf"), so the basename
        # must survive and all pieces must sit side by side.
        collected = "${staging}.collected";
        fetchArgs =
            if multi then lib.concatMapStringsSep " " lib.escapeShellArg model.files
            else lib.optionalString (model.file != null) (lib.escapeShellArg model.file);
    in {
        description = "Fetch ${model.repo}"
            + lib.optionalString (model.file != null) " :: ${model.file}";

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

            # Always start from a clean staging dir: a half-finished previous
            # attempt must never be promoted to the final path.
            rm -rf ${lib.escapeShellArg staging}
            mkdir -p ${lib.escapeShellArg staging}

            hf download \
                ${lib.escapeShellArg model.repo} \
                ${fetchArgs} \
                ${lib.concatMapStringsSep " " (p: "--include ${lib.escapeShellArg p}") model.include} \
                --revision ${lib.escapeShellArg model.revision} \
                --local-dir ${lib.escapeShellArg staging}

            # rename(2) within one filesystem is atomic, so `target` either does
            # not exist or is a complete file.  That is exactly the invariant
            # ConditionPathExists on the *server* units relies on.
            ${if multi then ''
                # Collect every file into one directory, then promote the
                # directory.  Same invariant as the single-file case:
                # `target` either does not exist or holds the complete set.
                rm -rf ${lib.escapeShellArg collected}
                mkdir -p ${lib.escapeShellArg collected}
                ${lib.concatMapStringsSep "\n" (f:
                    "mv -n ${lib.escapeShellArg "${staging}/${f}"} ${lib.escapeShellArg "${collected}/${baseNameOf f}"}"
                ) model.files}
                mv -fT ${lib.escapeShellArg collected} ${lib.escapeShellArg target}
            '' else ''
                mv -fT ${lib.escapeShellArg src} ${lib.escapeShellArg target}
            ''}

            rm -rf ${lib.escapeShellArg staging}
        '';
    });
in {
    options.services.huggingface-models = {
        directory = lib.mkOption {
            type = lib.types.str;
            default = "/var/lib/llama/models";
            description = ''
                Mutable directory holding the downloaded weights.  Deliberately
                NOT in the Nix store: model blobs are multi-gigabyte, are not
                content-addressable in a useful way (HF repos are mutable
                unless you pin a commit sha), and the store is read-only, which
                rules out resumable downloads.
            '';
        };

        tokenFile = lib.mkOption {
            type = lib.types.nullOr lib.types.path;
            default = null;
            example = "/etc/hf-token.env";
            description = ''
                Path to a systemd EnvironmentFile containing `HF_TOKEN=hf_...`,
                for gated repos (Llama, ...).  Must NOT live in the repo
                -- it is a secret, and anything in the flake ends up
                world-readable in /nix/store.  Create it out of band with
                mode 0400 root:root, or hand it over via sops-nix/agenix later.
            '';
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

                    file = lib.mkOption {
                        type = lib.types.nullOr lib.types.str;
                        default = null;
                        description = ''
                            Single file to fetch, as named *inside the repo*.
                            null fetches the whole repo into a directory.
                        '';
                    };

                    files = lib.mkOption {
                        type = lib.types.listOf lib.types.str;
                        default = [];
                        example = [
                            "UD-IQ4_XS/model-UD-IQ4_XS-00001-of-00002.gguf"
                            "UD-IQ4_XS/model-UD-IQ4_XS-00002-of-00002.gguf"
                        ];
                        description = ''
                            Several files of one repo (shards, side tables), as
                            named *inside the repo*.  They are fetched in one
                            go and stored flattened, under their original
                            basenames, in the DIRECTORY `target` -- so
                            "-0000N-of-0000M" siblings stay discoverable.  Per
                            file paths are in `filePaths.<name>`.  Mutually
                            exclusive with `file`.
                        '';
                    };

                    include = lib.mkOption {
                        type = lib.types.listOf lib.types.str;
                        default = [];
                        example = [ "*.json" "ckpts/model_a.*" ];
                        description = ''
                            Glob patterns passed to `hf download --include` when
                            fetching a whole repo (file = null), so only the
                            parts a service actually loads land on disk.
                        '';
                    };

                    revision = lib.mkOption {
                        type = lib.types.str;
                        default = "main";
                        description = ''
                            Branch, tag or commit sha.  Pin a commit sha if you
                            care about reproducibility -- "main" moves.
                        '';
                    };

                    target = lib.mkOption {
                        type = lib.types.str;
                        default = name;
                        description = ''
                            Filename under `directory`.  This is the constant
                            path your server units point at, deliberately
                            decoupled from upstream's naming so that switching
                            quantisations does not touch the service module.
                        '';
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
            # No `default`: a read-only option may only be defined once, in the
            # `config` section below.  A default would count as a second
            # definition and fail with "is read-only, but it's set multiple
            # times".  `config` still assigns it (to {} when no models are
            # defined), so consumers never see an unset option.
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
                assertion = !(model.files != [] && model.file != null);
                message = "services.huggingface-models.models.${name}: set either `file` or `files`, not both.";
            }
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
