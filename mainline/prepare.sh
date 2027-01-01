#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
work=$(realpath -m "${1:-$PWD/mainline}")
mkdir -p "$work"
while read -r project url base tree; do
    src=$work/$project
    if [[ ! -e $src ]]; then
        git init -q "$src"
        git -C "$src" remote add origin "$url"
        git -C "$src" fetch --depth=1 origin "$base"
        git -C "$src" checkout --detach "$base"
    fi
    if [[ $(git -C "$src" write-tree) == "$tree" ]]; then
        git -C "$src" diff --quiet --ignore-submodules
    else
        test "$(git -C "$src" rev-parse HEAD)" = "$base"
        git -C "$src" diff --quiet HEAD --ignore-submodules
        git -C "$src" apply --index --whitespace=error "$here/patches/$project.patch"
        test "$(git -C "$src" write-tree)" = "$tree"
    fi
    if [[ $project == arm-trusted-firmware ]]; then
        git -C "$src" submodule update --init --depth=1 contrib/dtc
    fi
    echo "$project verified $tree"
done < "$here/revisions"
