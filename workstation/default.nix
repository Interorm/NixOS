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

    # The MT7927's Bluetooth side is the MT6639, whose firmware blob is not in
    # linux-firmware (MediaTek has not submitted it — only the WiFi half is).
    # Without it btmtk fails with "Failed to load firmware file (-2)" and
    # resets hci0 in a loop. Blob extracted from the ASUS board driver ZIP
    # (mtkwlan.dat); sha256 669c5c99a0c59c85c1285d3d1b8b31915c2d31341a2244f4eddcbfd60ffbbc76.
    hardware.firmware = [
        (pkgs.runCommand "mediatek-mt6639-bt-firmware" { } ''
            install -Dm644 ${./firmware/BT_RAM_CODE_MT6639_2_1_hdr.bin} \
                $out/lib/firmware/mediatek/mt7927/BT_RAM_CODE_MT6639_2_1_hdr.bin
        '')
    ];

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
