#!/usr/bin/env bash
# Build wrapper: scripts/build.sh [make-target...]
# No args: configure with mtcu_bbb_defconfig if needed, then build all.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

br_make() {
    make -C "$ROOT/buildroot" \
        O="$ROOT/output" \
        BR2_EXTERNAL="$ROOT/br2-external" \
        BR2_DL_DIR="$ROOT/dl" \
        "$@"
}

if [ "$#" -eq 0 ]; then
    if [ ! -f "$ROOT/output/.config" ]; then
        br_make mtcu_bbb_defconfig
    fi
    br_make all
else
    br_make "$@"
fi
