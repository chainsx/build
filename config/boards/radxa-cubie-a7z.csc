# Allwinner A733 octa-core SoC, USB3, WiFi6/BT, NPU, GPU
BOARD_NAME="Radxa Cubie A7Z"
BOARD_VENDOR="radxa"
BOARDFAMILY="sun60iw2"
BOARD_MAINTAINER=""
KERNEL_TARGET="vendor,edge"
KERNEL_TEST_TARGET="vendor,edge"
BOOTCONFIG="radxa-cubie-a7z_defconfig"
BOOT_FDT_FILE="allwinner/sun60i-a733-cubie-a7z.dtb"
IMAGE_PARTITION_TABLE="msdos"

# The A7Z mainline U-Boot image is wrapped into an Allwinner boot package by
# sun60iw2.conf. Keep the helper in the artifact hash so changes rebuild it.
BOOTCONFIG_EDGE="radxa_cubie_a7z_defconfig"
UBOOT_HASH_EXTRA="$(sha256sum "${SRC}/mainline/pack-a7z-uboot.py" | cut -d' ' -f1)"
