# Home Assistant Green (Nabu Casa, Rockchip RK3566) - board support.
#
# Boot chain (see ./README.md before touching any of this):
#   RK3566 BootROM -> stock first-stage SPL in SPI NOR / eMMC
#     (NEVER written: eMMC LBA 64-16383 and the whole SPI NOR)
#   -> SPL loads u-boot.itb from raw LBA 16384 (8 MiB) of the microSD if the
#      card carries FDT magic there, otherwise from the eMMC
#   -> HAOS U-Boot runs `bootflow scan` and finds /boot/extlinux/extlinux.conf
#   -> NixOS kernel + rk3566-ha-green.dtb + initrd from the ext4 root.
{
    config,
    lib,
    pkgs,
    modulesPath,
    ...
}: {
    imports = [
        "${modulesPath}/installer/sd-card/sd-image.nix"
    ];

    nixpkgs.hostPlatform = lib.mkDefault "aarch64-linux";

    # No EFI and no systemd-boot: the stock U-Boot chainloads via extlinux.conf
    # from the ext4 root's /boot.
    boot.loader.grub.enable = false;
    boot.loader.generic-extlinux-compatible.enable = true;

    # Mainline Linux has no rk3566-ha-green.dts yet; carry Home Assistant OS's
    # device tree (GPL-2.0+ OR MIT, (c) Seeed Co., Ltd.) as a kernel patch.
    hardware.deviceTree.enable = true;
    hardware.deviceTree.name = "rockchip/rk3566-ha-green.dtb";
    boot.kernelPatches = [
        {
            name = "rk3566-ha-green-dtb";
            patch = ./patches/0001-arm64-dts-rockchip-Add-NabuCasa-Green-board.patch;
        }
    ];

    # The arm64 defconfig nixpkgs builds from already has ARCH_ROCKCHIP,
    # MMC_DW_ROCKCHIP (SD), MMC_SDHCI_OF_DWCMSHC (eMMC), RK809/FAN53555
    # regulators, DWMAC_ROCKCHIP, USB_DWC3 and EXT4_FS built in; keep the
    # initrd list short but explicit for the SD root.
    boot.initrd.availableKernelModules = [ "mmc_block" "ext4" ];
    boot.kernelParams = [ "console=tty0" ];

    # SD image layout expected by the stock SPL: the first 16 MiB are not
    # partitioned (0-8 MiB gap, 8-16 MiB = u-boot.itb window), the FAT firmware
    # partition starts at 16 MiB and the ext4 root follows it. The u-boot.itb
    # goes into the 8 MiB offset of the image after the build (see README.md).
    sdImage = {
        firmwarePartitionOffset = 16;
        populateFirmwareCommands = "";
        populateRootCommands = ''
            mkdir -p ./files/boot
            ${config.boot.loader.generic-extlinux-compatible.populateCmd} -c ${config.system.build.toplevel} -d ./files/boot
        '';
    };
}
