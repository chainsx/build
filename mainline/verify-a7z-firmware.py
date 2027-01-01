#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Check the firmware from an edge image. Optionally boot a disposable SD copy."""

import argparse
import os
from pathlib import Path
import re
import runpy
import selectors
import shutil
import struct
import subprocess
import tempfile
import time

HERE = Path(__file__).resolve().parent
BLOBS = HERE.parent / 'packages/blobs/sunxi/sun60iw2'
PACK = runpy.run_path(str(BLOBS / 'pack-a7z-uboot.py'))
require = PACK['require']


def firmware(image, package=None):
    with image.open('rb') as stream:
        stream.seek(128 * 1024)
        boot0 = (BLOBS / 'boot0_cubie-a7z.fex').read_bytes()
        PACK['check_boot0'](boot0)
        require(stream.read(len(boot0)) == boot0, 'Wrong LPDDR4 BOOT0')
        stream.seek(12 * 1024**2)
        data = stream.read(4 * 1024**2)
    header, item = PACK['TOC_HEADER'], PACK['TOC_ITEM']
    count, length = header.unpack_from(data)[5:7]
    require(count == 3 and length <= len(data), 'Invalid TOC1 extent')
    parts = []
    for i, expected in enumerate((b'u-boot', b'monitor', b'scp')):
        name, pos, size, *_ = item.unpack_from(data, header.size + i * item.size)
        require(name.rstrip(b'\0') == expected and pos + size <= length, 'Invalid TOC1 item')
        parts.append(data[pos:pos + size])
    uboot, monitor, scp = parts
    require(PACK['boot_package'](*parts) == data[:length], 'Invalid TOC1 layout or checksum')
    require(scp == (BLOBS / 'scp_cubie-a7z.bin').read_bytes(), 'Unexpected SCP')
    jump, magic, *_, base = PACK['HEADER'].unpack_from(monitor)
    require((jump, magic.rstrip(b'\0'), base) == (0x14000400, b'monitor', PACK['BL31'])
            and 4096 < len(monitor) <= 0x200000, 'Invalid BL31 monitor')
    jump, *_, base = PACK['HEADER'].unpack_from(uboot)
    dt, = struct.unpack_from('<I', uboot, PACK['DTB_OFFSET'])
    require(jump >> 26 == 5 and 2048 <= (jump & 0x3ffffff) * 4 < dt
            and base == PACK['BL33'] and dt % 8 == 0
            and struct.unpack_from('<QQ', uboot, 2048) == (base, dt), 'Wrong BL33 layout')
    if package:
        original = (package / 'u-boot.bin').read_bytes()
        require(original[:4] == uboot[:4] and original[2048:] == uboot[2048:]
                and (package / 'u-boot.dtb').read_bytes() == uboot[dt:],
                'BL33 or its embedded DTB differs from the package')
        metadata = (package / 'u-boot-metadata.sh').read_bytes()
        revision = re.search(rb'UBOOT_GIT_REVISION="([0-9a-f]{40})"', metadata)
        require(revision and b'U-Boot 2026.10-g' + revision[1][:12] + b' ' in uboot,
                'U-Boot revision differs from the package metadata')
        family = (HERE.parent / 'config/sources/families/sun60iw2.conf').read_bytes()
        pinned = re.search(rb'ATFBRANCH="commit:([0-9a-f]{40})"', family)
        require(pinned and b'(release):g' + pinned[1][:12] + b'\0' in monitor,
                'BL31 revision differs from the A7Z family configuration')
    for payload, pattern in ((monitor, rb'v2\.16\.0\(release\):g[0-9a-f]{12}\0'),
                             (uboot, rb'U-Boot 2026\.10-g[0-9a-f]{12} ')):
        match = re.search(pattern, payload)
        require(match and b'armbian' not in payload.lower(), 'Unexpected firmware version')
        print(match.group().rstrip(b' \0').decode(), flush=True)
    return monitor, uboot


def emulate(qemu, image, ram, monitor, uboot, tmp):
    # BOOT0 writes the trained size into the spare header before BL31 runs.
    bl33 = bytearray(uboot)
    struct.pack_into('<I', bl33, 0x4f8, ram)
    (tmp / 'bl31').write_bytes(monitor)
    (tmp / 'bl33').write_bytes(bl33)
    size = image.stat().st_size
    shutil.copyfile(image, tmp / 'sd')
    os.truncate(tmp / 'sd', 1 << (size - 1).bit_length())
    cmd = [str(qemu), '-machine', 'virt,gic-version=3,secure=on,virtualization=on,its=off',
           '-cpu', 'cortex-a55', '-m', str(ram), '-smp', '1', '-accel', 'tcg',
           '-nographic', '-nodefaults', '-serial', 'stdio', '-monitor', 'none',
           '-no-reboot', '-bios', '/dev/null',
           '-device', 'loader,addr=0x3000024,data=0x19030000,data-len=4',
           '-device', 'loader,addr=0x2000310,data=0x40,data-len=4',
           '-device', 'loader,addr=0x4a000000,file=bl33,force-raw=on',
           '-device', 'loader,addr=0x48000000,file=bl31,force-raw=on,cpu-num=0',
           '-drive', 'id=card,if=none,file=sd,format=raw,snapshot=on',
           '-device', 'sd-card,drive=card']
    markers = (b'Maximum SPI INTID supported: 287', b'Detected Allwinner A733',
               b'Found U-Boot DTB', b'Entry point address = 0x4a000000',
               b'U-Boot 2026.10-g', b'Model: Radxa Cubie A7Z',
               f'DRAM:  {ram // 1024} GiB'.encode(), b'Boot script loaded from mmc 0',
               b'Verifying Checksum ... OK', b'Starting kernel ...',
               b'Linux version 7.3.0-edge-sun60iw2', b'Machine model: Radxa Cubie A7Z')
    log = bytearray()
    with subprocess.Popen(cmd, cwd=tmp, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT) as proc, selectors.DefaultSelector() as sel:
        sel.register(proc.stdout, selectors.EVENT_READ)
        deadline = time.monotonic() + 300
        try:
            while markers[-1] not in log and time.monotonic() < deadline:
                if not sel.select(1):
                    continue
                chunk = os.read(proc.stdout.fileno(), 8192)
                if not chunk:
                    break
                log.extend(chunk)
                print(chunk.decode(errors='replace'), end='', flush=True)
        finally:
            proc.kill()
    print()
    require(b'could not reserve BL31 memory' not in log, 'Check the BL31 reservation')
    pos = 0
    for marker in markers:
        index = log.find(marker, pos)
        require(index >= 0, 'Missing checkpoint ' + marker.decode())
        pos = index + len(marker)
    print(f'Firmware reached Linux with {ram} MiB')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('image', type=Path)
    parser.add_argument('--package-dir', type=Path, help='directory with u-boot.bin and u-boot.dtb')
    parser.add_argument('--qemu', type=Path, help='patched QEMU 10.2.1 executable')
    parser.add_argument('--ram', type=int, choices=(1024, 2048, 4096), default=4096)
    args = parser.parse_args()
    try:
        require(args.image.is_file(), 'Expected a raw image file')
        monitor, uboot = firmware(args.image, args.package_dir)
        if args.qemu:
            with tempfile.TemporaryDirectory() as tmp:
                emulate(args.qemu.resolve(), args.image, args.ram, monitor, uboot, Path(tmp))
    except (OSError, ValueError, struct.error) as error:
        parser.error(str(error))


if __name__ == '__main__':
    main()
