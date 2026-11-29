#!/usr/bin/env bash
# Phase-1 acceptance check for the Mini-TCU BeagleBone Black.
# Usage: scripts/check-phase1.sh [HOST]   (default: root@192.168.7.2)
# Prints one PASS/FAIL line per check; exits 0 only if all pass.

HOST="${1:-root@192.168.7.2}"
KEY="$HOME/.ssh/beaglebone"
FAILS=0

# Run a command on the board. A failed ssh just yields non-zero + empty output.
board() {
    ssh -n -q -i "$KEY" -o ConnectTimeout=5 -o BatchMode=yes -o StrictHostKeyChecking=accept-new "$HOST" "$1" 2>/dev/null
}

pass() { echo "PASS $1"; }
fail() { echo "FAIL $1${2:+ ($2)}"; FAILS=$((FAILS + 1)); }

# check NAME COMMAND PATTERN...  -- pass if command succeeds and output
# matches every extended-regex PATTERN. Empty PATTERN list = exit status only.
check() {
    local name="$1" cmd="$2" out pat rc
    shift 2
    out=$(board "$cmd")
    rc=$?
    if [ "$rc" -eq 255 ]; then
        echo "FAIL $name: ssh failed (if the host key changed after reflashing: ssh-keygen -R 192.168.7.2)"
        FAILS=$((FAILS + 1))
        return
    elif [ "$rc" -ne 0 ]; then
        fail "$name" "command failed"
        return
    fi
    for pat in "$@"; do
        if ! grep -Eq -- "$pat" <<<"$out"; then
            fail "$name" "output lacks /$pat/: ${out%%$'\n'*}"
            return
        fi
    done
    pass "$name"
}

check own-image "grep -q Buildroot /etc/os-release"
check hostname "hostname" '^mtcu$'
check board "tr -d '\\0' </proc/device-tree/model" 'BeagleBone Black'
check can0-up "ip -details link show can0" 'state UP|ERROR-ACTIVE' 'bitrate 500000( |$)'
check can0-driver "readlink /sys/class/net/can0/device/driver" 'c_can_platform$'
check can0-loopback \
    "ip link set can0 down; ip link set can0 type can bitrate 500000 loopback on; ip link set can0 up; candump -n1 -T2000 can0 & sleep 0.3; cansend can0 123#DEADBEEF; wait; ip link set can0 down; ip link set can0 type can bitrate 500000 loopback off; ip link set can0 up" \
    'can0 +123 +\[4\]' 'DE AD BE EF'
check spi0 "ls /sys/bus/platform/drivers/omap2_mcspi/" '^48030000'
check eth0 "ip link show eth0"

exit $((FAILS > 0))
