# Radxa Cubie A7Z

## Armbian

Build a standard Debian 13 CLI image. Run one command from the build repository.

```sh
./compile.sh build BOARD=radxa-cubie-a7z BRANCH=vendor RELEASE=trixie BUILD_MINIMAL=no BUILD_DESKTOP=no KERNEL_CONFIGURE=no COMPRESS_OUTPUTIMAGE=sha,img
./compile.sh build BOARD=radxa-cubie-a7z BRANCH=edge RELEASE=trixie BUILD_MINIMAL=no BUILD_DESKTOP=no KERNEL_CONFIGURE=no COMPRESS_OUTPUTIMAGE=sha,img GIT_SKIP_SUBMODULES=yes KERNEL_GIT_CACHE_TTL=0 UBOOT_GIT_CACHE_TTL=0
```

| Branch | Bootloader and kernel | Console |
| --- | --- | --- |
| vendor | Allwinner U-Boot 2018.07 and Linux 6.6 | ttyAS0 |
| edge | U-Boot v2026.10, TF-A and Linux 7.3 with A733 patches | ttyS0 |

Use 115200 8N1. The edge build targets SD boot on the LPDDR4 A7Z.
It still uses vendor BOOT0 and SCP firmware. Use the vendor branch for UFS boot.
The image writes BOOT0 at 128 KiB and TOC1 at 12 MiB.
BL31 starts at 0x48001000 after the monitor header. U-Boot starts at 0x4a000000.
The SD bus supports four-bit UHS SDR104 at 200 MHz.
After GIC initialization, expect `Detected Allwinner A733`, `Found U-Boot DTB` and the U-Boot banner.
The edge build fetches the pinned TF-A libfdt submodule separately.

## Edge drivers

| Device | Kernel module | Interface |
| --- | --- | --- |
| BXM-4-64 GPU | `powervr` | PowerVR DRM |
| VIP9000 NPU | `etnaviv` | Etnaviv DRM |
| Video decoder | `sunxi-cedrus` | V4L2 requests for H.264 and HEVC |
| Video encoder | `sunxi-cedrus-enc` | Stateful V4L2 with NV12 input and H.264 or HEVC output |

The Armbian image reserves 128 MiB of CMA for video buffers.
The GPU needs `powervr/rogue_36.56.104.183_v1.fw` under `/lib/firmware`.
Use the vendor kernel for libraries that require `pvrsrvkm` or `galcore`.

The onboard AIC8800D80 uses USB host 1. The edge package selects 64-byte transmit alignment.
Check `cat /sys/module/aic8800_fdrv_usb/parameters/align_param` and `nmcli device status` after boot.
The standalone kernel needs a separate AIC8800 USB driver and firmware.

## Offline checks

Run `./mainline/verify-a7z-branches.sh` to check branch selection and Git cache isolation.
The test needs Bash, Git and tar. It uses temporary repositories.

Pass an uncompressed vendor or edge image and its matching U-Boot package.

```sh
./mainline/verify-a7z-image.sh path/to/image.img path/to/linux-u-boot.deb --cli
```

Install e2fsprogs, fdisk, initramfs-tools-core, device-tree-compiler, kmod and Python 3.
Allow space for a temporary copy of the root partition.
The check reads the boot sectors, filesystem, UUID, kernel, DTBs and initramfs.
It checks Extlinux and driver versions on vendor.
On edge, it also checks the boot script, accelerator modules, clocks, resets, power domains and GPU firmware.
Use [the firmware test](firmware-test.md) to check the handoff from BL31 through U-Boot to Linux.
A separate QEMU virt test reached the Debian login.
Virtual devices passed V4L2 format and buffer tests.
Boot and acceleration on A7Z hardware remain untested.

## Standalone build

Install ARM64 cross-build tools, dtc, fdtget and the Python dtschema tools.
Use a separate work directory. The scripts pin upstream revisions and verify the patched trees.

```sh
JOBS=$(nproc) ./mainline/build.sh /path/to/a733/mainline
./mainline/verify-patches.sh /path/to/a733/mainline
./mainline/schema.sh /path/to/a733/mainline
```

Find the binaries and SHA256SUMS in the work directory under out.
Use boot-area.bin only with an empty image. It overlaps the partition table.

## A733 references

- [A7Z V1.10 bring-up](https://github.com/paulojjj/sun60i-a733-bringup/blob/5cddc206838387e54e1e8d5d1560ca46108f1d6a/docs/achados/0042-a7z-first-boot.md)
  reports SD and EHCI1 Wi-Fi with PM0 and PM1. That test uses vendor U-Boot and Linux 7.4.
- [A7S firmware](https://github.com/DockSeed/a733-bootchain/tree/797a561442a471d67985474fed440ed1dce18fa3/patches/tf-a)
  covers GICR discovery, CPU power and watchdog reset. Its SPL and SRAM layout differ from A7Z.
- [A7S Linux 7.3](https://github.com/DockSeed/a7s-linux-mainline/tree/d09f986c5725dc8e0a996da6e60e3a8715911b7d/patches)
  documents GPU PLL limits and PCK-600 state at boot. Keep A7Z pin and supply settings.
