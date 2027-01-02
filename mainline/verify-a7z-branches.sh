#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Exercise the A7Z branch selection and Git caches without a network or board.
set -euo pipefail
root=$(dirname "$(dirname "$(realpath "$0")")")
SRC=$(mktemp -d)
trap 'rm -r -- "$SRC" </dev/null' EXIT
BOARD=radxa-cubie-a7z
function enable_extension() { extensions+=("$1"); }
function display_alert() { :; }
function exit_with_error() { echo "$*" >&2; exit 1; }
function run_host_command_logged() { "$@"; }
function wait_for_disk_sync() { :; }

function check_branch() (
	BRANCH=$1
	extensions=()
	unset UBOOT_HASH_EXTRA ATFSOURCE SRC_EXTLINUX
	source "$root/config/boards/radxa-cubie-a7z.csc"
	[[ $BOARDFAMILY == sun60iw2 ]]
	source "$root/config/sources/families/sun60iw2.conf"
	[[ $IMAGE_PARTITION_TABLE == msdos ]]
	[[ $BOOT_FDT_FILE == allwinner/sun60i-a733-cubie-a7z.dtb ]]
	if [[ $BRANCH == vendor ]]; then
		[[ $BOOTSOURCE == https://github.com/chainsx/u-boot-sun60i.git ]]
		[[ $BOOTBRANCH == branch:main ]]
		[[ $BOOTCONFIG == radxa-cubie-a7z_defconfig && $UBOOT_COMPILER == arm-linux-gnueabi- ]]
		[[ $UBOOT_TARGET_MAP == ';;boot0_sdcard.bin boot0_ufs.bin boot0_spinor.bin boot_package.fex' ]]
		[[ -z ${UBOOT_HASH_EXTRA:-} && -z ${ATFSOURCE:-} && $ATF_COMPILE == no ]]
		[[ $KERNELSOURCE == https://github.com/chainsx/linux-sun55iw3-vendor.git ]]
		[[ $BOOTDIR == u-boot-sun60i && $BOOTPATCHDIR == u-boot-sun60i ]]
		[[ $KERNELBRANCH == branch:linux-6.6 && $KERNEL_MAJOR_MINOR == 6.6 ]]
		[[ $LINUXCONFIG == linux-sun60iw2-vendor && $KERNELPATCHDIR == sun60iw2-vendor ]]
		[[ $OFFSET == 16 && $SERIALCON == ttyAS0 && $SRC_EXTLINUX == yes ]]
		[[ $NAME_INITRD == initrd.img && $MODULES == galcore && ${extensions[0]} == radxa-cubie-drivers ]]
		for hook in uboot_custom_postprocess atf_make_config__a7z_dtc post_config_uboot_target__a7z_version \
			custom_kernel_make_params__a7z_version post_family_tweaks_bsp__a7z_wifi; do
			if declare -F "$hook" >/dev/null; then exit 1; fi
		done
	else
		[[ $BOOTSOURCE == https://github.com/chainsx/u-boot-sunxi.git ]]
		[[ $KERNELSOURCE == https://github.com/chainsx/linux-sunxi-mainline.git ]]
		[[ $BOOTCONFIG == radxa_cubie_a7z_defconfig && $UBOOT_COMPILER == aarch64-linux-gnu- ]]
		[[ $BOOTBRANCH == commit:279d6371e329340f769db471de33aa0a2eac6854 ]]
		[[ $KERNELBRANCH == commit:c6ba961915e846b339d85137a207d6d54ea6b31c ]]
		[[ $UBOOT_HASH_EXTRA =~ ^[0-9a-f]{64}$ ]]
		echo "$UBOOT_HASH_EXTRA" > "$SRC/boot-hash"
		[[ $ATFSOURCE == https://github.com/chainsx/arm-trusted-firmware-sunxi.git ]]
		[[ $ATF_COMPILE == yes && $ATF_TARGET_MAP == *SUNXI_BOOT0_HEADER=1* ]]
		[[ $ATFBRANCH =~ ^commit:[0-9a-f]{40}$ ]]
		[[ $ATF_TARGET_MAP == *"BUILD_STRING=g${ATFBRANCH:7:12};"* ]]
		declare -F atf_make_config__a7z_dtc >/dev/null
		declare -F post_config_uboot_target__a7z_version >/dev/null
		local -a common_make_params_quoted=()
		custom_kernel_make_params__a7z_version
		[[ ${common_make_params_quoted[0]} == KBUILD_BUILD_HOST=sun60i ]]
		local destination=$SRC/edge
		post_family_tweaks_bsp__a7z_wifi
		grep -Fxq 'options aic8800_fdrv_usb align_param=64' "$destination/usr/lib/modprobe.d/a7z-aic8800.conf"
		[[ $KERNEL_MAJOR_MINOR == 7.3 && $LINUXCONFIG == linux-sun60iw2-edge ]]
		[[ $OFFSET == 32 && $SERIALCON == ttyS0 && -z ${SRC_EXTLINUX:-} ]]
		[[ ${#extensions[@]} == 0 ]]
	fi
)

# Vendor must also work without the edge packer.
check_branch vendor
blobs=packages/blobs/sunxi/sun60iw2
mkdir -p "$SRC/$blobs"
cp "$root/$blobs"/{pack-a7z-uboot.py,boot0_cubie-a7z.fex,scp_cubie-a7z.bin} "$SRC/$blobs/"
check_branch edge
for input in pack-a7z-uboot.py boot0_cubie-a7z.fex scp_cubie-a7z.bin; do
	previous=$(<"$SRC/boot-hash")
	echo changed >> "$SRC/$blobs/$input"
	check_branch edge
	[[ $(<"$SRC/boot-hash") != "$previous" ]]
done
check_branch vendor

source "$root/lib/functions/general/git.sh"
source "$root/lib/functions/general/git-oras-tree.sh"
source "$root/lib/functions/compilation/kernel-git-oras.sh"
function git_ensure_safe_directory() { :; }
repo=$SRC/cache/git-bare/u-boot
git init -q -b master "$repo"
function commit_revision() {
	echo "$1" > "$repo/branch"
	git -C "$repo" add branch
	git -C "$repo" -c user.name=Test -c user.email=test@example.org commit -qm "$1" --no-gpg-sign
	git -C "$repo" rev-parse HEAD
}
vendor=$(commit_revision vendor)
edge=$(commit_revision edge)
tar -C "$repo" -cf "$SRC/seed.tar" .git

# Both U-Boot repositories use main. Git assigns each checkout a distinct ID.
bsp=$SRC/cache/sources/u-boot-worktree/u-boot-sun60i/main
ml=$SRC/cache/sources/u-boot-worktree/u-boot-sun60iw2-mainline/main
function checkout_revision() {
	git_prepare_cached_worktree "$1" "$2" master
	git -C "$1" checkout -fq --detach "$3"
}
function check_revision() {
	[[ $(git -C "$1" rev-parse HEAD) == "$2" ]]
	git -C "$1" diff-index --quiet HEAD --
	[[ $(<"$1/branch") == "$3" ]]
}
checkout_revision "$bsp" "$repo" "$vendor"
checkout_revision "$ml" "$repo" "$edge"
checkout_revision "$bsp" "$repo" "$vendor"
check_revision "$ml" "$edge" edge
# Reproduce a cache where both checkouts point to the same index.
original=$(<"$ml/.git")
cp "$bsp/.git" "$ml/.git"
checkout_revision "$ml" "$repo" "$edge"
[[ $(<"$ml/.git") == "$original" ]]
check_revision "$bsp" "$vendor" vendor
# Simulate a host build after a Docker build.
backlink="$ml/${original#gitdir: }/gitdir"
echo "/armbian/${ml#"$SRC"/}/.git" > "$backlink"
checkout_revision "$ml" "$repo" "$edge"
[[ $(<"$ml/.git") == "$original" && $(<"$backlink") == "$ml/.git" ]]
check_revision "$ml" "$edge" edge

# Preparing another kernel version must leave the first checkout intact.
function prepare_kernel() {
	local kernel_git_bare_tree=$SRC/cache/git-bare/shallow-kernel-$1
	local bare_tree_done_marker_file=.git/ready git_kernel_oras_ref=unused git_bundles_dir=$SRC git_kernel_ball_fn=seed.tar
	kernel_prepare_bare_repo_from_oras_gitball
	checkout_revision "$SRC/cache/sources/linux-kernel-worktree/${1}__sun60iw2__arm64" "$kernel_git_bare_tree" "$2"
}
prepare_kernel 6.6 "$vendor"
kernel=$SRC/cache/sources/linux-kernel-worktree
touch "$kernel/6.6__sun60iw2__arm64/.config"
prepare_kernel 7.3 "$edge"
check_revision "$kernel/6.6__sun60iw2__arm64" "$vendor" vendor
[[ -f "$kernel/6.6__sun60iw2__arm64/.config" ]]
rm "$SRC/cache/git-bare/shallow-kernel-6.6/.git/ready"
prepare_kernel 6.6 "$vendor"
check_revision "$kernel/6.6__sun60iw2__arm64" "$vendor" vendor
check_revision "$kernel/7.3__sun60iw2__arm64" "$edge" edge
echo 'A7Z vendor and edge isolation checks passed'
