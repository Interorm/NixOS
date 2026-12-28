# hag — NixOS on the Home Assistant Green

Nabu Casa Home Assistant Green: Rockchip RK3566 (4x Cortex-A55), 4 GiB RAM,
32 GB eMMC, microSD slot, Gigabit Ethernet, 2x USB-A 2.0, HDMI, PCF8563 RTC.
No Wi-Fi/Bluetooth, no accessible serial console.

## Boot chain — what must never be written

1. RK3566 BootROM runs a stock first-stage SPL. The SPI NOR holds
   `U-Boot SPL 2023.07.02`, the eMMC (LBA 64–16383) a `U-Boot SPL 2026.04`.
   **Never write eMMC LBA 64–16383 or the entire SPI NOR** — with no serial
   console a damaged loader cannot be repaired.
2. The SPL probes the **microSD first**: if raw **LBA 16384 (8 MiB)** of the
   card starts with FDT magic (`0xd00dfeed`), it loads that `u-boot.itb`
   (FIT: uncompressed, sha256, ATF firmware at fixed load addresses);
   otherwise it loads the eMMC's copy.
3. HAOS's U-Boot runs `bootflow scan` and finds `/boot/extlinux/extlinux.conf`
   on the ext4 root — which is what `boot.loader.generic-extlinux-compatible`
   generates.

So NixOS boots from microSD with the stock loader untouched: take the
`u-boot.itb` out of the official `haos_green-18.4.img.xz` (last release with
Green assets), write it to byte offset 8 MiB of the NixOS SD image, flash.
Card out → stock HAOS on eMMC boots as before.

## Layout of the SD image (`system.build.sdImage`)

| Offset | Content |
|---|---|
| 0–8 MiB | gap (MBR at sector 0) |
| 8–16 MiB | `u-boot.itb` (written after build, see below) |
| 16 MiB  | FAT `FIRMWARE` partition (empty; 30 MiB) |
| 46 MiB  | ext4 root (`/boot` inside it: kernel, initrd, dtbs, extlinux.conf) |

## Building the card

```bash
# 1. Build the SD image (aarch64; build it on the aarch64 WSL natively)
nix build .#nixosConfigurations.hag.config.system.build.sdImage
zstd -d result/sd-image/*.img.zst -o hag.img

# 2. Extract the FIT the stock SPL expects from the official HAOS image
curl -LO https://github.com/home-assistant/operating-system/releases/download/18.4/haos_green-18.4.img.xz
xz -dk haos_green-18.4.img.xz
xxd -s 0x800000 -l 4 haos_green-18.4.img    # must print d00dfeed
dd if=haos_green-18.4.img of=u-boot.itb bs=1M skip=8 count=8

# 3. Put the FIT into the image at 8 MiB, then verify
dd if=u-boot.itb of=hag.img bs=1M seek=8 conv=notrunc
xxd -s 0x800000 -l 4 hag.img                # must print d00dfeed

# 4. Flash hag.img to the microSD card (raw, whole device)
```

Insert the card, connect Ethernet + power. Card out → HAOS boots from eMMC.

## Hardware quirks

- `mmcblk0` = eMMC, `mmcblk1` = microSD (DTS aliases `mmc0`/`mmc1`).
- After a reset the stock SPL re-initialises the SD at 3.3 V; if the OS
  switched the card to UHS-I 1.8 V the next boot can fall through to the eMMC.
  Power-cycle if `reboot` lands in HAOS.
- Accelerators (NPU, Mali GPU, MPP/RGA codecs) are vendor-kernel territory and
  do not work on mainline — irrelevant for an auxiliary server.

## Make NixOS permanent on the eMMC (free the microSD)

Run as **root** over ssh from the SD-booted NixOS (the host authorises your key
for root; there is no other user). `mmcblk0` = eMMC (target), `mmcblk1` =
microSD — check `lsblk` and `findmnt /` first. This erases HAOS on the eMMC; the
stock SPL (LBA 64–16383) and the SPI NOR are not touched.

```bash
# 1. save the proven U-Boot FIT from the SD card's 8 MiB window
dd if=/dev/mmcblk1 bs=1M skip=8 count=8 of=/root/u-boot-green.itb status=progress
sha256sum /root/u-boot-green.itb    # 15eea2ff...d485

# 2. wipe only the old partition tables: first and last 32 KiB of the eMMC
dd if=/dev/zero of=/dev/mmcblk0 bs=512 count=64 conv=notrunc status=progress
SZ=$(blockdev --getsz /dev/mmcblk0)
dd if=/dev/zero of=/dev/mmcblk0 bs=512 seek=$((SZ-64)) count=64 conv=notrunc status=progress

# 3. same layout as the SD image: FAT FIRMWARE (30 MiB) at 16 MiB, then ext4 root.
#    p2 MUST carry the bootable flag: U-Boot `bootflow scan` runs with
#    BOOTFLOWIF_ONLY_BOOTABLE and, when no partition is flagged bootable,
#    scans only partition 1 - where extlinux.conf is not.
sfdisk /dev/mmcblk0 <<'EOF'
label: dos
unit: sectors
start=32768, size=61440, type=c
start=94208, type=83, bootable
EOF
partprobe /dev/mmcblk0
sfdisk -d /dev/mmcblk0 | grep p2    # expect: type=83, bootable

# 4. format with the labels the config expects
mkfs.vfat -F 32 -n FIRMWARE /dev/mmcblk0p1
mkfs.ext4 -L NIXOS_SD -F /dev/mmcblk0p2

# 5. the verified U-Boot FIT into the eMMC's 8 MiB window
dd if=/root/u-boot-green.itb of=/dev/mmcblk0 bs=1M seek=8 conv=notrunc status=progress
dd if=/dev/mmcblk0 bs=1M skip=8 count=1 status=none | od -An -tx1 -N4   # d0 0d fe ed
dd if=/dev/mmcblk0 bs=512 skip=64 count=4 status=none | od -An -tc      # RKNS (SPL intact)

# 6. install the system from the flake (closure already in the store from the
#    WSL rebuild; public repo, so clone as root on the HAG)
git clone https://github.com/Interorm/NixOS /root/NixOS
mount /dev/mmcblk0p2 /mnt
mkdir -p /mnt/boot/firmware
mount /dev/mmcblk0p1 /mnt/boot/firmware
cd /root/NixOS && nixos-install --root /mnt --flake .#hag --no-root-passwd

# optional: keep the running (SD) system's SSH host identity so existing
# known_hosts entries stay valid instead of generating fresh keys on first boot
cp -a /etc/ssh/ssh_host_* /mnt/etc/ssh/

ls /mnt/boot/extlinux/extlinux.conf
ls /mnt/boot/nixos/*/rockchip/rk3566-ha-green.dtb
umount /mnt/boot/firmware /mnt

# 7. poweroff, pull the microSD, power on: findmnt / -> /dev/mmcblk0p2
```

After the eMMC boot is confirmed, reformat the SD card for other use. Do not
reinsert the old NixOS SD image: the SPL boots the SD first and both roots
carry the label `NIXOS_SD`. Never `dd` a whole disk image onto `/dev/mmcblk0` —
the image is zero in the loader area and would wipe the eMMC SPL.

## Restore to stock

Flash the official HA Green installer image (`haos_green-*.img.xz`) per the
HAOS release notes; it rewrites the whole eMMC, loader included.
