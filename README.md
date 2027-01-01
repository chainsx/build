# Armbian for Radxa Cubie A7Z

Build a minimal Debian 13 image for the Allwinner A733 from the `a733` branch.

```sh
./compile.sh build BOARD=radxa-cubie-a7z BRANCH=vendor RELEASE=trixie \
    BUILD_MINIMAL=yes BUILD_DESKTOP=no KERNEL_CONFIGURE=no
```

| Select | Bootloader and kernel | A7Z status |
| --- | --- | --- |
| `BRANCH=vendor` | [U-Boot 2018.07](https://github.com/chainsx/u-boot-sun60i/tree/main) and [Linux 6.6](https://github.com/chainsx/linux-sun55iw3-vendor/tree/linux-6.6) | Booted from SD on hardware |
| `BRANCH=edge` | [U-Boot 2026.10](https://github.com/chainsx/u-boot-sunxi/tree/main), [TF-A](https://github.com/chainsx/arm-trusted-firmware-sunxi/tree/main) and [Linux 7.3](https://github.com/chainsx/linux-sunxi-mainline/tree/main) | Linux reached login in QEMU. A7Z testing pending. |

Find images in `output/images/`. The edge build uses vendor BOOT0 and SCP firmware for the LPDDR4 board.
Edge uses PowerVR DRM for graphics, Etnaviv for inference and Cedrus for H.264 and HEVC video.
Use `vendor` for UFS boot and the [GPU and NPU packages](https://github.com/chainsx/a733-userspace/tree/main).

[A7Z build and verification](mainline/README.md) · [Armbian build guide](ARMBIAN.md) · [License](LICENSE)
