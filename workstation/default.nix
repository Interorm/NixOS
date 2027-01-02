{
    pkgs, lib, inputs,
    ...
}: {

    nix.settings.experimental-features = [ "nix-command" "flakes" ];

    imports = [
        ./hardware-configuration.nix
        ../modules
        ../modules/desktop
        ../modules/nvidia

        ./users/users.nix

        ../modules/development/vscode.nix
        ../modules/development/claude-code.nix
        ../modules/development/latex.nix

        ../modules/remote
        ../services/tailscale.nix

        ../modules/apps
        ../modules/gaming

        ./inference.nix
        ./sunshine.nix
    ];

    networking.hostName = "workstation";

    # Always use the RTX 5090: blacklist the Granite Ridge iGPU (Radeon 610M)
    # so it never registers a DRM/Vulkan device, and pin the GL/Vulkan loaders
    # to the NVIDIA driver. Steam inherits these from the session.
    boot.blacklistedKernelModules = [ "amdgpu" ];
    environment.sessionVariables = {
        VK_DRIVER_FILES = "/run/opengl-driver/share/vulkan/icd.d/nvidia_icd.json";
        VK_ICD_FILENAMES = "/run/opengl-driver/share/vulkan/icd.d/nvidia_icd.json";
        __GLX_VENDOR_LIBRARY_NAME = "nvidia";
        __VK_LAYER_NV_optimus = "NVIDIA_only";
        GBM_BACKEND = "nvidia-drm";
    };

    # Enable Bluetooth
    hardware.enableRedistributableFirmware = true;
    boot.kernelPackages = lib.mkForce pkgs.linuxPackages_latest;

    age.identityPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];

    environment.systemPackages = [
        inputs.agenix.packages.${pkgs.stdenv.hostPlatform.system}.default

        pkgs.efibootmgr
        # (pkgs.writeShellScriptBin "boot-windows" ''
        #     set -euo pipefail
        #     sudo efibootmgr --bootnext 0000
        #     sudo reboot
        # '')
    ];

    system.stateVersion = "26.05";
}
