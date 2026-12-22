# Allwinner SoC USB3 USB-C GbE
BOARD_NAME="Embfly STK-T536"
BOARDFAMILY="sun55iw6"
BOARD_MAINTAINER=""
KERNEL_TARGET="vendor"
BOOT_FDT_FILE="allwinner/sun55i-t536-stk-t536.dtb"
SERIALCON="ttyAS0"
SRC_EXTLINUX="yes"
SRC_CMDLINE="earlyprintk=sunxi-uart,0x02600000 clk_ignore_unused initcall_debug=0 console=ttyAS0,115200 loglevel=8 rootwait cgroup_enable=cpuset cgroup_memory=1 cgroup_enable=memory swapaccount=1 kasan=off init=/sbin/init"

function post_family_tweaks__stk_t536_wlan() {
	local firmware="${SDCARD}/lib/firmware"

	# The driver powers the SDIO module before requesting the first scan.
	mkdir -p "${SDCARD}/etc/modules-load.d"
	echo aic8800_fdrv > "${SDCARD}/etc/modules-load.d/stk-t536-wlan.conf"
	if [[ -d "${firmware}/aic8800/SDIO/aic8800D80" && ! -e "${firmware}/aic8800d80" && ! -L "${firmware}/aic8800d80" ]]; then
		ln -s aic8800/SDIO/aic8800D80 "${firmware}/aic8800d80"
	fi
}
