#!/usr/bin/env bash
# Write $MTCU_OUTPUT/images/sdcard.img (default output/) to a removable whole disk. Refuses anything else.
# Usage: scripts/flash-sd.sh /dev/sdX
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/output-dir.sh
. "$ROOT/scripts/lib/output-dir.sh"
IMG="$OUT/images/sdcard.img"

die() { echo "flash-sd: $*" >&2; exit 1; }

[ "$#" -eq 1 ] || die "usage: $0 /dev/sdX   (removable USB/SD disk only)"
DEV="$1"

# All safety checks on $DEV; called before and again right before the write.
check_device() {
    [ -b "$DEV" ] || die "$DEV is not a block device"
    local type rm tran mnt
    type="$(lsblk -dno TYPE "$DEV")" || die "lsblk failed for $DEV"
    [ "$type" = "disk" ] || die "$DEV is not a whole disk (partition given?)"

    rm="$(lsblk -dno RM "$DEV" | tr -d ' ')" || die "lsblk failed for $DEV"
    tran="$(lsblk -dno TRAN "$DEV" | tr -d ' ')" || die "lsblk failed for $DEV"
    case "$tran" in
        usb|mmc) ;;
        *) die "$DEV is not a removable disk (transport='$tran', need usb or mmc); refusing" ;;
    esac
    [ "$rm" = "1" ] || die "$DEV is not a removable disk (RM='$rm', need 1); refusing"

    # No -d: include partitions. Capture first so an lsblk failure is fatal.
    mnt="$(lsblk -nro MOUNTPOINT "$DEV")" || die "lsblk failed for $DEV"
    if [ -n "$mnt" ]; then
        lsblk -o NAME,SIZE,MOUNTPOINT "$DEV" >&2
        die "a partition of $DEV is mounted; unmount it first"
    fi
}

check_device
[ -f "$IMG" ] || die "$IMG not found; run scripts/build.sh first"

# Authenticate now so no sudo prompt sits between the final check and the write.
sudo -v || die "sudo authentication failed"

echo "About to ERASE and overwrite:" >&2
echo "Image: $IMG (modified $(date -r "$IMG" '+%F %T'))" >&2
lsblk -o NAME,SIZE,MODEL,TRAN,RM "$DEV" >&2
read -r -p "Type the device name ($DEV) to confirm: " REPLY
[ "$REPLY" = "$DEV" ] || die "confirmation did not match; nothing written"

check_device
sudo dd if="$IMG" of="$DEV" bs=4M conv=fsync,nocreat status=progress
sync
echo "Done. You can remove $DEV."
