# Allwinner A733 octa-core SoC, USB3, WiFi6/BT, NPU, GPU, UFS
BOARD_NAME="Radxa Cubie A7Z"
BOARD_VENDOR="radxa"
BOARDFAMILY="sun60iw2"
BOARD_MAINTAINER=""
KERNEL_TARGET="vendor"
KERNEL_TEST_TARGET="vendor"
BOOTCONFIG="radxa-cubie-a7z_defconfig"
BOOT_FDT_FILE="allwinner/sun60i-a733-cubie-a7z.dtb"
IMAGE_PARTITION_TABLE="gpt"

enable_extension "ufs"
