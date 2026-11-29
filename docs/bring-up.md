# Bring-up log

## Phase 1 — own image boots (2026-11-28)

**Result:** BBB boots the Buildroot image from SD; `scripts/check-phase1.sh` passes 8/8 over USB.
Ethernet ssh not yet tested (no cable at the time).

### Build and flash

```bash
scripts/build.sh                    # or: MTCU_OUTPUT=output-docker scripts/build.sh --docker
lsblk                               # find the SD card in a USB reader (RM=1, TRAN=usb)
udisksctl unmount -b /dev/sdX1      # unmount every auto-mounted partition first
scripts/flash-sd.sh /dev/sdX        # MTCU_OUTPUT picks which build's sdcard.img
```

### Booting from SD

- This board's eMMC (`mmcblk1`, 3.6 GB) is empty, so the ROM falls back to the SD card on
  its own. If the eMMC ever holds a bootable image, hold **S2** (button near the SD slot) while
  applying power.
- Keep the stock Debian card (14.8 GB) as a known-good fallback — swap cards to go back.
- Boot path: MLO → U-Boot 2026.01 → `distro_bootcmd` → `extlinux/extlinux.conf` on the FAT
  partition → `zImage` + `am335x-boneblack-mtcu.dtb`. `uEnv.txt` is **not** read by this U-Boot.
- Avoid `saveenv` in U-Boot: it writes `uboot.env` to the SD FAT partition and overrides defaults.

### Laptop side

- The board's dnsmasq hands the laptop `192.168.7.1` on the USB interface (`enx…`).
- After reflashing, the board has a new ssh host key. `check-phase1.sh` accepts a new key
  automatically; if an old key for 192.168.7.2 is still known, clear it once:
  `ssh-keygen -R 192.168.7.2`.
- Login: `ssh -i ~/.ssh/beaglebone root@192.168.7.2`. Serial console: J1, 115200 8N1
  (root, no password).
- **Bench-only:** the serial console gives a root shell with no password, on purpose, so the
  board stays reachable when a driver under test breaks networking. Ssh stays key-only. Before
  this image (or anything derived from it) leaves the bench, set `BR2_TARGET_GENERIC_ROOT_PASSWD`
  (a hash, not plain text) or disable the console getty (`BR2_TARGET_GENERIC_GETTY`).
- Boot without an Ethernet cable takes ~9 s longer (udhcpc tries 3 times, then backgrounds).

### What the first boot showed

```
kernel   6.18.1   cmdline: console=ttyS0,115200n8 root=/dev/mmcblk0p2 rw rootfstype=ext4 rootwait
can0     c_can_platform 481d0000.can (DCAN1), ERROR-ACTIVE, bitrate 500000, sample-point 0.875,
         clock 24 MHz, restart-ms 100
usb0     192.168.7.2/24 (g_ether, RNDIS + ECM)
eth0     present (cpsw-switch), down without cable
memory   488 MB total, ~20 MB used after boot
rootfs   51 MB ext4, 13.7 MB free  ← grow BR2_TARGET_ROOTFS_EXT2_SIZE before phase 2
```

`check-phase1.sh`:

```
PASS own-image
PASS hostname
PASS board
PASS can0-up
PASS can0-driver
PASS can0-loopback
PASS spi0
PASS eth0
exit=0
```

### Open items

- Test ssh over Ethernet (`ip -4 addr show eth0`, then ssh to that address).
- Grow the root filesystem (the partition is 512 MB; the ext4 inside is the ~60 MB default).
