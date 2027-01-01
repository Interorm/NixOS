{ pkgs, ... }:
let
  # The model the homeserver's model gateway serves (the workstation ninfer
  # instance, proxied through the homeserver). Claude Code reached it through
  # ANTHROPIC_BASE_URL in the old claude-code.nix; Pi gets the same endpoint
  # via ~/.pi/agent/models.json below.
  model = "Qwen4-35B-A3B";
  gateway = "http://homeserver:8080";

  # Pi's VS Code extension (pi0.pi-vscode) is not part of nixpkgs'
  # vscode-extensions set, so package the Open VSX vsix directly. The hash
  # matches the .sha256 file open-vsx.org serves next to the vsix.
  piVscode = pkgs.stdenvNoCC.mkDerivation rec {
    pname = "vscode-pi-vscode";
    version = "0.0.9";

    src = pkgs.fetchurl {
      url = "https://open-vsx.org/api/pi0/pi-vscode/${version}/file/pi0.pi-vscode-${version}.vsix";
      hash = "sha256-1aUoPBE21KMSDSYm3oddX8jPFiXGCcXcyF8gl6kJ3Uc=";
    };

    nativeBuildInputs = [ pkgs.unzip ];

    # stdenv's unpackPhase does not recognise .vsix; unzip it in buildPhase.
    dontUnpack = true;

    buildPhase = ''
      runHook preBuild
      mkdir extracted
      unzip -q "$src" -d extracted
      runHook postBuild
    '';

    installPhase = ''
      runHook preInstall
      dest="$out/share/vscode/extensions/pi0.pi-vscode"
      mkdir -p "$dest"
      cp -r extracted/extension/. "$dest/"
      runHook postInstall
    '';
  };
in
{
  # The Pi coding agent CLI (https://pi.dev), replacing Claude Code.
  environment.systemPackages = [ pkgs.pi-coding-agent ];

  home-manager.sharedModules = [ {
    # -- Pi agent configuration ------------------------------------------------
    # The homeserver gateway speaks the Anthropic Messages API (verified live:
    # thinking blocks and tool calls work through it), so declare it as a
    # compatible endpoint with api = "anthropic-messages".
    home.file.".pi/agent/models.json".text = ''
      {
        "$schema": "https://pi.dev/schemas/models.schema.json",
        "providers": {
          "homeserver": {
            "name": "Homeserver Model Gateway",
            "baseUrl": "${gateway}",
            "api": "anthropic-messages",
            "apiKey": "***",
            "models": [
              {
                "id": "${model}",
                "name": "${model}",
                "reasoning": true,
                "input": [ "text", "image" ],
                "contextWindow": 1048576,
                "maxTokens": 32768,
                "cost": { "input": 0, "output": 0, "cacheRead": 0, "cacheWrite": 0 }
              }
            ]
          }
        }
      }
    '';

    home.file.".pi/agent/settings.json".text = ''
      {
        "$schema": "https://pi.dev/schemas/settings.schema.json",
        "defaultProvider": "homeserver",
        "defaultModel": "${model}",
        "defaultThinkingLevel": "high",
        "theme": "dark",
        "defaultTools": [ "read", "bash", "edit", "write", "grep", "find", "ls" ]
      }
    '';

    # pi-vscode looks for the pi binary in ~/.local/bin (among a few npm-style
    # dirs); keep a stable symlink to the Nix-installed one so it survives
    # rebuilds.
    home.activation.piBinarySymlink = ''
      mkdir -p "$HOME/.local/bin"
      ln -sfn /run/current-system/sw/bin/pi "$HOME/.local/bin/pi"
    '';

    # -- VS Code extensions for Pi-assisted development --------------------------
    # The editor itself stays the system install from vscode.nix (menu entry,
    # PATH and settings.json untouched); package = null keeps home-manager from
    # adding a second one. Declared extensions are symlinked into
    # ~/.vscode/extensions, where the system VS Code picks them up too, and
    # mutableExtensionsDir (default) keeps hand-installed extensions working.
    programs.vscode = {
      enable = true;
      package = null;

      profiles.default.extensions = with pkgs.vscode-extensions; [
        piVscode                              # Pi: integrated terminal, editor bridge, @pi chat
        jnoortheen.nix-ide                    # Nix language server (this repo)
        llvm-vs-code-extensions.vscode-clangd # C/C++
        ms-vscode.cmake-tools                 # CMake projects
        ms-python.python                      # Python
        charliermarsh.ruff                    # Python linting/formatting
        ms-azuretools.vscode-docker           # DevOps: containers
        redhat.vscode-yaml                    # YAML + schema validation
        eamodio.gitlens                       # Git history, blame, PR review
      ];
    };
  } ];
}