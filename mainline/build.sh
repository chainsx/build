#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
work=$(realpath -m "${1:-$PWD/mainline}")
jobs=${JOBS:-$(nproc)}
export LC_ALL=C ARCH=arm64
"$here/prepare.sh" "$work"
out=$work/out
mkdir -p "$out"
(
    cd "$work/arm-trusted-firmware"
    unset ARCH
    make -j"$jobs" PLAT=sun60i_a733 bl31
    make -j"$jobs" PLAT=sun60i_a733 BUILD_BASE="$out/tfa-boot0" SUNXI_BOOT0_HEADER=1 bl31
    cp build/sun60i_a733/release/bl31.bin "$out/bl31-spl.bin"
    cp "$out/tfa-boot0/sun60i_a733/release/bl31.bin" "$out/bl31-boot0.bin"
)
(
    cd "$work/u-boot"
    export ARCH=arm
    make radxa_cubie_a7z_defconfig
    make -j"$jobs" u-boot.bin u-boot.dtb
    make savedefconfig
    cmp defconfig configs/radxa_cubie_a7z_defconfig
    cp u-boot.bin u-boot.dtb "$out/"
)
(
    cd "$work/linux"
    export LOCALVERSION=-a733
    make defconfig
    scripts/config -d LOCALVERSION_AUTO
    make olddefconfig
    make -j"$jobs" W=1 allwinner/sun60i-a733-cubie-a7{a,s,z}.dtb
    make -j"$jobs" Image modules
    release=$(make -s kernelrelease)
    test "$release" = 7.3.0-a733
    make -j"$jobs" INSTALL_MOD_PATH="$out/modules" INSTALL_MOD_STRIP=1 modules_install
    cp arch/arm64/boot/{Image,dts/allwinner/sun60i-a733-cubie-a7z.dtb} "$out/"
    cp .config "$out/config-$release"
    for module in gpu/drm/imagination/powervr gpu/drm/etnaviv/etnaviv \
                  staging/media/sunxi/cedrus/sunxi-cedrus \
                  staging/media/sunxi/cedrus/encoder/sunxi-cedrus-enc; do
        test -s "$out/modules/lib/modules/$release/kernel/drivers/$module.ko"
    done
    tar -C "$out/modules" --exclude="lib/modules/$release/build" -cJf "$out/modules.tar.xz" "lib/modules/$release"
)
python3 -B "$here/pack.py" "$work" "$work/vendor"
cp "$here"/{extlinux.conf,revisions} "$out/"
(
    cd "$out"
    sha256sum -- Image *.dtb boot0_*.bin boot_package.fex boot-area.bin bl31-*.bin u-boot.bin \
        modules.tar.xz extlinux.conf revisions config-7.3.0-a733 >SHA256SUMS
    sha256sum -c SHA256SUMS
)
