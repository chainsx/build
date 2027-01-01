#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Pack the Cubie A7Z SD boot area. Never write a block device."""
from pathlib import Path
import argparse
import struct
import subprocess
import sys

BL31 = 0x48000000
BL33 = 0x4A000000
DTB = "sun60i-a733-cubie-a7z.dtb"
HEADER = struct.Struct("<I8s4I8s8sI")


def require(condition, detail):
    if not condition:
        raise ValueError(detail)


def check_elf(path, entry):
    data = path.read_bytes()
    require(data[:6] == b"\x7fELF\x02\x01" and
            struct.unpack_from("<H", data, 18)[0] == 183 and
            struct.unpack_from("<Q", data, 24)[0] == entry, f"wrong ELF entry or machine in {path}")


def fdt(file, node, prop, fmt="s"):
    return subprocess.check_output(["fdtget", "-t", fmt, file, node, prop], text=True).strip()


def check_dt(file, linux=False):
    require(fdt(file, "/", "model") == "Radxa Cubie A7Z", f"wrong board in {file}")
    require(fdt(file, "/psci", "method") == "smc", "PSCI must use SMC")
    for i in range(8):
        cpu = f"/cpus/cpu@{i * 256:x}"
        require(fdt(file, cpu, "enable-method") == "psci" and
                fdt(file, cpu, "compatible") == ("arm,cortex-a55" if i < 6 else "arm,cortex-a76"),
                f"wrong CPU topology in {file}")
    require(fdt(file, "/reserved-memory/tf-a@48000000", "reg", "x") ==
            "0 48000000 0 200000", "missing 2 MiB BL31 window")
    fdt(file, "/reserved-memory/tf-a@48000000", "no-map")
    mmc = fdt(file, "/aliases", "mmc0")
    serial = fdt(file, "/aliases", "serial0")
    require(mmc.endswith("/mmc@4020000") and serial.endswith("/serial@2500000"), "wrong aliases")
    require(fdt(file, "/chosen", "stdout-path") == "serial0:115200n8", "wrong console")
    for node in (mmc, serial):
        require(fdt(file, node, "status") == "okay", f"{node} disabled")
    require(fdt(file, mmc, "max-frequency", "u") == "200000000" and
            fdt(file, mmc, "bus-width", "u") == "4", "wrong MMC0 clock or bus width")
    gic = mmc.rsplit("/", 1)[0] + "/interrupt-controller@3400000"
    require(fdt(file, gic, "compatible") == "arm,gic-v3" and
            fdt(file, gic, "reg", "x") == "3400000 10000 3460000 100000", "wrong GICv3")
    if linux:
        fdt(file, mmc, "sd-uhs-sdr104")
        fdt(file, mmc, "vqmmc-supply", "x")
        phy = "/soc@0/phy@4100400"
        require(fdt(file, phy, "status") == "okay", "USB PHY disabled")
        usb1 = fdt(file, phy, "phandle", "u") + " 1"
        for name in ("usb@4200000", "usb@4200400"):
            host = "/soc@0/" + name
            require(fdt(file, host, "status") == "okay", name + " disabled")
            require(fdt(file, host, "phys", "u") == usb1, name + " requires USB PHY 1")
        r_pio = fdt(file, "/soc@0/pinctrl@7025000", "phandle", "u")
        rails = ("/regulator-wifi-3v3", "/regulator-wifi-enable")
        for pin, node in enumerate(rails):
            require(fdt(file, node, "gpio", "u") == f"{r_pio} 1 {pin} 0", "wrong Wi-Fi GPIO")
            fdt(file, node, "enable-active-high")
            fdt(file, node, "regulator-always-on")
        require(fdt(file, rails[1], "vin-supply", "u") == fdt(file, rails[0], "phandle", "u"),
                "missing Wi-Fi power dependency")
        check_accelerators(file)


def check_accelerators(file):
    ccu = fdt(file, "/soc@0/clock-controller@2002000", "phandle", "u")
    pd = fdt(file, "/soc@0/power-controller@7060000", "phandle", "u")
    # IDs from the A733 CCU, reset and PCK-600 bindings.
    engines = (
        ("gpu@1800000", "img,img-rogue", [132, 77, 133], [31], [5, 6], None),
        ("npu@3600000", "vivante,gc", [78, 130, 131], [27, 28, 29, 30], [4], 39),
        ("video-codec@1c0e000", "allwinner,sun60i-a733-video-engine",
         [126, 124, 93, 59, 76], [24], [2], 33),
        ("video-codec@1c10000", "allwinner,sun60i-a733-video-engine-enc",
         [125, 123, 85, 60, 75], [23], [3], 34),
    )
    for name, compatible, clocks, resets, domains, pll in engines:
        node = "/soc@0/" + name
        require(fdt(file, node, "status") == "okay", name + " disabled")
        require(compatible in fdt(file, node, "compatible").split(), "wrong driver for " + name)
        for prop, provider, ids in (("clocks", ccu, clocks), ("resets", ccu, resets),
                                    ("power-domains", pd, domains)):
            expected = " ".join(f"{provider} {idx}" for idx in ids)
            require(fdt(file, node, prop, "u") == expected, f"wrong {prop} for {name}")
        if pll is not None:
            require(fdt(file, node, "assigned-clock-parents", "u") == f"{ccu} {pll}",
                    "wrong PLL for " + name)
    require(fdt(file, "/soc@0/npu@3600000", "assigned-clock-rates", "u") == "492000000",
            "wrong NPU rate for the shared rail")


def pack(work, vendor):
    sys.path.insert(0, str(vendor / "scripts"))
    from sunxi_boot0 import boot0_image
    from sunxi_image import boot_package, STAMP_VALUE, update_checksum, ITEM, HEADER as TOC
    cubie = vendor / "board/sunxi/cubie"
    fw = cubie / "firmware"
    out = work / "out"
    ub = work / "u-boot"
    tf = out / "tfa-boot0/sun60i_a733/release"
    check_elf(tf / "bl31/bl31.elf", BL31 + 4096)
    check_elf(ub / "u-boot", BL33)
    check_dt(ub / "u-boot.dtb")
    check_dt(out / DTB, linux=True)
    uboot = bytearray((ub / "u-boot.bin").read_bytes())
    dt = (ub / "u-boot.dtb").read_bytes()
    offset = (ub / "u-boot-nodtb.bin").stat().st_size
    require(uboot[offset:] == dt and not offset % 8, "wrong embedded U-Boot DTB")
    require(struct.unpack_from("<QQ", uboot, 2048) == (BL33, offset), "wrong BL33 link layout")
    jump, = struct.unpack_from("<I", uboot)
    require(jump >> 26 == 5 and 2048 <= (jump & 0x3ffffff) * 4 < offset and
            not any(uboot[4:2048]), "missing boot0 header space or invalid AArch64 branch")
    HEADER.pack_into(uboot, 0, jump, b"uboot", STAMP_VALUE, 16384, 0, 0,
                     b"4.0.0", b"2.0.0", BL33)
    struct.pack_into("<I", uboot, 0x4f0, offset)
    monitor = bytearray(4096)
    HEADER.pack_into(monitor, 0, 0x14000400, b"monitor", 0, 0, 0, 0,
                     b"CHKv1.0", b"monitor", BL31)
    monitor.extend((tf / "bl31.bin").read_bytes())
    require(4096 < len(monitor) <= 0x200000, "BL31 exceeds its reservation")
    scp = (fw / "scp.bin").read_bytes()
    toc = boot_package(uboot, monitor, scp)
    check = bytearray(toc)
    update_checksum(check, 20)
    require(check == toc and len(toc) % 16384 == 0 and
            TOC.unpack_from(toc)[5:7] == (3, len(toc)), "invalid TOC1")
    for n, (name, payload) in enumerate(((b"u-boot", uboot), (b"monitor", monitor), (b"scp", scp))):
        item, start, length, *_ = ITEM.unpack_from(toc, TOC.size + n * ITEM.size)
        require(item.rstrip(b"\0") == name and start % 1024 == 0 and
                toc[start:start + length] == payload, f"bad TOC1 item {n}")

    kernel = (out / "Image").read_bytes()
    require(kernel[56:60] == b"ARM\x64", "invalid arm64 Image")
    text, size = struct.unpack_from("<QQ", kernel, 8)
    require(0 < size and 0x40200000 + text + size <= BL31 and
            0x40080000 + len(kernel) <= BL31, "kernel overlaps BL31")
    for entry in (b"kernel_addr_r=0x40080000", b"fdt_addr_r=0x4fa00000", b"ramdisk_addr_r=0x4ff00000",
                  b"bootcmd=run distro_bootcmd", b"boot_targets=fel mmc0"):
        require(entry in uboot.lower(), f"wrong environment for {entry!r}")
    require((out / DTB).stat().st_size < 0x200000, "DTB overlaps script area")

    images = {}
    for media in ("sdcard", "ufs"):
        boot = boot0_image((fw / f"boot0_{media}_sun60iw2p1.bin").read_bytes(),
                           (cubie / "a7z.fex").read_text(), media)
        require(struct.unpack_from("<II", boot, 0x38) == (1800, 8), "expected LPDDR4")
        images[f"boot0_{media}.bin"] = boot
    images["boot_package.fex"] = toc
    sectors = (256, 2064, 24576, 32768)
    area = bytearray(sectors[-1] * 512)
    for i, (name, data) in enumerate(images.items()):
        pos = sectors[i] * 512
        require(pos + len(data) <= sectors[i+1] * 512, name + " too large")
        area[pos:pos + len(data)] = data
        (out / name).write_bytes(data)
    (out / "boot-area.bin").write_bytes(area)
    print(f"A7Z LPDDR4 | BL31 {BL31 + 4096:#x} | BL33 {BL33:#x} | FDT +{offset:#x}")
    print("Checked AArch64, 8 CPUs, GICv3, PSCI, UART0, MMC0, SDR104, Image and TOC1.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("work", type=Path)
    parser.add_argument("vendor", type=Path)
    args = parser.parse_args()
    pack(args.work.resolve(), args.vendor.resolve())
