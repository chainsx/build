# Radxa Cubie A7Z

## Armbian

Run from the build repository. Select one branch.

```sh
./compile.sh build BOARD=radxa-cubie-a7z BRANCH=vendor RELEASE=trixie BUILD_MINIMAL=yes BUILD_DESKTOP=no KERNEL_CONFIGURE=no
./compile.sh build BOARD=radxa-cubie-a7z BRANCH=edge RELEASE=trixie BUILD_MINIMAL=yes BUILD_DESKTOP=no KERNEL_CONFIGURE=no COMPRESS_OUTPUTIMAGE=sha,img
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

## Offline checks

Run `./mainline/verify-a7z-branches.sh` to check branch selection and Git cache isolation.
The test needs Bash, Git and tar. It uses temporary repositories.

Pass an uncompressed vendor or edge image and its matching U-Boot package.

```sh
./mainline/verify-a7z-image.sh path/to/image.img path/to/linux-u-boot.deb
```

Install e2fsprogs, fdisk, initramfs-tools-core, device-tree-compiler, kmod and Python 3.
Allow space for a temporary copy of the root partition.
The check reads the boot sectors, filesystem, UUID, kernel, DTBs and initramfs.
It checks Extlinux and driver versions on vendor.
On edge, it also checks the boot script, accelerator modules, clocks, resets, power domains and GPU firmware.
QEMU booted the edge kernel and initramfs to a Debian 13 login.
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
