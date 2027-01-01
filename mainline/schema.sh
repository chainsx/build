#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
set -euo pipefail
cd "${1:-$PWD/mainline}/linux"
tmp=$(mktemp -d)
trap 'unlink "$tmp/schema.json" 2>/dev/null || true; unlink "$tmp/report" 2>/dev/null || true; rmdir "$tmp"' EXIT
(
    cd Documentation/devicetree/bindings
    dt-doc-validate arm/sunxi.yaml clock/allwinner,sun60i-a733-serdes-ccu.yaml \
        gpu/vivante,gc.yaml media/allwinner,sun60i-a733-video-engine.yaml \
        pinctrl/allwinner,sun55i-a523-pinctrl.yaml pci/snps,dw-pcie-common.yaml \
        phy/allwinner,sun50i-a64-usb-phy.yaml
)
dt-mk-schema -j Documentation/devicetree/bindings > "$tmp/schema.json"
dt-validate -s "$tmp/schema.json" arch/arm64/boot/dts/allwinner/sun60i-a733-cubie-a7z.dtb 2>&1 | tee "$tmp/report"
test ! -s "$tmp/report"
