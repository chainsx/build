# SPDX-License-Identifier: GPL-2.0
# @description Install the Radxa USB Wi-Fi, Bluetooth and IMG BXM GPU drivers for Cubie A7 boards.

function post_install_kernel_debs__radxa_cubie_drivers() {
	# These packages contain vendor pvrsrvkm and AIC8800 modules built only for
	# the BSP kernel. Mainline uses the in-tree DRM stack and must not install
	# modules with a mismatched vermagic.
	[[ "${BRANCH:-vendor}" == "vendor" ]] || return 0

	local wifi_version="5.0+git20260123.5f7be68d-12" gpu_version="1.4.9-1"
	local img_commit="43fe44a304e8c06c6275769c4731ff82265325a7"
	local cache="${SRC}/cache/radxa-cubie" package version repo deb url tmp
	local -a debs=()
	local -A checksums=(
		[aic8800-firmware]="6a7174f2e15409145ba228372a4b1a7c1e73e737e576995ca59ba1156fe82b77"
		[aic8800-usb-dkms]="7c5aba2de97922719076e11e1ab63cb0125c2aa8c7e3297881237190830083a3"
		[img-bxm-dkms]="e10c2f56cae57c01b9637b0cb06b115b63126824161e7e23904e91a08bc5d246"
		[xserver-xorg-img-bxm]="c8e606db1abdea40a5b97f7905ea86901b50c5fe1b76a55356ab70dde3304c3a"
	)

	mkdir -p "${cache}"
	for package in aic8800-firmware aic8800-usb-dkms img-bxm-dkms xserver-xorg-img-bxm; do
		case "${package}" in
			aic8800-*) repo="aic8800"; version="${wifi_version}" ;;
			img-bxm-dkms) repo="aw-drivers-dkms"; version="${gpu_version}" ;;
			xserver-xorg-img-bxm) version="1.21.1-2" ;;
		esac
		if [[ ${package} == xserver-xorg-img-bxm ]]; then
			deb="${package}_${version}_arm64.deb"
			url="https://raw.githubusercontent.com/radxa/allwinner-debian/${img_commit}/packages/arm64/xserver/${deb}"
		else
			deb="${package}_${version}_all.deb"
			url="https://github.com/radxa-pkg/${repo}/releases/download/${version}/${deb}"
		fi
		if [[ ! -f "${cache}/${deb}" ]] || ! printf '%s  %s\n' "${checksums[$package]}" "${cache}/${deb}" | sha256sum --check --status; then
			tmp=$(mktemp "${WORKDIR}/${deb}.XXXXXX")
			run_host_command_logged curl -fsSL --retry 3 -o "${tmp}" "${url}"
			printf '%s  %s\n' "${checksums[$package]}" "${tmp}" | sha256sum --check --quiet ||
				exit_with_error "Invalid checksum for ${deb}"
			mv -f "${tmp}" "${cache}/${deb}"
		fi
		if [[ ${package} == xserver-xorg-img-bxm ]]; then
			# Extract only the firmware for BVNC 36.56.104.183. Keep the distribution display stack.
			mkdir -p "${SDCARD}/usr/lib/firmware"
			dpkg-deb --fsys-tarfile "${cache}/${deb}" |
				tar --no-same-owner --strip-components=3 -x -C "${SDCARD}/usr/lib/firmware" \
					./lib/firmware/rgx.{fw,sh}.36.56.104.183 ||
				exit_with_error "Cannot extract Cubie A7 RGX firmware"
			continue
		fi
		cp "${cache}/${deb}" "${SDCARD}/tmp/"
		debs+=("/tmp/${deb}")
	done

	declare -ag if_error_find_files_sdcard=("/var/lib/dkms/*/*/build/make.log")
	chroot_sdcard_apt_get_install "${debs[@]}"
	chroot_sdcard rm -f "${debs[@]}"
	chroot_sdcard '
		test -s /usr/lib/firmware/rgx.fw.36.56.104.183
		test -s /usr/lib/firmware/rgx.sh.36.56.104.183
		test -s /lib/firmware/aic8800_fw/USB/aic8800D80/fmacfw_8800d80_u02.bin
		for dir in /lib/modules/*-vendor-sun60iw2; do
			test -d "$dir"
			for module in aic_load_fw_usb aic8800_fdrv_usb aic_btusb_usb pvrsrvkm; do
				magic=$(modinfo -k "${dir##*/}" -F vermagic "$module")
				[[ ${magic%% *} == "${dir##*/}" ]] || {
					echo "Wrong vermagic for $module in $dir ($magic)" >&2
					exit 1
				}
			done
		done
	'
}
