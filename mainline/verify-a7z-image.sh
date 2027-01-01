#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Check an A7Z SD image without mounting it or opening a block device.
set -euo pipefail
export LC_ALL=C
image=$(realpath "${1:?Pass an Armbian A7Z image}")
package=$(realpath "${2:?Pass the matching U-Boot DEB}")
[[ -f $image && -f $package ]]
[[ $# == 2 || ( $# == 3 && $3 == --cli ) ]]
here=$(dirname "$(realpath "$0")")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
dpkg-deb -x "$package" pkg
files=(boot0_sdcard.bin:131072 boot_package.fex:12582912)
case $(dpkg-deb -f "$package" Package) in
    linux-u-boot-radxa-cubie-a7z-vendor)
        branch=vendor
        offset=16
        files+=(boot0_ufs.bin:1056768)
        ;;
    linux-u-boot-radxa-cubie-a7z-edge)
        branch=edge
        offset=32
        ;;
    *) echo 'Expected an A7Z U-Boot package' >&2; exit 1 ;;
esac
boot=pkg/usr/lib/linux-u-boot-$branch-radxa-cubie-a7z
for item in "${files[@]}"; do
    file=$boot/${item%:*}
    test -s "$file"
    cmp -n "$(stat -c %s "$file")" -i "${item#*:}:0" "$image" "$file"
done
sfdisk -d "$image" | grep -E "start= *$((offset * 2048)),.*type=83" >/dev/null
dd if="$image" of=root.ext4 bs=1M skip="$offset" conv=sparse status=none
e2fsck -fn root.ext4
if [[ ${3:-} == --cli ]]; then
    debugfs -R 'cat /var/lib/dpkg/status' root.ext4 | awk '
        /^Package: / { pkg = $2 }
        /^Status: install ok installed$/ { print pkg }
    ' >installed
    for pkg in network-manager iperf3 mc wireless-regdb iw wpasupplicant "armbian-bsp-cli-radxa-cubie-a7z-$branch"; do
        grep -Fx "$pkg" installed
    done
    if grep -Eq '^(armbian-desktop-.*|gdm3|sddm|lightdm)$' installed; then
        echo 'Unexpected desktop package' >&2
        exit 1
    fi
    echo 'Standard CLI packages present'
fi
dtb=allwinner/sun60i-a733-cubie-a7z.dtb
uuid=$(blkid -s UUID -o value root.ext4)
function boot_link() {
    debugfs -R "stat /boot/$1" root.ext4 | sed -n 's/^Fast link dest: "\(.*\)"$/\1/p'
}

if [[ $branch == vendor ]]; then
    debugfs -R 'cat /boot/extlinux/extlinux.conf' root.ext4 >extlinux.conf
    grep -Eq '^[[:space:]]*kernel /boot/Image$' extlinux.conf
    grep -Eq '^[[:space:]]*initrd /boot/initrd\.img$' extlinux.conf
    grep -F "fdt /boot/dtb/$dtb" extlinux.conf
    grep -F "root=UUID=$uuid" extlinux.conf | grep -F 'console=ttyAS0,115200n8'
    release=$(boot_link Image)
    [[ $release == vmlinuz-6.6.*-vendor-sun60iw2 ]]
    release=${release#vmlinuz-}
    [[ $(boot_link initrd.img) == "initrd.img-$release" && $(boot_link dtb) == "dtb-$release" ]]
    debugfs -R "dump /boot/vmlinuz-$release Image" root.ext4
    debugfs -R "dump /boot/initrd.img-$release initrd" root.ext4
    debugfs -R "dump /boot/dtb-$release/$dtb dtb" root.ext4
    [[ $(od -An -tx1 -j56 -N4 Image | tr -d ' ') == 41524d64 ]]
    lsinitramfs initrd >initrd-list
    grep -Fx init initrd-list
    grep -Ex '(usr/)?bin/sh' initrd-list
    grep -Ex '(usr/)?lib/ld-linux-aarch64\.so\.1' initrd-list
    [[ $(fdtget dtb / model) == 'Radxa Cubie A7Z' ]]
    sd=/soc@3000000/sdmmc@4020000
    [[ $(fdtget -tu dtb "$sd" max-frequency) == 200000000 && $(fdtget -tu dtb "$sd" bus-width) == 4 ]]
    fdtget -p dtb "$sd" | grep -Fx sd-uhs-sdr104
    modules=/usr/lib/modules/$release
    debugfs -R "cat $modules/modules.dep" root.ext4 >modules.dep
    for mod in galcore pvrsrvkm aic_load_fw_usb aic8800_fdrv_usb aic_btusb_usb; do
        path=$(awk -F: -v mod="$mod" '$1 ~ ("/" mod "[.]ko([.].*)?$") {print $1; exit}' modules.dep)
        [[ -n $path ]]
        debugfs -R "dump $modules/$path ${path##*/}" root.ext4
        [[ $(modinfo -F vermagic "./${path##*/}") == "$release "* ]]
    done
    echo 'A7Z vendor image checks passed'
    exit 0
fi

python3 -B "$here/verify-a7z-firmware.py" "$image" --package-dir "$boot"
debugfs -R 'cat /etc/systemd/system/serial-getty@ttyS0.service.d/10-baud.conf' root.ext4 |
    grep -F -- "-o '-- \\\\u' --noreset --noclear 115200"
debugfs -R 'cat /boot/armbianEnv.txt' root.ext4 >env.txt
grep -Fx 'branch=edge' env.txt
grep -Fx "rootdev=UUID=$uuid" env.txt
grep -Fx "fdtfile=$dtb" env.txt
release=$(boot_link Image)
[[ $release == vmlinuz-7.3.*-edge-sun60iw2 ]]
release=${release#vmlinuz-}
[[ $(boot_link uInitrd) == "uInitrd-$release" && $(boot_link dtb) == "dtb-$release" ]]
modules=/usr/lib/modules/$release
debugfs -R "dump /boot/config-$release config" root.ext4
debugfs -R "dump $modules/modules.dep modules.dep" root.ext4
for feature in MMC_SUNXI=y SERIAL_8250_DW=y PINCTRL_SUN60I_A733=y MFD_AXP20X_I2C=y REGULATOR_AXP20X=y \
               USB_EHCI_HCD_PLATFORM=y AIC8800_SDK_USB=m AIC8800_SDK_BTUSB=m \
               SUN60I_A733_CCU=y SUN55I_PCK600=y DMA_CMA=y CMA_SIZE_MBYTES=128 \
               DRM_POWERVR=m DRM_ETNAVIV=m VIDEO_SUNXI_CEDRUS=m VIDEO_SUNXI_CEDRUS_ENCODER=m; do
    grep -Fx "CONFIG_$feature" config || { echo "Missing CONFIG_$feature" >&2; exit 1; }
done
firmware=powervr/rogue_36.56.104.183_v1.fw
debugfs -R "dump /usr/lib/firmware/$firmware rogue.fw" root.ext4
function check_module() {
    local mod=$1 compatible=$2 path file
    path=$(awk -F: -v mod="$mod" '$1 ~ ("/" mod "[.]ko([.].*)?$") {print $1; exit}' modules.dep)
    [[ -n $path ]] || { echo "Missing module $mod" >&2; exit 1; }
    file=./${path##*/}
    debugfs -R "dump $modules/$path $file" root.ext4
    [[ $(modinfo -F vermagic "$file") == "$release "* ]]
    if [[ $compatible == usb:* ]]; then
        modinfo -F alias "$file" | grep -F "$compatible"
    else
        modinfo -F alias "$file" | grep -Fx "of:N*T*C$compatible"
    fi
    if [[ $mod == powervr ]]; then
        modinfo -F firmware "$file" | grep -Fx "$firmware"
    elif [[ $mod == aic8800_fdrv_usb ]]; then
        modinfo -F parm "$file" | grep -E '^align_param:.*\(int\)$'
    fi
}
for mod in aic_load_fw_usb aic8800_fdrv_usb aic_btusb_usb; do
    check_module "$mod" usb:vA69Cp8D81
done
debugfs -R 'cat /usr/lib/modprobe.d/a7z-aic8800.conf' root.ext4 |
    grep -Fx 'options aic8800_fdrv_usb align_param=64'
for file in fmacfw_8800d80_h_u02.bin {fmacfw,fw_adid,fw_patch,fw_patch_table}_8800d80_u02.bin; do
    debugfs -R "dump /usr/lib/firmware/aic8800/USB/aic8800D80/$file $file" root.ext4
    test -s "$file"
done
check_module powervr img,img-rogue
check_module etnaviv vivante,gc
check_module sunxi-cedrus allwinner,sun60i-a733-video-engine
check_module sunxi-cedrus-enc allwinner,sun60i-a733-video-engine-enc
for name in Image uInitrd dtb; do
    target=$(boot_link "$name")
    test -n "$target"
    if [[ $name == dtb ]]; then target=$target/$dtb; fi
    debugfs -R "dump /boot/$target $name" root.ext4
    test -s "$name"
done
sd=/soc@0/mmc@4020000
[[ $(fdtget -tu dtb "$sd" max-frequency) == 200000000 ]]
[[ $(fdtget -tu dtb "$sd" bus-width) == 4 ]]
fdtget -p dtb "$sd" | grep -Fx sd-uhs-sdr50
fdtget -p dtb "$sd" | grep -Fx sd-uhs-sdr104
debugfs -R 'dump /boot/boot.scr boot.scr' root.ext4
python3 -B - "$here" "$boot" <<'PY'
import runpy
import struct
import sys
import zlib
from pathlib import Path

here, boot = map(Path, sys.argv[1:])
check_dt = runpy.run_path(str(here / "pack.py"))["check_dt"]
check_dt(boot / "u-boot.dtb")
check_dt(Path("dtb"), linux=True)
fw = Path("rogue.fw").read_bytes()
if len(fw) <= 4096 or len(fw) % 4096:
    sys.exit("Invalid PowerVR firmware size")
version, length, _, _, bvnc, _, flags, major = struct.unpack_from("<4IQIIH", fw, -4096)
if (version, length, bvnc, flags & 1, major) != (3, 48, (36 << 48) | (56 << 32) | (104 << 16) | 183, 1, 1):
    sys.exit("Incompatible PowerVR firmware for BVNC 36.56.104.183")
print("PowerVR firmware matches BVNC 36.56.104.183")
for path, kind in [("boot.scr", 6), ("uInitrd", 3)]:
    data = bytearray(Path(path).read_bytes())
    magic, crc, _, size, _, _, payload_crc = struct.unpack_from(">7I", data)
    struct.pack_into(">I", data, 4, 0)
    if (magic != 0x27051956 or data[30] != kind or size != len(data) - 64 or
            zlib.crc32(data[:64]) != crc or zlib.crc32(data[64:]) != payload_crc):
        sys.exit(f"Invalid U-Boot header or data in {path}")
    if path == "boot.scr":
        script = (here.parent / "config/bootscripts/boot-sun60iw2.cmd").read_bytes()
        if data[72:] != script:
            sys.exit("The image contains a different boot script")
    else:
        Path("initrd").write_bytes(data[64:])
kernel = Path("Image").read_bytes()
if b"Linux version 7.3.0-edge-sun60iw2 (build@sun60i)" not in kernel:
    sys.exit("Unexpected Linux build banner")
header = kernel[:64]
offset, size = struct.unpack_from("<QQ", header, 8)
limit = (0x48000000 - Path("initrd").stat().st_size) & ~4095
if header[56:60] != b"ARM\x64" or not size or 0x41000000 + offset + size > limit:
    sys.exit("Invalid arm64 kernel or insufficient space below BL31")
PY
debugfs -R "dump /boot/initrd.img-$release initrd.img" root.ext4
cmp initrd initrd.img
lsinitramfs initrd >initrd-list
grep -Fx init initrd-list
grep -Ex '(usr/)?bin/sh' initrd-list
grep -Ex '(usr/)?lib/ld-linux-aarch64\.so\.1' initrd-list
echo 'A7Z edge image checks passed'
