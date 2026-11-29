#!/usr/bin/env bash
# Write output/images/sdcard.img to a removable whole disk. Refuses anything else.
# Usage: scripts/flash-sd.sh /dev/sdX
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IMG="$ROOT/output/images/sdcard.img"

die() { echo "flash-sd: $*" >&2; exit 1; }

[ "$#" -eq 1 ] || die "usage: $0 /dev/sdX   (removable USB/SD disk only)"
DEV="$1"

[ -b "$DEV" ] || die "$DEV is not a block device"
[ "$(lsblk -dno TYPE "$DEV")" = "disk" ] || die "$DEV is not a whole disk (partition given?)"

RM="$(lsblk -dno RM "$DEV" | tr -d ' ')"
TRAN="$(lsblk -dno TRAN "$DEV" | tr -d ' ')"
case "$TRAN" in
    usb|mmc) ;;
    *) die "$DEV is not a removable disk (transport='$TRAN', need usb or mmc); refusing" ;;
esac
[ "$RM" = "1" ] || die "$DEV is not a removable disk (RM='$RM', need 1); refusing"

if lsblk -nro MOUNTPOINTS "$DEV" | grep -q .; then
    lsblk -o NAME,SIZE,MOUNTPOINTS "$DEV" >&2
    die "a partition of $DEV is mounted; unmount it first"
fi

[ -f "$IMG" ] || die "$IMG not found; run scripts/build.sh first"

echo "About to ERASE and overwrite:" >&2
lsblk -o NAME,SIZE,MODEL,TRAN,RM "$DEV" >&2
read -r -p "Type the device name ($DEV) to confirm: " REPLY
[ "$REPLY" = "$DEV" ] || die "confirmation did not match; nothing written"

sudo dd if="$IMG" of="$DEV" bs=4M conv=fsync status=progress
sync
echo "Done. You can remove $DEV."
