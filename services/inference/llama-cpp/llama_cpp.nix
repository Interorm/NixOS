{
    pkgs, config, lib,
    cudaPackages,
    ...
}: let

    cfg = config.services.llama-cpp;

    llamacpp = (pkgs.llama-cpp.override {
        cudaSupport = true;
        inherit cudaPackages;
    }).overrideAttrs (oldAttrs: {
        cmakeFlags = (oldAttrs.cmakeFlags or []) ++ [
            ("-DGGML_CUDA=" + (if cfg.cuda then "ON" else "OFF"))
            "-DGGML_CUDA_F16=OFF"
            ("-DCMAKE_CUDA_ARCHITECTURES=" + (toString cfg.cuda_architecture))
        ];
    });


    hf = config.services.huggingface-models;
    modelFiles = m: m.model.files ++ lib.attrValues m.model.auxillaries;
    localPath = name: file: "${hf.paths.${name}}/${baseNameOf file}";
    modelPath = name: m: localPath name (lib.head m.model.files);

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
                        files = lib.mkOption {
                            type = lib.types.listOf lib.types.str;
                            default = [];
                            example = [ "UD-IQ4_XS/Qwen4-35B-A3B-UD-IQ4_XS-00001-of-00002.gguf" ];
                            description = "Model files for the base LLM. The first entry will be used for the --model keyword and lead to automatic discovery";
                        };
                        auxillaries = lib.mkOption {
                            type = lib.types.attrsOf lib.types.str;
                            default = { };
                            example = { mmproj = "path/to/file"; };
                            description = "Named filepaths that allow mmproj, mtp and ple specific files to be loaded. The name informs the --option for llama.cpp";
                        };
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

        assertions = [
            {
                assertion = lib.all (m: m.model.files != []) (lib.attrValues cfg.instances);
                message = "services.llama-cpp: every instance needs at least one entry in model.files.";
            }
            {
                assertion = let ports = map (i: i.port) (lib.attrValues cfg.instances);
                            in ports == lib.unique ports;
                message = "All llama-cpp instances must have unique ports";
            }
        ];

        environment.systemPackages = [ llamacpp ];
        
        services.huggingface-models.models = lib.mkMerge (lib.mapAttrsToList (name: m:
            { ${name} = { repo = m.model.repo; files = modelFiles m; target = name; }; }
        ) cfg.instances);

        systemd.services = lib.mapAttrs (name: m: {
            description = "llama.cpp server (${name})";
            wantedBy = [ "multi-user.target" ];
            after = [ "network.target" "hf-model-${name}.service" ]; 
            wants = [ "hf-model-${name}.service" ] ;

            serviceConfig = {
                Type = "simple";
                Environment = if m.device != null then "CUDA_VISIBLE_DEVICES=${toString m.device}" else "";
                ExecStart = lib.escapeShellArgs (
                    [ "${llamacpp}/bin/llama-server" "--model" (modelPath name m) ]
                    ++ argPairs (lib.mapAttrs (_: localPath name) m.model.auxillaries)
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