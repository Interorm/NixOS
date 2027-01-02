# ComfyUI -- local 3D model generation (workstation).
#
# Uses the standard nixpkgs `pkgs.comfyui` package (v0.45.4 at the locked
# nixpkgs rev) rather than the pinned-source overlay from the previous branch
# (branch comfyui-0.37-override, which tracked v0.37.0).  That overlay's stated
# exit condition -- "once nixpkgs' comfyui is >= the version you need, drop this
# overlay and set the module back to pkgs.comfyui" -- is met: nixpkgs now ships
# well past it.
#
# NOT A SERVICE: this module provides ComfyUI as an on-demand command, not a
# systemd daemon.  Karl runs `comfyui` when he wants to generate; it listens on
# loopback:8188 and exits when Ctrl-C'd.  This keeps VRAM free for the LLM
# servers (ninfer/strata) when ComfyUI is idle -- see the VRAM coexistence rule
# in the gpu-blackwell-sm120-native reference.
#
# GPU: the workstation has an RTX 5090 (Blackwell, sm_120).  The nvidia module
# already sets `nixpkgs.config.cudaSupport = true`; this module adds
# `cudaCapabilities = [ "12.0" ]` so nixpkgs' torch builds CUDA kernels for
# sm_120.  Without this, torch would be CPU-only or target the wrong arch.
#
# HF TOKEN: gated Hugging Face repos (many 3D models: TRELLIS, Hunyuan3D, etc.)
# need authentication.  The module wires the existing `secrets/hf-token.age`
# (already in main, recipients include workstation) and makes it available via
# a wrapper that sources the EnvironmentFile before exec'ing comfyui.
{
  pkgs,
  lib,
  config,
  ...
}:
let
  cfg = config.programs.comfyui;

  # Guard: only wire agenix if the secret file exists (matches homeserver pattern).
  hasHfToken = builtins.pathExists ../secrets/hf-token.age;

  # The ComfyUI package with comfyui-manager in the python env.
  # Manager is essential for 3D workflows: custom nodes (ComfyUI-3D-Pack,
  # TRELLIS nodes, Hunyuan3D wrappers) are installed at runtime via the web UI.
  # extraPackages composition mirrors nixpkgs' own services.comfyui module:
  # preserve whatever the base package already adds, then append the manager.
  comfyuiPkg = cfg.package.override (oldArgs: {
    extraPackages = ps: ((oldArgs.extraPackages or (_: [ ])) ps) ++ [ ps.comfyui-manager ];
  });

  # Wrapper that loads HF_TOKEN from the agenix secret and execs comfyui.
  # The secret is an EnvironmentFile (HF_TOKEN=hf_...), sourced with `set -a`
  # so it exports to the child process.  If the secret is absent, comfyui still
  # runs (gated downloads will fail with 401, but public models work).
  # `--enable-manager` is passed before "$@" so user args win on conflicts; it
  # is a silent no-op unless comfyui-manager is importable (it is, above).
  comfyuiWrapper = pkgs.writeShellScriptBin "comfyui" ''
    ${
      lib.optionalString hasHfToken ''
        # Load HF_TOKEN from agenix (EnvironmentFile format: HF_TOKEN=hf_...)
        if [ -r "${config.age.secrets.hf-token.path}" ]; then
          set -a
          . "${config.age.secrets.hf-token.path}"
          set +a
        fi
      ''
    }
    exec ${comfyuiPkg}/bin/comfyui --enable-manager "$@"
  '';
in
{
  options.programs.comfyui = {
    enable = lib.mkEnableOption "ComfyUI for local 3D model generation";

    package = lib.mkPackageOption pkgs "comfyui" { };

    user = lib.mkOption {
      type = lib.types.str;
      default = "karl";
      description = ''
        User who will run ComfyUI.  The HF token secret is owned by this user
        so they can read it when running comfyui manually.
      '';
    };

    cudaCapabilities = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ "12.0" ];
      description = ''
        CUDA compute capabilities to build torch for.  Default ["12.0"] targets
        the RTX 5090 (Blackwell, sm_120).  Add more if the workstation has other
        GPUs.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    # Set nixpkgs config for CUDA torch.  The nvidia module already sets
    # cudaSupport=true; we add cudaCapabilities so torch targets sm_120.
    # This follows the pattern in modules/nvidia/cuda.nix (which sets
    # nixpkgs.config.* inside a module).
    nixpkgs.config.cudaSupport = true;
    nixpkgs.config.cudaCapabilities = cfg.cudaCapabilities;

    # Wire the HF token secret (guarded by pathExists).
    # Owner is cfg.user so they can read it when running comfyui manually.
    # Mode 0400 = owner-only read (matches homeserver pattern).
    age.secrets.hf-token = lib.mkIf hasHfToken {
      file = ../secrets/hf-token.age;
      owner = cfg.user;
      mode = "0400";
    };

    # Provide the comfyui command with manager + HF token.
    environment.systemPackages = [ comfyuiWrapper ];
  };
}