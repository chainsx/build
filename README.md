# Armbian for Radxa Cubie A7Z

Build a standard Debian 13 CLI image for the Allwinner A733 from the `a733` branch.

```sh
./compile.sh build BOARD=radxa-cubie-a7z BRANCH=vendor RELEASE=trixie \
    BUILD_MINIMAL=no BUILD_DESKTOP=no KERNEL_CONFIGURE=no
./compile.sh build BOARD=radxa-cubie-a7z BRANCH=edge RELEASE=trixie \
    BUILD_MINIMAL=no BUILD_DESKTOP=no KERNEL_CONFIGURE=no KERNEL_BTF=no \
    COMPRESS_OUTPUTIMAGE=sha,img GIT_SKIP_SUBMODULES=yes \
    KERNEL_GIT_CACHE_TTL=0 UBOOT_GIT_CACHE_TTL=0
```

| Select | Bootloader and kernel | A7Z status |
| --- | --- | --- |
| `BRANCH=vendor` | [U-Boot 2018.07](https://github.com/chainsx/u-boot-sun60i/tree/main) and [Linux 6.6](https://github.com/chainsx/linux-sun55iw3-vendor/tree/linux-6.6) | Booted from SD on hardware |
| `BRANCH=edge` | [U-Boot 2026.10](https://github.com/chainsx/u-boot-sunxi/tree/main), [TF-A](https://github.com/chainsx/arm-trusted-firmware-sunxi/tree/main) and [Linux 7.3](https://github.com/chainsx/linux-sunxi-mainline/tree/main) | CLI image builds and contains the UART0 24 MHz fix. Hardware retest is pending. |

Find images in `output/images/`. The edge build uses vendor BOOT0 and SCP firmware for the LPDDR4 board.
Edge uses PowerVR DRM for graphics, Etnaviv for inference and Cedrus for H.264 and HEVC video.
Use `vendor` for UFS boot and the [GPU and NPU packages](https://github.com/chainsx/a733-userspace/tree/main).

[Armbian build guide](ARMBIAN.md) · [License](LICENSE)
