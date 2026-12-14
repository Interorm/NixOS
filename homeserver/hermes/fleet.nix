{
    pkgs, config, lib, inputs,
    ... 
}: let

    enable_docling = true;
    enable_firecrawl = true;

    stt = "deepdml/faster-whisper-large-v3-turbo-ct2";
    tts = "speaches-ai/Kokoro-82M-v1.0-ONNX";

    # The host sets `nixpkgs.config.cudaSupport = true` (modules/nvidia/cuda.nix),
    # so every package in the system's set is built against the CUDA stdenv.  For
    # Blender that means a from-source build, and nixpkgs' cudaArches start at
    # sm_75 -- this box's cards are Pascal (sm_61), so those kernels would not
    # even load.  A default-config instance gets the prebuilt CPU build instead:
    # nothing compiles, Cycles/EEVEE render on the CPU.
    pkgsPlain = import inputs.nixpkgs {
        system = pkgs.stdenv.hostPlatform.system;
        config.allowUnfree = true;
    };

in {

    services.docling = {
        enable = enable_docling;
        gpu = "0";
        memoryFraction = "0.24";
    };

    services.firecrawl = {
        enable = enable_firecrawl;
        port = 3030;
        memory = "4g";
        memory-playwright = "2g";
    };

    services.speaches = lib.mkIf ((stt != null) || (tts != null)) {
        enable = true;
        gpu = "1";

        port = 8110;
        ui = false;

        stt-model = stt;
        tts-model = tts;
    };

    services.hermes-agents = {
        enable = true;

        defaultModel = "Gemma4-E4B";

        dashboard.host = "0.0.0.0";

        dependencyGroups = [ "anthropic" ];
        # Fleet-wide, so every agent and every sub-profile inherits it from the
        # unit PATH; one shared store closure for all of them.
        extraPackages = [
            # 3D modelling/rendering from an agent's terminal:
            #   blender --background --python build.py
            pkgsPlain.blender
        ];
        
        tools = {
            docling.enable = enable_docling;
            firecrawl.enable = enable_firecrawl;
            browsing.enable = true;
        };

        mcpServers = { };

        settings = {
            model_overrides.custom = {
                "Qwen3.8-27B".context_window = 240000;
                "Qwen3.8-Flash-Next".context_window = 390000;
                # "Qwen4-35B-A3B".context_window = 250000;
            };

            compression = {
                enabled = true;
                threshold = 0.8;

                tail_mode = "lean";
                target_ratio = 0.33;
            };

            auxiliary = {
                approval = {
                    provider = "custom";
                    model = "Gemma4-E4B";
                    base_url = "http://127.0.0.1:8080/v1";
                    api_key = "\${OPENAI_API_KEY}";
                };
                title_generation = {
                    provider = "custom";
                    model = "Gemma4-E4B";
                    base_url = "http://127.0.0.1:8080/v1";
                    api_key = "\${OPENAI_API_KEY}";
                };
                vision = {
                    provider = "custom";
                    model = "Gemma4-E4B";
                    base_url = "http://127.0.0.1:8080/v1";
                    api_key = "\${OPENAI_API_KEY}";
                };
            };

            stt = {
                enabled = true;
                provider = "openai";
                language = "";
                openai = {
                    api_key = "empty-key";
                    base_url = "http://localhost:${toString config.services.speaches.port}/v1";
                    model = stt;
                    language = "";
                };
            };
            tts = {
                provider = "openai";
                openai = {
                    api_key = "empty-key";
                    base_url = "http://localhost:${toString config.services.speaches.port}/v1";
                    model = tts;
                    voice = "af_heart";
                };
            };

            gateway.multiplex_profiles = true;
        };
    };
}
