#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Create the Radxa Cubie A7Z Allwinner TOC1 boot package for Armbian."""

from __future__ import annotations

import argparse
import struct
from pathlib import Path


BL31 = 0x48000000
BL33 = 0x4A000000
HEADER = struct.Struct("<I8s4I8s8sI")


def require(condition: bool, detail: str) -> None:
    if not condition:
        raise ValueError(detail)


def check_elf(path: Path, entry: int) -> bytes:
    data = path.read_bytes()
    require(data[:6] == b"\x7fELF\x02\x01", f"{path} is not an AArch64 ELF")
    require(struct.unpack_from("<H", data, 18)[0] == 183, f"wrong machine in {path}")
    require(struct.unpack_from("<Q", data, 24)[0] == entry, f"wrong entry in {path}")
    return data


def check_bl31(path: Path, binary: bytes) -> None:
    start = BL31 + 4096
    elf = check_elf(path, start)
    phoff, = struct.unpack_from("<Q", elf, 32)
    stride, count = struct.unpack_from("<HH", elf, 54)
    image = bytearray()
    for i in range(count):
        kind, _, offset, _, addr, size, memsize, _ = struct.unpack_from(
            "<II6Q", elf, phoff + i * stride)
        if kind != 1:  # PT_LOAD
            continue
        require(start <= addr and addr + memsize <= BL31 + 0x200000,
                "BL31 segment outside reserved memory")
        require(size <= memsize and offset + size <= len(elf), "invalid BL31 segment")
        if size:
            pos = addr - start
            require(pos >= len(image), "overlapping BL31 segments")
            image.extend(bytes(pos - len(image)))
            image.extend(elf[offset:offset + size])
    require(image == binary, "bl31.bin does not match bl31.elf")


DTB_OFFSET = 0x4F0
UBOOT_MAGIC = b"uboot\0\0\0"
TOC_HEADER = struct.Struct("<16s6I20x4s")
TOC_ITEM = struct.Struct("<64s4I284x4s")
TOC_MAGIC = 0x89119800
STAMP_VALUE = 0x5F0A6C39


def check_uboot(data: bytes) -> None:
    require(len(data) >= DTB_OFFSET + 4 and data[4:12] == UBOOT_MAGIC,
            "invalid Allwinner U-Boot header")


def pad(data: bytearray, alignment: int) -> None:
    data.extend(bytes(-len(data) % alignment))


def update_checksum(data: bytearray, offset: int) -> None:
    struct.pack_into("<I", data, offset, STAMP_VALUE)
    checksum = sum(word for word, in struct.iter_unpack("<I", data))
    struct.pack_into("<I", data, offset, checksum & 0xFFFFFFFF)


def boot_package(uboot: bytes, monitor: bytes, scp: bytes) -> bytearray:
    check_uboot(uboot)
    offset, = struct.unpack_from("<I", uboot, DTB_OFFSET)
    require(offset >= DTB_OFFSET + 4 and offset + 8 <= len(uboot),
            "missing DTB or invalid DTB offset in U-Boot")
    magic, size = struct.unpack_from(">II", uboot, offset)
    require(magic == 0xD00DFEED and size == len(uboot) - offset,
            "invalid embedded DTB in U-Boot")
    items = ((b"u-boot", uboot), (b"monitor", monitor), (b"scp", scp))
    data = bytearray(TOC_HEADER.size + len(items) * TOC_ITEM.size)
    for index, (name, payload) in enumerate(items):
        require(payload, f"empty {name.decode()} image")
        pad(data, 1024)
        TOC_ITEM.pack_into(data, TOC_HEADER.size + index * TOC_ITEM.size,
                           name, len(data), len(payload), 0, 3, b"IIE;")
        data.extend(payload)
    pad(data, 16 * 1024)
    TOC_HEADER.pack_into(data, 0, b"sunxi-package", TOC_MAGIC, 0, 0, 0,
                         len(items), len(data), b"MIE;")
    update_checksum(data, 20)
    return data


def check_boot0(data: bytes) -> None:
    require(len(data) >= 0xB00 and data[4:12] == b"eGON.BT0",
            "invalid A7Z boot0 image")
    require(struct.unpack_from("<II", data, 16) == (245760, 48),
            "unexpected A7Z boot0 layout")
    length, = struct.unpack_from("<I", data, 16)
    require(len(data) in (length, 262144) and not any(data[length:]),
            "invalid A7Z boot0 length or padding")
    check = bytearray(data[:length])
    update_checksum(check, 12)
    require(check == data[:length], "bad A7Z boot0 checksum")
    require(struct.unpack_from("<II", data, 0x38) == (1800, 8),
            "A7Z boot0 is not the expected LPDDR4 image")


def pack(uboot_dir: Path, bl31: Path, boot0_path: Path, scp_path: Path, output_dir: Path) -> None:

    uboot_elf = uboot_dir / "u-boot"
    uboot_bin = uboot_dir / "u-boot.bin"
    uboot_dtb = uboot_dir / "u-boot.dtb"
    uboot_nodtb = uboot_dir / "u-boot-nodtb.bin"
    check_elf(uboot_elf, BL33)
    bl31_data = bl31.read_bytes()
    require(len(bl31_data) > 0x1000, "BL31 image is empty or truncated")
    check_bl31(bl31.with_suffix(".elf"), bl31_data)

    data = bytearray(uboot_bin.read_bytes())
    dtb = uboot_dtb.read_bytes()
    offset = uboot_nodtb.stat().st_size
    require(offset % 8 == 0 and data[offset:] == dtb, "u-boot.bin does not contain the expected DTB")
    require(struct.unpack_from("<QQ", data, 2048) == (BL33, offset), "wrong U-Boot link layout")
    jump, = struct.unpack_from("<I", data)
    require(jump >> 26 == 5 and 2048 <= (jump & 0x3FFFFFF) * 4 < offset,
            "missing A7Z boot header branch")
    require(not any(data[4:2048]), "A7Z boot header spare area is not empty")

    struct.pack_into("<I8s4I8s8sI", data, 0, jump, b"uboot", STAMP_VALUE, 16384, 0, 0,
                           b"4.0.0", b"2.0.0", BL33)
    struct.pack_into("<I", data, DTB_OFFSET, offset)
    check_uboot(data)

    monitor = bytearray(4096)
    HEADER.pack_into(monitor, 0, 0x14000400, b"monitor", 0, 0, 0, 0,
                     b"CHKv1.0", b"monitor", BL31)
    monitor.extend(bl31_data)
    require(len(monitor) <= 0x200000, "BL31 exceeds its reservation")

    scp = scp_path.read_bytes()
    toc = boot_package(data, monitor, scp)
    check = bytearray(toc)
    update_checksum(check, 20)
    require(check == toc and len(toc) % 16384 == 0, "invalid A7Z TOC1 package")

    output_dir.mkdir(parents=True, exist_ok=True)
    boot0 = boot0_path.read_bytes()
    check_boot0(boot0)
    (output_dir / "boot0_sdcard.bin").write_bytes(boot0)
    (output_dir / "boot_package.fex").write_bytes(toc)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--uboot-dir", type=Path, required=True)
    parser.add_argument("--bl31", type=Path, required=True)
    parser.add_argument("--boot0", type=Path, required=True)
    parser.add_argument("--scp", type=Path, required=True)
    parser.add_argument("--output-dir", type=Path, required=True)
    args = parser.parse_args()
    try:
        pack(args.uboot_dir.resolve(), args.bl31.resolve(), args.boot0.resolve(),
             args.scp.resolve(), args.output_dir.resolve())
    except (OSError, ValueError, struct.error) as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
