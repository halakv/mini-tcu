# Phase 1 — Board Bring-up Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The BeagleBone Black boots a self-built Buildroot image from SD, with DCAN1 and SPI0 enabled in the device tree, reachable over ssh on USB and Ethernet.

**Architecture:** Buildroot is pinned as a git submodule; all project config lives in a `BR2_EXTERNAL` tree (`br2-external/`, name `MTCU`). A board DTS includes the mainline `am335x-boneblack.dts` and adds DCAN1 + SPI0 pinmux. A shell check script, run from the laptop over ssh, is the acceptance test for this phase and is written first.

**Tech Stack:** Buildroot (current LTS branch), mainline Linux via `omap2plus_defconfig` + fragment, U-Boot `am335x_evm`, BusyBox init, dropbear, dnsmasq, iproute2, can-utils.

**Spec:** `docs/superpowers/specs/2026-11-28-mini-tcu-design.md` (phase 1 in section 7)

**Who writes it:** Claude writes this phase; the owner reviews each task (spec section 8). No driver code in this phase.

## Global Constraints

- Board: TI AM335x BeagleBone Black; SD boot.
- CAN: DCAN1 on P9.24 (`uart1_txd` pad → `dcan1_rx`, mode 2) and P9.26 (`uart1_rxd` pad → `dcan1_tx`, mode 2); bitrate 500000.
- SPI: SPI0 on P9.22 (sclk), P9.21 (d0), P9.18 (d1), P9.17 (cs0), mode 0.
- Stock `c_can` / `c_can_platform` drivers are used in this phase.
- USB gadget networking: BBB `usb0` = 192.168.7.2/24; laptop gets 192.168.7.1 by DHCP from the BBB.
- Ethernet: `eth0` by DHCP; boot must not block if no cable is plugged in.
- ssh: key-only login as `root` with the existing `~/.ssh/beaglebone` key.
- Hostname: `mtcu`.
- Build output lives in `output/` (git-ignored); Buildroot downloads in `dl/` (git-ignored).

## Review Focus

1. **The board silently boots the old Debian from eMMC** (S2 not held) — the check must fail loudly, not pass on Debian. → Task 1 checks `/etc/os-release` and hostname.
2. **The flash script is pointed at the wrong disk** (the laptop's NVMe) — it must refuse anything that is not a removable, unmounted USB/MMC disk. → Task 5 tests refusal cases.
3. **No Ethernet cable at boot** — boot must still finish and ssh over USB must work. → Task 4 uses a non-blocking DHCP client; Task 6 boots without a cable first.
4. **`can0` exists but cannot come up** because no bitrate is set (BusyBox `ip` cannot set CAN options). → Task 4 brings `can0` up with iproute2 at boot; Task 1 checks state and bitrate.
5. **CAN controller untested without transceivers wired** — the phase must prove the controller works on its own. → Task 1 runs a `loopback on` send/receive test.

---

### Task 1: Phase-1 acceptance check script

**Files:**
- Create: `scripts/check-phase1.sh`

**Interfaces:**
- Produces: `scripts/check-phase1.sh [HOST]` — default HOST `root@192.168.7.2`, ssh key `~/.ssh/beaglebone`. Prints one `PASS`/`FAIL` line per check, exits 0 only if all pass.

- [ ] **Step 1: Write the script with these checks, in order**

| Check | Command on the board | Pass when |
|---|---|---|
| `own-image` | `grep -q Buildroot /etc/os-release` | exit 0 |
| `hostname` | `hostname` | `mtcu` |
| `board` | `tr -d '\0' </proc/device-tree/model` | contains `BeagleBone Black` |
| `can0-up` | `ip -details link show can0` | contains `state UP` (or `ERROR-ACTIVE`) and `bitrate 500000` |
| `can0-driver` | `readlink /sys/class/net/can0/device/driver` | ends in `c_can_platform` |
| `can0-loopback` | `ip link set can0 down; ip link set can0 type can bitrate 500000 loopback on; ip link set can0 up; candump -n1 -T2000 can0 & sleep 0.3; cansend can0 123#DEADBEEF; wait` then restore `loopback off` | candump output contains `123` and `DE AD BE EF` |
| `spi0` | `ls /sys/bus/platform/drivers/omap2_mcspi/` | contains an entry starting `48030000` (SPI0's base address) |
| `eth0` | `ip link show eth0` | interface exists |

Use `ssh -i ~/.ssh/beaglebone -o ConnectTimeout=5 -o BatchMode=yes "$HOST"` for each check; a failed ssh is a `FAIL` for that check, not a script crash.

- [ ] **Step 2: Run it against the board as it is now (stock Debian on eMMC)**

Run: `scripts/check-phase1.sh debian@192.168.7.2`
Expected: `FAIL own-image`, `FAIL hostname`, `PASS board`; overall exit code non-zero.

- [ ] **Step 3: Commit**

```bash
git add scripts/check-phase1.sh
git commit -m "Add phase-1 acceptance check script"
```

---

### Task 2: Buildroot submodule and external tree

**Files:**
- Create: `.gitmodules`, `buildroot/` (submodule)
- Create: `br2-external/external.desc`, `br2-external/external.mk`, `br2-external/Config.in`
- Create: `br2-external/configs/mtcu_bbb_defconfig`
- Create: `scripts/build.sh`
- Modify: `.gitignore` (add `output/`, `dl/`)
- Delete: `br2-external/.gitkeep`

**Interfaces:**
- Produces: `scripts/build.sh [make-target...]` — runs `make -C buildroot O="$PWD/output" BR2_EXTERNAL="$PWD/br2-external" BR2_DL_DIR="$PWD/dl" "$@"`; with no args, configures with `mtcu_bbb_defconfig` if `output/.config` is missing, then builds `all`.
- Produces: external name `MTCU` → `$(BR2_EXTERNAL_MTCU_PATH)` usable in the defconfig.

- [ ] **Step 1: Add Buildroot as a submodule pinned to the newest tag on the current LTS branch (`YYYY.02.x`)**

Run: `git submodule add https://gitlab.com/buildroot.org/buildroot.git buildroot && git -C buildroot checkout <tag>`
Record the tag in the commit message.

- [ ] **Step 2: Write `mtcu_bbb_defconfig`**

Start from `buildroot/configs/beaglebone_defconfig` (same toolchain, kernel, U-Boot choices), then:
- `BR2_TARGET_GENERIC_HOSTNAME="mtcu"`, `BR2_TARGET_GENERIC_ISSUE="Mini-TCU"`
- `BR2_LINUX_KERNEL_CUSTOM_DTS_PATH="$(BR2_EXTERNAL_MTCU_PATH)/board/bbb/am335x-boneblack-mtcu.dts"` (Task 3 creates it)
- `BR2_LINUX_KERNEL_CONFIG_FRAGMENT_FILES="$(BR2_EXTERNAL_MTCU_PATH)/board/bbb/linux.fragment"`
- `BR2_ROOTFS_OVERLAY="$(BR2_EXTERNAL_MTCU_PATH)/board/bbb/rootfs-overlay"`
- `BR2_ROOTFS_POST_IMAGE_SCRIPT="$(BR2_EXTERNAL_MTCU_PATH)/board/bbb/post-image.sh"`
- Packages: `BR2_PACKAGE_CAN_UTILS=y`, `BR2_PACKAGE_IPROUTE2=y`, `BR2_PACKAGE_DROPBEAR=y`, `BR2_PACKAGE_DNSMASQ=y`

- [ ] **Step 3: Verify the configuration resolves**

Run: `scripts/build.sh mtcu_bbb_defconfig && grep -E 'BR2_PACKAGE_(CAN_UTILS|IPROUTE2|DROPBEAR|DNSMASQ)=y|HOSTNAME="mtcu"' output/.config | wc -l`
Expected: `5`

- [ ] **Step 4: Commit**

```bash
git add .gitmodules buildroot br2-external .gitignore scripts/build.sh
git commit -m "Add Buildroot submodule and MTCU external tree"
```

---

### Task 3: Board device tree and kernel config fragment

**Files:**
- Create: `br2-external/board/bbb/am335x-boneblack-mtcu.dts`
- Create: `br2-external/board/bbb/linux.fragment`

**Interfaces:**
- Consumes: paths set in `mtcu_bbb_defconfig` (Task 2).
- Produces: `am335x-boneblack-mtcu.dtb` with labels `&dcan1` and `&spi0` enabled; phases 4–6 will add variants of this file.

- [ ] **Step 1: Write the DTS**

`#include "am335x-boneblack.dts"`, then:
- `&am33xx_pinmux`: `dcan1_pins` with `AM33XX_PADCONF(AM335X_PIN_UART1_RXD, PIN_OUTPUT_PULLUP, MUX_MODE2)` and `AM33XX_PADCONF(AM335X_PIN_UART1_TXD, PIN_INPUT_PULLUP, MUX_MODE2)`; `spi0_pins` for `AM335X_PIN_SPI0_SCLK` (input pull-up — McSPI needs the clock pad input enabled), `AM335X_PIN_SPI0_D0` (input pull-up), `AM335X_PIN_SPI0_D1` (output pull-up), `AM335X_PIN_SPI0_CS0` (output pull-up), all `MUX_MODE0`.
- `&dcan1 { pinctrl-names = "default"; pinctrl-0 = <&dcan1_pins>; status = "okay"; };`
- `&spi0 { pinctrl-names = "default"; pinctrl-0 = <&spi0_pins>; status = "okay"; };` (no child devices yet — phase 5 adds one)
- `/ { model = "TI AM335x BeagleBone Black"; };` unchanged from the base (Task 1's `board` check relies on it).

Note: the spec says "DT overlays"; a board DTS that includes the stock one gives the same result without U-Boot overlay plumbing. Phases 4 and 6 add `-mtcu-dcan.dts` / `-mtcu-accel.dts` variants the same way.

- [ ] **Step 2: Write `linux.fragment`**

```
CONFIG_CAN=y
CONFIG_CAN_C_CAN=m
CONFIG_CAN_C_CAN_PLATFORM=m
CONFIG_SPI_OMAP24XX=y
CONFIG_USB_MUSB_HDRC=y
CONFIG_USB_MUSB_DUAL_ROLE=y
CONFIG_USB_GADGET=y
CONFIG_USB_ETH=m
CONFIG_IIO=y
```

(`CONFIG_IIO` is here so phase 6 builds out-of-tree IIO modules without rebuilding the kernel.)

- [ ] **Step 3: Build the kernel and check the DTB**

Run: `scripts/build.sh linux && output/host/bin/dtc -I dtb -O dts output/images/am335x-boneblack-mtcu.dtb 2>/dev/null | grep -oE 'dcan1_pins|spi0_pins' | sort -u | wc -l`
Expected: `2` (mainline nests these controllers under `target-module@…` nodes, so check by pinmux name; Task 6's on-board check is the real proof both controllers probe)

Run: `grep -E '^CONFIG_(CAN_C_CAN_PLATFORM|USB_ETH)=m' output/build/linux-*/.config | wc -l`
Expected: `2`

- [ ] **Step 4: Commit**

```bash
git add br2-external/board/bbb/am335x-boneblack-mtcu.dts br2-external/board/bbb/linux.fragment
git commit -m "Add BBB board DTS (DCAN1, SPI0) and kernel fragment"
```

---

### Task 4: Root filesystem — networking, ssh, CAN at boot

**Files:**
- Create: `br2-external/board/bbb/rootfs-overlay/etc/network/interfaces`
- Create: `br2-external/board/bbb/rootfs-overlay/etc/dnsmasq.conf`
- Create: `br2-external/board/bbb/rootfs-overlay/etc/modules-load.mtcu` (one module per line)
- Create: `br2-external/board/bbb/rootfs-overlay/etc/init.d/S30mtcu-modules`
- Create: `br2-external/board/bbb/rootfs-overlay/etc/init.d/S45can`
- Create: `br2-external/board/bbb/rootfs-overlay/root/.ssh/authorized_keys` (contents of `~/.ssh/beaglebone.pub`)

**Interfaces:**
- Consumes: modules `g_ether`, `c_can_platform` from Task 3.
- Produces: at boot, `usb0` = 192.168.7.2/24 with dnsmasq handing out 192.168.7.1; `eth0` DHCP in the background; `can0` up at 500000. `S45can` accepts `start|stop|restart` so later phases can reuse it with `mtcu_dcan`.

- [ ] **Step 1: Write the files**

- `interfaces`: `lo` loopback; `usb0` static 192.168.7.2/24 (`allow-hotplug`); `eth0` `inet dhcp` with `udhcpc_opts -b -t 3` so it backgrounds instead of blocking.
- `dnsmasq.conf`: `interface=usb0`, `bind-interfaces`, `dhcp-range=192.168.7.1,192.168.7.1,255.255.255.0,1h`, no DNS (`port=0`).
- `modules-load.mtcu`: `g_ether`, `c_can_platform`. `S30mtcu-modules` `modprobe`s each line, before networking (`S40network`).
- `S45can start`: `ip link set can0 type can bitrate 500000 restart-ms 100 && ip link set can0 up` using `/sbin/ip` from iproute2 (BusyBox `ip` cannot set CAN options — ensure the iproute2 binary wins on `PATH` or call it by full path).
- Permissions: `authorized_keys` 0600, `/root/.ssh` 0700, init scripts 0755 (set via a `BR2_ROOTFS_DEVICE_TABLE`-style permissions file or a post-build `chmod`).

- [ ] **Step 2: Rebuild and verify the target tree**

Run: `scripts/build.sh && ls output/target/etc/init.d/ | grep -E 'S30mtcu-modules|S45can|S50dropbear|S80dnsmasq' | wc -l`
Expected: `4`

Run: `stat -c '%a' output/target/root/.ssh/authorized_keys`
Expected: `600`

- [ ] **Step 3: Commit**

```bash
git add br2-external/board/bbb/rootfs-overlay br2-external/configs/mtcu_bbb_defconfig
git commit -m "Rootfs: USB/Ethernet networking, dropbear key login, can0 at boot"
```

---

### Task 5: SD image and safe flashing script

**Files:**
- Create: `br2-external/board/bbb/genimage.cfg`, `br2-external/board/bbb/uEnv.txt`, `br2-external/board/bbb/post-image.sh`
- Create: `scripts/flash-sd.sh`

**Interfaces:**
- Produces: `output/images/sdcard.img` (FAT boot partition with `MLO`, `u-boot.img`, `zImage`, `am335x-boneblack-mtcu.dtb`, `uEnv.txt`; ext4 rootfs).
- Produces: `scripts/flash-sd.sh /dev/sdX` — writes `sdcard.img` to a removable disk only.

- [ ] **Step 1: Write the image files**

Start from `buildroot/board/beaglebone/{genimage.cfg,uEnv.txt,post-image.sh}`. Changes: `uEnv.txt` sets `fdtfile=am335x-boneblack-mtcu.dtb` and `console=ttyS0,115200n8`; `genimage.cfg` puts `am335x-boneblack-mtcu.dtb` in the boot partition.

- [ ] **Step 2: Write `flash-sd.sh`, with these refusal tests first, as a `--self-test` mode**

`flash-sd.sh` must refuse (non-zero exit, clear message, nothing written) when:
- no argument is given;
- the device is not a whole disk (`/dev/sdb1`);
- `lsblk -dno RM` is not `1` or `lsblk -dno TRAN` is not `usb`/`mmc` (e.g. `/dev/nvme0n1`);
- any partition of the device is mounted;
- the user does not type the device name back at the prompt.

It writes with `dd if=output/images/sdcard.img of=$DEV bs=4M conv=fsync status=progress`, then `sync`.

- [ ] **Step 3: Run the refusal tests**

Run: `scripts/flash-sd.sh /dev/nvme0n1; echo "exit=$?"`
Expected: message saying it is not a removable disk; `exit=1`; no write.

Run: `scripts/flash-sd.sh; echo "exit=$?"`
Expected: usage message; `exit=1`.

- [ ] **Step 4: Build the image and check its boot partition**

Run: `scripts/build.sh && output/host/bin/mdir -i output/images/boot.vfat ::/ | grep -E 'MLO|u-boot|zImage|mtcu|uEnv' | wc -l`
Expected: `5`

- [ ] **Step 5: Commit**

```bash
git add br2-external/board/bbb/genimage.cfg br2-external/board/bbb/uEnv.txt br2-external/board/bbb/post-image.sh scripts/flash-sd.sh
git commit -m "SD image layout and removable-only flash script"
```

---

### Task 5b: Docker build environment and ccache

Added at the owner's request (2026-11-28): a pinned, reproducible build host, plus ccache so clean rebuilds are fast.

**Files:**
- Create: `docker/Dockerfile`
- Modify: `scripts/build.sh`
- Modify: `br2-external/configs/mtcu_bbb_defconfig` (ccache)
- Modify: `.gitignore` (add `.ccache/`, `output-*/`)
- Modify: `README.md` (Build section)

**Interfaces:**
- Consumes: `scripts/build.sh [make-target...]` from Task 2 — unchanged behaviour without `--docker`.
- Produces: `scripts/build.sh --docker [make-target...]` — same targets, run inside image `mtcu-build:<first 12 hex of sha256 of docker/Dockerfile>`, built automatically if missing.
- Produces: env var `MTCU_OUTPUT` (default `output`) selects the Buildroot output directory, relative to the repo root.
- Produces: `<output>/.build-env` containing `host` or `docker`; `build.sh` refuses (exit 1, message naming both environments and the fix: use another `MTCU_OUTPUT` or delete the directory) when the requested environment differs from the recorded one. Mixing host-built and container-built host tools in one output dir breaks builds.

- [ ] **Step 1: Write `docker/Dockerfile`**

`FROM debian:bookworm-20250203` (same base Buildroot's own CI image uses in `buildroot/support/docker/Dockerfile`). Install the Buildroot host package list from that file (build-essential, bc, bzip2, cpio, file, git, rsync, unzip, wget, python3, perl, libncurses-dev, ccache, locales, etc.), generate `en_US.UTF-8`. Build args `UID`/`GID` create user `builder` with matching ids so files in the mounted repo stay owned by the owner. No repo content is copied into the image.

- [ ] **Step 2: Extend `build.sh`**

`--docker` as the first argument: build the image if `docker image inspect` fails (`--build-arg UID=$(id -u) --build-arg GID=$(id -g)`), then `docker run --rm -t -u "$(id -u):$(id -g)" -v "$ROOT:$ROOT" -w "$ROOT"` and run the same make invocation inside. The repo is mounted at the same absolute path, so `$(BR2_EXTERNAL_MTCU_PATH)` and `.ccache` paths are identical on host and in the container. Write/check `<output>/.build-env` before running make.

- [ ] **Step 3: Enable ccache**

Defconfig: `BR2_CCACHE=y`, `BR2_CCACHE_DIR="$(BR2_EXTERNAL_MTCU_PATH)/../.ccache"`.

- [ ] **Step 4: Verify environment guard**

Run: `scripts/build.sh --docker mtcu_bbb_defconfig; echo "exit=$?"` (existing `output/` was built on the host)
Expected: refusal message; `exit=1`; nothing run.

- [ ] **Step 5: Verify a container build**

Run (background, long): `MTCU_OUTPUT=output-docker scripts/build.sh --docker mtcu_bbb_defconfig && MTCU_OUTPUT=output-docker scripts/build.sh --docker linux`
Expected: succeeds; `output-docker/images/am335x-boneblack-mtcu.dtb` exists; `cat output-docker/.build-env` → `docker`; `find .ccache -type f | head -1` prints a file; `stat -c %U output-docker/images/zImage` → the owner's username.

- [ ] **Step 6: Document and commit**

README "Build" section: host build (`scripts/build.sh`), container build (`scripts/build.sh --docker`), `MTCU_OUTPUT`, and the one-environment-per-output-dir rule.

```bash
git add docker/Dockerfile scripts/build.sh br2-external/configs/mtcu_bbb_defconfig .gitignore README.md
git commit -m "Add Docker build environment and ccache"
```

---

### Task 6: First boot on the board and phase-1 sign-off

**Files:**
- Create: `docs/bring-up.md` (boot log excerpt, how to boot from SD, laptop setup, check output)
- Create: `docs/wiring.md` (debug UART now; table rows for DCAN1 and SPI0 pins from Global Constraints, marked "not wired yet")

**Interfaces:**
- Consumes: everything above.
- Produces: a known-good image that phases 2–6 build on.

- [ ] **Step 1: Owner flashes the SD card**

Run: `scripts/flash-sd.sh /dev/sdX` (the SD card's device, from `lsblk`).

- [ ] **Step 2: Owner boots from SD with no Ethernet cable**

Connect the USB-serial cable to the debug header (J1: GND, RX, TX at 115200 8N1). Hold S2 (the boot button near the SD slot) while applying power. Expected on serial: U-Boot loads `am335x-boneblack-mtcu.dtb`, kernel boots, `Mini-TCU` issue banner and a login prompt.

- [ ] **Step 3: Run the acceptance check over USB**

Run: `scripts/check-phase1.sh`
Expected: every line `PASS` except possibly `eth0` link state (only existence is checked); exit 0.

- [ ] **Step 4: Plug in Ethernet and check ssh over it**

Run on the board (serial or USB ssh): `ip -4 addr show eth0`, then from the laptop `ssh -i ~/.ssh/beaglebone root@<that address> hostname`
Expected: an address from the router; `mtcu`.

- [ ] **Step 5: Write the docs and commit**

```bash
git add docs/bring-up.md docs/wiring.md
git commit -m "Phase 1 done: own image boots, DCAN1 loopback and SPI0 verified"
```
