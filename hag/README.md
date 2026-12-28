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

## Restore to stock

Flash the official HA Green installer image (`haos_green-*.img.xz`) per the
HAOS release notes; it rewrites the whole eMMC, loader included.
