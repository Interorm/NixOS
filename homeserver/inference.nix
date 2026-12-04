{
    pkgs, config, lib,
    ...
}: let
    # Gated Hub repos need a token.  The secret switches on by committing
    # secrets/hf-token.age -- until then evaluation still succeeds and only
    # gated downloads fail (401, retried every 60 s).  (TRELLIS.2's GGUF repo is public.)
    hasHfToken = builtins.pathExists ../secrets/hf-token.age;
in {

    imports = [ 
        ../services/inference/llama-cpp 
        ../services/inference/model-gateway
        ../services/inference/proxy 
        ../services/inference/trellis2
    ];

    age.secrets = lib.optionalAttrs hasHfToken {
        hf-token.file = ../secrets/hf-token.age;      # EnvironmentFile: HF_TOKEN=hf_...
    };
    services.huggingface-models.tokenFile = lib.mkIf hasHfToken config.age.secrets.hf-token.path;

    services.llama-cpp = {
        cuda = true;
        cuda_architecture = 61;
        modelGateway = true;

        instances = {

            # Qwen4-35B-A3B on the GTX 1080 Ti (11 GB, device 0 -- CUDA's default
            # fastest-first order).  Budget: ~11 GB VRAM + up to 16 GB RAM.
            #   weights  UD-IQ4_XS shard 1 = 20.5 GB: attention/delta-net/shared experts + the
            #            first layers' experts on the GPU, the rest of the experts mmap'ed in RAM
            #            (n-cpu-moe layers x ~0.43 GB).
            #   engram   the 20B-parameter n-gram table is NOT loaded: it stays on the SSD
            #            (override-tensor ...=CPU + load-mode mmap + lazy-mode on reads only the
            #            rows a token needs).  IQ4_NL is the table the quant ships with; swap the
            #            `ple` file for Q5_1/Q8_0/BF16 from the repo's engram/ folder if wanted.
            #   KV       only 10 of 40 layers are attention, 2 KV heads x 256: ~11 KB/token at
            #            q8_0 -> ~2.9 GB for 262144 tokens, shared across slots (kv-unified).
            "Qwen4-35B-A3B" = {
                port = 8070;

                model = {
                    repo = "unsloth/Qwen4-35B-A3B-GGUF";
                    shards = [ "UD-IQ4_XS/Qwen4-35B-A3B-UD-IQ4_XS-00001-of-00002.gguf" ];
                    ple = "engram/Qwen4-35B-A3B-engram-IQ4_NL.gguf_file";
                    mmproj = "mmproj-F16.gguf";
                };

                device = 0;
                arguements = {
                    n-gpu-layers = "999";
                    n-cpu-moe = 32;                         # tune: lower = more experts on the GPU
                    override-tensor = "per_layer_token_embd=CPU";
                    load-mode = "mmap";
                    lazy-mode = "on";
                    no-mmproj-offload = true;               # vision encoder on CPU: keeps ~1 GB VRAM

                    flash-attn = "on";                      # needed for a quantised V cache
                    cache-type-k = "q8_0";
                    cache-type-v = "q8_0";

                    spec-type = "draft-mtp";                # MTP head is inside every Qwen4 GGUF
                    spec-draft-n-max = 2;                   # upstream's recommended depth

                    parallel = 2;
                    kv-unified = true;
                    ctx-size = 262144;
                    ctx-checkpoints = 4;

                    # Thinking-mode sampling from the model card.
                    temp = "1.0";
                    top-p = "0.95";
                    top-k = 20;
                    min-p = "0.0";
                };
            };

            "Qwen2.5-Coder-7B" = {
                port = 8060;

                model = {
                    repo = "Qwen/Qwen2.5-Coder-7B-Instruct-GGUF";
                    file = "qwen2.5-coder-7b-instruct-q4_k_m.gguf";
                };

                device = 1;
                arguements = {
                    n-gpu-layers = "999";
                    flash-attn = "on";

                    parallel = 4;
                    cache-reuse = 256;

                    ctx-size = 32768;
                    ctx-checkpoints = 4;
                    cache-type-k = "q8_0";
                    cache-type-v = "q8_0";
                };
            };

        };
    };


    services.llama-proxy = {
        enable = true;
        modelGateway = true;

        port.min = 8090;
        host = "127.0.0.1";

        remotes = {
            # workstation-ninfer = {
            #     mac = "A0:AD:9F:B1:E5:DB";
            #     ip = "192.168.42.42";
            #     user = "karl";

            #     engine = {
            #         command = "/run/current-system/sw/bin/ninferctl";
            #         port = 8080;
            #     };
            #     models = [ "Qwen3.8-27B" ];

            #     powerManager.enable = true;
            #     dndFlag = true;
            # };

            workstation-strata = {
                mac = "A0:AD:9F:B1:E5:DB";
                ip = "192.168.42.42";
                user = "karl";

                engine = {
                    command = "/run/current-system/sw/bin/stratactl";
                    port = 8090;
                };
                models = [ "Qwen3.8-Flash-Next" ];

                powerManager.enable = true;
                dndFlag = true;
            };
        };
    };


    services.model-gateway = {
        enable = true;

        host = "0.0.0.0";
        port = 8080;
    };
}