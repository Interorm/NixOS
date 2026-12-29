{ pkgs, ... }:
let
    model = "Qwen4-35B-A3B";
in {
    home-manager.sharedModules = [ {
        programs.claude-code = {
            enable = true;
            package = pkgs.claude-code;

            settings = {
                theme = "dark";

                effortLevel = "xhigh";
                skipWorkflowUsageWarning = true;

                permissions = {};

                env = {
                    ANTHROPIC_BASE_URL = "http://homeserver:8080";
                    ANTHROPIC_AUTH_TOKEN = "empty-key";

                    ANTHROPIC_MODEL = model;
                    ANTHROPIC_DEFAULT_OPUS_MODEL = model;
                    ANTHROPIC_DEFAULT_SONNET_MODEL = model;
                    ANTHROPIC_DEFAULT_HAIKU_MODEL = model;
                    ANTHROPIC_SMALL_SLOW_MODEL = model;

                    CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC = "1";
                    DISABLE_TELEMETRY = "1";
                    API_TIMEOUT_MS = 900000;
                };
            };
        };
    } ];
}