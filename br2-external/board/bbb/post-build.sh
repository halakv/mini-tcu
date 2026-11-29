#!/bin/sh
# Fix permissions in the target tree (overlay copy does not preserve
# restrictive modes from git, which only tracks the exec bit).
set -e
TARGET_DIR="$1"
chmod 0700 "$TARGET_DIR/root/.ssh"
chmod 0600 "$TARGET_DIR/root/.ssh/authorized_keys"
chmod 0755 "$TARGET_DIR/etc/init.d/S30mtcu-modules" "$TARGET_DIR/etc/init.d/S45can"
