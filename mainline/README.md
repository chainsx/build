# Reproducible A733 mainline build

`mainline/` contains the pinned-source manifest, patch series, build scripts,
device-tree schema check, and boot-area packer for Radxa Cubie A7A/A7S/A7Z.

Install the ARM64 cross-build tools, `dtc`, `fdtget`, and the `dtschema`
Python tools first. Run from the build repository root

```sh
JOBS=$(nproc) ./mainline/build.sh /path/to/a733/mainline
./mainline/verify-patches.sh /path/to/a733/mainline
./mainline/schema.sh /path/to/a733/mainline
```

The scripts pin U-Boot v2026.10, a TF-A master snapshot, and Linux v7.3. They
apply only the patches recorded in `revisions`, verify the resulting source
trees, build TF-A, U-Boot, and Linux, and produce `SHA256SUMS` in the output
directory. The packer checks A7Z LPDDR4 BOOT0 handoff, BL31 at `0x48000000`,
U-Boot at `0x4a000000`, UART0, GICv3, SD SDR104 at 200 MHz, and the TOC1
layout.

`boot-area.bin` is intended only for an empty image layout. Do not write it to
the start of an existing SD card or UFS device because it contains boot sectors
that overlap the partition table area. Hardware boot validation is still
pending.

## Armbian integration

The A7Z board keeps the BSP path as the default and exposes the mainline path
through the normal branch selector.

```sh
./compile.sh BOARD=radxa-cubie-a7z BRANCH=vendor
./compile.sh BOARD=radxa-cubie-a7z BRANCH=edge
```

The `edge` path uses Linux 7.3, the mainline U-Boot and TF-A mirrors, and the
A7Z TOC1 packer. It writes BOOT0 at 128 KiB and the TOC1 package at 12 MiB.
The board DT keeps the SD controller at four-bit UHS SDR104 with a 200 MHz
maximum. The `sdc0` tuning warning from the vendor driver is non-fatal and does
not lower the negotiated speed.
