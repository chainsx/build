# Allwinner A733 octa-core SoC, USB3, WiFi6/BT, NPU, GPU
BOARD_NAME="Radxa Cubie A7A"
BOARD_VENDOR="radxa"
BOARDFAMILY="sun60iw2"
BOARD_MAINTAINER=""
INTRODUCED="2026"
KERNEL_TARGET="vendor,edge"
KERNEL_TEST_TARGET="vendor,edge"
BOOTCONFIG="radxa-cubie-a7a_defconfig"
BOOT_FDT_FILE="allwinner/sun60i-a733-cubie-a7a.dtb"
IMAGE_PARTITION_TABLE="msdos"

BOOTCONFIG_EDGE="radxa_cubie_a7a_defconfig"
enable_extension "npu-teflon"
