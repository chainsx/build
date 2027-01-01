# SPDX-License-Identifier: GPL-2.0
# Radxa Cubie A7 vendor images

declare -g ARCH="arm64"
declare -g LINUXFAMILY="sun60iw2"
declare -g KERNELSOURCE="https://github.com/chainsx/linux-sun55iw3-vendor.git"
declare -g KERNELBRANCH="branch:linux-6.6"
declare -g KERNEL_MAJOR_MINOR="6.6"
declare -g LINUXCONFIG="linux-sun60iw2-vendor"
declare -g KERNELPATCHDIR="sun60iw2-vendor"
declare -g KERNEL_BTF="no"
declare -g EXTRAWIFI="no"
declare -g INSTALL_HEADERS="yes"

declare -g ATF_COMPILE="no"
declare -g BOOTSOURCE="https://github.com/chainsx/u-boot-sun60i.git"
declare -g BOOTBRANCH="branch:main"
declare -g BOOTDIR="u-boot-sun60i"
declare -g BOOTPATCHDIR="u-boot-sun60i"
declare -g UBOOT_GIT_SKIP_SUBMODULES="yes"
declare -g UBOOT_COMPILER="arm-linux-gnueabi-"
declare -g UBOOT_TARGET_MAP=";;boot0_sdcard.bin boot0_ufs.bin boot0_spinor.bin boot_package.fex"

declare -g OFFSET=16
declare -g SRC_EXTLINUX="yes"
declare -g SERIALCON="ttyAS0"
declare -g NAME_INITRD="initrd.img"
declare -g SRC_CMDLINE="console=ttyAS0,115200n8 rootwait audit_backlog_limit=1024 clk_ignore_unused mac_addr=\${mac} quiet loglevel=8 earlycon console=tty1 coherent_pool=2M irqchip.gicv3_pseudo_nmi=0 cgroup_enable=cpuset cgroup_memory=1 cgroup_enable=memory swapaccount=1 kasan=off init=/sbin/init"
declare -g MODULES="galcore"
declare -g PACKAGE_LIST_FAMILY="rfkill bluetooth bluez bluez-tools"
enable_extension "radxa-cubie-drivers"

function add_host_dependencies__cubie_uboot() {
	declare -g EXTRA_BUILD_DEPS="${EXTRA_BUILD_DEPS} xxd"
}

function pre_package_kernel_headers__cubie_bsp() {
	mkdir -p "${headers_target_dir}/bsp"
	cp -a "${kernel_work_dir}/bsp/include" "${headers_target_dir}/bsp/"
}

# Extlinux passes a raw initramfs to booti. Keep the stable name valid
# both during image creation and after kernel upgrades.
function post_family_tweaks_bsp__cubie_initrd() {
	local hook="${destination}/etc/initramfs/post-update.d/99-uboot"
	cat > "${hook}" <<- 'EOF'
		#!/bin/sh -e
		ln -sfn "${2##*/}" /boot/initrd.img
	EOF
	chmod 755 "${hook}"
}

# This function is also shipped in the U-Boot package. All three offsets
# are in 512-byte units, including on UFS with 4096-byte logical sectors.
function write_uboot_platform() {
	local dir="$1" device="$2" i size
	local -a images=(boot0_sdcard.bin boot0_ufs.bin boot_package.fex)
	local -a offsets=(256 2064 24576 32768) # Last entry marks the first partition.

	# Validate every file before writing any part of the boot area.
	for i in "${!images[@]}"; do
		size=$(stat -c %s "${dir}/${images[i]}") || return 1
		if (( size == 0 || size > (offsets[i+1] - offsets[i]) * 512 )); then
			echo "Invalid size for ${images[i]}: ${size} bytes" >&2
			return 1
		fi
	done
	for i in "${!images[@]}"; do
		dd conv=notrunc,fsync status=none if="${dir}/${images[i]}" of="${device}" bs=512 seek="${offsets[i]}" || return 1
	done
}
