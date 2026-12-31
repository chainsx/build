# SPDX-License-Identifier: GPL-2.0
# @description Install the Radxa USB Wi-Fi, Bluetooth and IMG BXM GPU drivers for Cubie A7 boards.

function post_install_kernel_debs__radxa_cubie_drivers() {
	local wifi_version="5.0+git20260123.5f7be68d-12" gpu_version="1.4.9-1"
	local cache="${SRC}/cache/radxa-cubie" package version repo deb url tmp
	local -a debs=()
	local -A checksums=(
		[aic8800-firmware]="6a7174f2e15409145ba228372a4b1a7c1e73e737e576995ca59ba1156fe82b77"
		[aic8800-usb-dkms]="7c5aba2de97922719076e11e1ab63cb0125c2aa8c7e3297881237190830083a3"
		[img-bxm-dkms]="e10c2f56cae57c01b9637b0cb06b115b63126824161e7e23904e91a08bc5d246"
	)

	mkdir -p "${cache}"
	for package in aic8800-firmware aic8800-usb-dkms img-bxm-dkms; do
		case "${package}" in
			aic8800-*) repo="aic8800"; version="${wifi_version}" ;;
			img-bxm-dkms) repo="aw-drivers-dkms"; version="${gpu_version}" ;;
		esac
		deb="${package}_${version}_all.deb"
		url="https://github.com/radxa-pkg/${repo}/releases/download/${version}/${deb}"
		if [[ ! -f "${cache}/${deb}" ]] || ! printf '%s  %s\n' "${checksums[$package]}" "${cache}/${deb}" | sha256sum --check --status; then
			tmp=$(mktemp "${WORKDIR}/${deb}.XXXXXX")
			run_host_command_logged curl -fsSL --retry 3 -o "${tmp}" "${url}"
			printf '%s  %s\n' "${checksums[$package]}" "${tmp}" | sha256sum --check --quiet ||
				exit_with_error "Invalid checksum for ${deb}"
			mv -f "${tmp}" "${cache}/${deb}"
		fi
		cp "${cache}/${deb}" "${SDCARD}/tmp/"
		debs+=("/tmp/${deb}")
	done

	declare -ag if_error_find_files_sdcard=("/var/lib/dkms/*/*/build/make.log")
	chroot_sdcard_apt_get_install "${debs[@]}"
	chroot_sdcard rm -f "${debs[@]}"
}
