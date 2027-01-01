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
