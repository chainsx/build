#!/usr/bin/env bash
#
# SPDX-License-Identifier: GPL-2.0
#
# Copyright (c) 2013-2026 Igor Pecovnik, igor@armbian.com
#
# This file is a part of the Armbian Build Framework
# https://github.com/armbian/build/

# This whole thing is a big "I refuse to use venv in a simple bash script" delusion.
# If you know to tame it, teach me. I'd rather not know about PYTHONUSERBASE and such.
# --rpardini

# Check build imports without packages from the host or the current directory.
function check_python_tool_imports() {
	env -i "PATH=${PATH}" "PYTHONPATH=${1}" "${PYTHON3_INFO[BIN]}" -BPS - <<- 'PYTHON'
		from git import Actor
		import coloredlogs, elftools, jinja2, libfdt, markdown_it, pygments, rich, unidecode, unidiff, yaml
	PYTHON
}

# call: prepare_python_and_pip # this defines global PYTHON3_INFO dict and PYTHON3_VARS array
function prepare_python_and_pip() {
	assert_prepared_host # this needs a prepared host to work; avoid fake errors about "python3-pip" not being installed
	# First determine with python3 to use; requires knowing the HOSTRELEASE.
	[[ -z "${HOSTRELEASE}" ]] && exit_with_error "HOSTRELEASE is not set"

	# fake-memoize this, it's expensive and does not need to be done twice
	declare -g _already_prepared_python_and_pip="${_already_prepared_python_and_pip:-no}"
	if [[ "${_already_prepared_python_and_pip}" == "yes" ]]; then
		display_alert "All Python preparation done before" "skipping python prep" "debug"
		return 0
	fi

	declare python3_binary_path="/usr/bin/python3"

	# Check that the actual python3 --version is 3.12 at least
	declare python3_version python3_version_full
	python3_version_full="$("${python3_binary_path}" --version)" # "cut" below masks errors, do it twice.
	python3_version="$("${python3_binary_path}" --version | cut -d' ' -f2)"
	display_alert "Python3 version" "${python3_version} - '${python3_version_full}'" "info"
	if ! linux-version compare "${python3_version}" ge "3.12"; then
		exit_with_error "Python3 version is too old (${python3_version}), need at least 3.12"
	fi

	declare python3_version_majorminor python3_version_string
	# Extract the major and minor version numbers (e.g., "3.12" instead of "3.12.2")
	declare _py_ver_triplet="${python3_version_full#* }" # strip "Python " prefix → "3.12.2"
	python3_version_majorminor="${_py_ver_triplet%.*}"   # strip ".PATCH" suffix → "3.12"
	# Construct the version string (e.g., "python3.12")
	python3_version_string="python$python3_version_majorminor"

	# Hash the contents of the dependencies array + the Python version + the release
	declare python3_pip_dependencies_path
	declare python3_pip_dependencies_hash

	python3_pip_dependencies_path="${SRC}/requirements.txt"
	# Check for the existence of requirements.txt, fail if not found
	[[ ! -f "${python3_pip_dependencies_path}" ]] && exit_with_error "Python Pip requirements.txt file not found at path: ${python3_pip_dependencies_path}"

	# We will install our own pip; we don't want to rely on the host's pip version, as that implies old setuptools etc.
	# Parse the pip version from the requirements.txt file; use grep to find the line starting with "pip == "
	# Example line: "pip == 25.0.1          # pip is the package installer for Python" so get rid of comments
	declare pip3_version_number="undetermined"
	pip3_version_number=$(grep -E "^pip[[:space:]]*==" "${python3_pip_dependencies_path}" | cut -d'=' -f3 | cut -d'#' -f 1 | tr -d '[:space:]')
	display_alert "pip3 version" "${pip3_version_number}" "info"

	# Calculate the hash for the Pip requirements
	python3_pip_dependencies_hash="$(echo "${HOSTRELEASE}" "${python3_version}" "${pip3_version_number}" "$(< "${python3_pip_dependencies_path}")" | sha256sum | cut -d' ' -f1)"

	declare non_cache_dir="/armbian-pip"
	declare python_pip_cache="${SRC}/cache/pip"

	if [[ "${deploy_to_non_cache_dir:-"no"}" == "yes" ]]; then
		display_alert "Using non-cache dir" "PIP: ${non_cache_dir}" "warn"
		python_pip_cache="${non_cache_dir}"
	fi

	declare python_hash_base="${python_pip_cache}/pip_pkg_hash"
	declare python_hash_file="${python_hash_base}_${python3_pip_dependencies_hash}"
	declare python3_user_base="${python_pip_cache}/base"
	declare python3_modules_path="${python3_user_base}/lib/${python3_version_string}/site-packages"
	declare python3_pycache="${python_pip_cache}/pycache"

	# declare a readonly global dict with all needed info for executing stuff using this setup
	declare -r -g -A PYTHON3_INFO=(
		[BIN]="${python3_binary_path}"
		[USERBASE]="${python3_user_base}"
		[MODULES_PATH]="${python3_modules_path}"
		[PYCACHEPREFIX]="${python3_pycache}"
		[REQUIREMENTS_HASH]="${python3_pip_dependencies_hash}"
		[REQUIREMENTS_PATH]="${python3_pip_dependencies_path}"
		[VERSION]="${python3_version}"
		[VERSION_STRING]="${python3_version_string}"
		[PIP_VERSION]="${pip3_version_number}"
		[GET_PIP_BIN]="${python_pip_cache}/get-pip-${pip3_version_number}.py"
	)

	# declare a readonly global array for ENV vars to invoke python3 with
	declare -r -g -a PYTHON3_VARS=(
		"PYTHONPATH=/does/not/exist/armbian/uses/user/packages/only"
		"PYTHONUSERBASE=${PYTHON3_INFO[USERBASE]}"
		"PYTHONUNBUFFERED=yes"
		"PYTHONPYCACHEPREFIX=${PYTHON3_INFO[PYCACHEPREFIX]}"
		"PATH=${PYTHON3_INFO[USERBASE]}/bin:${PATH}"
	)

	# Concurrent builds share the same package directory.
	declare python_lock_fd
	mkdir -p "${python_pip_cache}"
	exec {python_lock_fd}< "${python_pip_cache}" || exit_with_error "Cannot open pip cache"
	wait_for_flock "${python_lock_fd}" "Python package cache"

	if [[ -f "${python_hash_file}" ]] && check_python_tool_imports "${python3_modules_path}" 2>/dev/null; then
		display_alert "Using cached pip packages for Python tools" "${python3_pip_dependencies_hash}" "info"
	else
		if [[ -f "${python_hash_file}" ]]; then
			display_alert "Repairing incomplete Python package cache" "${python_pip_cache}" "warn"
		fi
		run_host_command_logged rm -fv "${python_hash_base}_*"
		run_host_command_logged rm -rf "${python3_user_base}"

		if [[ "${python_pip_cache}" != "${non_cache_dir}" && -f "${non_cache_dir}/${python_hash_file##*/}" ]] &&
			check_python_tool_imports "${non_cache_dir}/base/lib/${python3_version_string}/site-packages" 2>/dev/null; then
			display_alert "Deploying pip cache from Docker image" "${non_cache_dir} -> ${python_pip_cache}" "info"
			run_host_command_logged cp -pr "${non_cache_dir}/base" "${python3_user_base}"
		else
			display_alert "Installing pip packages for Python tools" "${python3_pip_dependencies_hash:0:10}" "info"
			install_python_tool_packages
		fi

		check_python_tool_imports "${python3_modules_path}" || exit_with_error "Python tool imports failed" "${python3_modules_path}"
		run_host_command_logged touch "${python_hash_file}"
	fi
	exec {python_lock_fd}<&-

	_already_prepared_python_and_pip="yes"
	return 0
}

function install_python_tool_packages() {
	# Keep the cache portable even when the host provides a matching package.
	declare -a pip3_extra_args=("--no-warn-script-location" "--user" "--root-user-action=ignore" "--break-system-packages" "--ignore-installed")

	# If get-pip.py is not present, download it, using curl.
	if [[ ! -f "${PYTHON3_INFO[GET_PIP_BIN]}" ]]; then
		display_alert "Downloading get-pip.py" "from https://bootstrap.pypa.io/get-pip.py" "info"
		run_host_command_logged curl -fsSL --remove-on-error -o "${PYTHON3_INFO[GET_PIP_BIN]}" "https://bootstrap.pypa.io/get-pip.py"
	fi

	# Install pip, using get-pip.py; that bootstraps pip using an embedded, temporary, pip contained in get-pip.py
	display_alert "Installing pip using get-pip.py" "${PYTHON3_INFO[PIP_VERSION]}" "info"
	declare -a python_proxy_env=(
		"http_proxy=${http_proxy:-${HTTP_PROXY:-}}"
		"https_proxy=${https_proxy:-${HTTPS_PROXY:-}}"
		"HTTP_PROXY=${HTTP_PROXY:-${http_proxy:-}}"
		"HTTPS_PROXY=${HTTPS_PROXY:-${https_proxy:-}}"
		"ftp_proxy=${ftp_proxy:-${FTP_PROXY:-}}"
		"FTP_PROXY=${FTP_PROXY:-${ftp_proxy:-}}"
		"no_proxy=${no_proxy:-${NO_PROXY:-}}"
		"NO_PROXY=${NO_PROXY:-${no_proxy:-}}"
		"APT_PROXY_ADDR=${APT_PROXY_ADDR:-}"
	)
	run_host_command_logged env -i "${python_proxy_env[@]@Q}" "${PYTHON3_VARS[@]@Q}" "${PYTHON3_INFO[BIN]}" "${PYTHON3_INFO[GET_PIP_BIN]}" "${pip3_extra_args[@]}" "pip==${PYTHON3_INFO[PIP_VERSION]}"

	# Install the dependencies
	display_alert "Installing Python dependencies" "from ${PYTHON3_INFO[REQUIREMENTS_PATH]}" "info"
	run_host_command_logged env -i "${python_proxy_env[@]@Q}" "${PYTHON3_VARS[@]@Q}" "${PYTHON3_INFO[BIN]}" -m pip install "${pip3_extra_args[@]}" -r "${PYTHON3_INFO[REQUIREMENTS_PATH]}"
}
