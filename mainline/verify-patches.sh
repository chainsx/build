#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
work=$(realpath "${1:-$PWD/mainline}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
while read -r project url base tree; do
    [[ $project != vendor ]] || continue
    export GIT_INDEX_FILE="$tmp/$project"
    git -C "$work/$project" read-tree "$base"
    git -C "$work/$project" apply --cached --whitespace=error "$here/patches/$project.patch"
    test "$(git -C "$work/$project" write-tree)" = "$tree"
    echo "$project replayed $base -> $tree"
done < "$here/revisions"
