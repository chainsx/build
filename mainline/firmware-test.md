# A7Z firmware test

Use a disposable QEMU 10.2.1 source tree. The patch changes the virt machine and the Arm CPU model.
Install Python 3, Meson, Ninja, pkg-config, GLib and libfdt development files.

Run from the build repository. Set `image` to the standard edge CLI image.

```sh
src=/path/to/qemu-10.2.1
patch -d "$src" -p1 < mainline/patches/qemu-a7z.patch
mkdir "$src/a7z"
(
    cd "$src/a7z"
    ../configure --target-list=aarch64-softmmu --disable-install-blobs \
        --disable-docs --disable-werror --disable-tools --disable-user \
        --disable-guest-agent --without-default-features --without-default-devices \
        --enable-tcg --enable-fdt=system
    ninja qemu-system-aarch64
)
for ram in 1024 4096; do
    python3 mainline/verify-a7z-firmware.py "$image" --ram "$ram" \
        --qemu "$src/a7z/qemu-system-aarch64"
done
```

The test checks BOOT0, TOC1, SCP and firmware headers before emulation.
Each run uses a temporary SD copy. Allow 4 GiB of free space per run.

QEMU starts one Cortex-A55 at the BL31 monitor header.
The test injects the SoC ID, card detect level and trained DRAM size.
The model places GICv3 and UART0 at the A733 addresses.
An A64 SD controller handles U-Boot PIO reads. Other peripheral registers use passive memory.

BL31 must register GICR frames before the boot CPU probes its redistributor.
The old firmware stops after reporting SPI 287. The model then reports a missing GICR frame.
The test requires the SD boot script, initramfs checksum and Linux A7Z machine banner in order.

This test skips BOOT0 execution, SCP startup and DRAM training.
It cannot verify board power, SD timing, secondary CPUs, Wi-Fi or physical acceleration.
Use an unmodified QEMU virt machine for separate root filesystem tests.
