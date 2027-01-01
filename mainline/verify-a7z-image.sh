#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Check the A7Z edge image without mounting it or opening a block device.
set -euo pipefail
export LC_ALL=C
image=$(realpath "${1:?Pass an Armbian A7Z edge image}")
package=$(realpath "${2:?Pass the matching U-Boot DEB}")
[[ -f $image && -f $package ]]
here=$(dirname "$(realpath "$0")")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
dpkg-deb -x "$package" pkg
boot=pkg/usr/lib/linux-u-boot-edge-radxa-cubie-a7z
for item in boot0_sdcard.bin:131072 boot_package.fex:12582912; do
    file=$boot/${item%:*}
    test -s "$file"
    cmp -n "$(stat -c %s "$file")" -i "${item#*:}:0" "$image" "$file"
done
sfdisk -d "$image" | grep -Eq 'start= *65536,.*type=83'
dd if="$image" of=root.ext4 bs=1M skip=32 conv=sparse status=none
e2fsck -fn root.ext4
debugfs -R 'cat /boot/armbianEnv.txt' root.ext4 >env.txt
grep -Fx 'branch=edge' env.txt
grep -Fx "rootdev=UUID=$(blkid -s UUID -o value root.ext4)" env.txt
dtb=allwinner/sun60i-a733-cubie-a7z.dtb
grep -Fx "fdtfile=$dtb" env.txt
for name in Image uInitrd dtb; do
    target=$(debugfs -R "stat /boot/$name" root.ext4 | sed -n 's/^Fast link dest: "\(.*\)"$/\1/p')
    test -n "$target"
    if [[ $name == dtb ]]; then target=$target/$dtb; fi
    debugfs -R "dump /boot/$target $name" root.ext4
    test -s "$name"
done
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
header = Path("Image").read_bytes()[:64]
offset, size = struct.unpack_from("<QQ", header, 8)
limit = (0x48000000 - Path("initrd").stat().st_size) & ~4095
if header[56:60] != b"ARM\x64" or not size or 0x41000000 + offset + size > limit:
    sys.exit("Invalid arm64 kernel or insufficient space below BL31")
PY
lsinitramfs initrd | grep -Fx init
echo 'A7Z edge image checks passed'
