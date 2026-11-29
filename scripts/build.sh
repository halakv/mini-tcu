#!/usr/bin/env bash
# Build wrapper: scripts/build.sh [--docker] [make-target...]
# No targets: configure with mtcu_bbb_defconfig if needed, then build all.
# --docker (first arg): run the build inside the pinned docker/Dockerfile image.
# MTCU_OUTPUT (default: output) selects the Buildroot output dir under the repo.
# An output dir is tied to one environment (host or docker); see .build-env.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/output-dir.sh
. "$ROOT/scripts/lib/output-dir.sh"

# A fresh clone has an empty buildroot/ submodule; fetch it on the host side.
if [ "${MTCU_IN_DOCKER:-}" != 1 ] && [ ! -f "$ROOT/buildroot/Makefile" ]; then
    echo "buildroot/ submodule missing; running git submodule update --init" >&2
    git -C "$ROOT" submodule update --init buildroot
fi

br_make() {
    make -C "$ROOT/buildroot" \
        O="$OUT" \
        BR2_EXTERNAL="$ROOT/br2-external" \
        BR2_DL_DIR="$ROOT/dl" \
        "$@"
}

run_make() {
    if [ "$#" -eq 0 ]; then
        [ -f "$OUT/.config" ] || br_make mtcu_bbb_defconfig
        br_make all
    else
        br_make "$@"
    fi
}

# Re-entry from the container (the guard already ran on the host side).
if [ "${MTCU_IN_DOCKER:-}" = 1 ]; then
    run_make "$@"
    exit
fi

ENV_NAME=host
if [ "${1:-}" = "--docker" ]; then
    ENV_NAME=docker
    shift
fi

# Environment guard: host tools built in one environment break in the other.
# A pre-existing, non-empty output dir without .build-env predates this guard
# and was built on the host.
if [ -f "$OUT/.build-env" ]; then
    recorded="$(cat "$OUT/.build-env")"
elif [ -d "$OUT" ] && [ -n "$(ls -A "$OUT")" ]; then
    recorded=host
else
    recorded=""
fi
if [ -n "$recorded" ] && [ "$recorded" != "$ENV_NAME" ]; then
    {
        echo "error: $OUT_REL was built in the '$recorded' environment but '$ENV_NAME' was requested."
        echo "Mixing host and docker builds in one output dir breaks the build."
        echo "Use another dir (MTCU_OUTPUT=output-$ENV_NAME) or delete $OUT_REL."
    } >&2
    exit 1
fi
mkdir -p "$OUT"

if [ "$ENV_NAME" = host ]; then
    echo host > "$OUT/.build-env"
    run_make "$@"
    exit
fi

command -v docker >/dev/null || { echo "error: docker not found" >&2; exit 1; }
image="mtcu-build:$(sha256sum "$ROOT/docker/Dockerfile" | cut -c1-12)"
if ! docker image inspect "$image" >/dev/null 2>&1; then
    docker build \
        --build-arg UID="$(id -u)" --build-arg GID="$(id -g)" \
        -t "$image" "$ROOT/docker"
fi
tty_flag=()
[ -t 0 ] && [ -t 1 ] && tty_flag=(-t)
mkdir -p "$ROOT/dl" "$ROOT/.ccache"
echo docker > "$OUT/.build-env"
# The repo is mounted at the same absolute path so BR2_EXTERNAL and .ccache
# paths are identical on host and in the container.
exec docker run --rm "${tty_flag[@]}" -u "$(id -u):$(id -g)" \
    -e HOME=/tmp -e MTCU_IN_DOCKER=1 -e MTCU_OUTPUT="$OUT_REL" \
    -v "$ROOT:$ROOT" -w "$ROOT" \
    "$image" "$ROOT/scripts/build.sh" "$@"
