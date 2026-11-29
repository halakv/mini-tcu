# Mini-TCU — Design

Date: 2026-11-28 · Status: draft for approval

## 1. Intent

A personal proof of concept, built from scratch on an open Linux board
(BeagleBone Black). Its main purpose is to get **hands-on Linux driver
experience** inside a realistic, end-to-end system: a small vehicle-to-cloud
telemetry gateway (a cut-down TCU) that reads CAN and a SPI sensor and sends the
data to a cloud receiver.

The gateway is the vehicle for learning, not the product. When a choice trades
gateway polish against driver/kernel learning, learning wins.

## 2. Goals, non-goals, anti-goals

**Goals**
- Boot a self-built Linux image on the BBB: Buildroot, U-Boot, kernel, own
  device-tree overlays.
- Run a working end-to-end path: CAN frames and SPI sensor samples in →
  decoded values → Protobuf → MQTT over Ethernet to a cloud receiver.
- Write and run **two own kernel drivers**:
  - `mtcu_dcan` — a CAN network driver for the AM335x D_CAN controller that
    replaces the stock `c_can`/`c_can_platform`.
  - `mtcu_accel` — an IIO driver for a SPI "accelerometer" that the STM32
    Nucleo emulates, with a register map designed in this project.
- `mtcu_dcan` passes the same tests the stock driver passed; `mtcu_accel`
  passes its own scripted tests.

**Non-goals**
- Wireless of any kind (no BLE, no Wi-Fi). The BBB has neither, and the owner
  has no radio hardware. A USB Wi-Fi dongle may be added at the very end, with
  its stock driver, purely for convenience.
- Production hardening, OTA updates, security hardening, secure boot. In particular
  the serial console logs in as root with no password (bench convenience; ssh stays
  key-only) — set a root password hash or disable the console getty before any image
  leaves the bench.
- Real vehicle installation, real DBC coverage, ISO-TP/UDS diagnostics.
- Portability to other boards (allowed later, not designed for now).
- Upstreaming the drivers.
- A polished cloud: no dashboards beyond printing/storing what arrives.

**Anti-goals** (failure even if it "works")
- Finishing the gateway on stock drivers and never writing the drivers.
- A driver that only works because user space works around its bugs.
- Running stock Debian and installing packages instead of building the image.
- Reading the sensor from user space with `spidev` instead of a kernel driver.

## 3. Constraints

- Hardware on hand:
  - BeagleBone Black (AM335x, single Cortex-A8 @ 1 GHz, 512 MB RAM), confirmed
    `TI AM335x BeagleBone Black`, currently running stock Debian 11. No
    Bluetooth, no Wi-Fi.
  - STM32 NUCLEO-F446RE (no radio). It plays two roles at once: CAN traffic
    generator and SPI sensor.
  - Needed: two SN65HVD230 3.3 V CAN transceiver breakouts (one per node),
    a USB-serial cable for the BBB debug UART0, jumper wires.
- CAN bus: 500 kbit/s classical CAN, 120 Ω termination at both ends.
- SPI: BBB is master on SPI0, Nucleo is slave; one extra GPIO from the Nucleo
  to the BBB as a data-ready interrupt. All 3.3 V, common ground.
- Host: Linux x86_64 laptop builds everything; BBB reachable over USB gadget
  networking as `bbb` (192.168.7.2) — already in `~/.ssh/config`. Uplink to
  the cloud receiver goes over the BBB Ethernet port.
- One person, evenings/weekends; each phase must end in something demonstrable.
- Repo: `github.com/halakv/mini-tcu`, personal identity, already set up.

## 4. Approaches considered

**Overall path**
1. **Stock drivers + stock Debian, all work in user space.** Teaches almost
   nothing about drivers. Rejected.
2. **Own image, working system on stock drivers first, then replace drivers
   one at a time.** Each own driver has a known-good reference to diff against
   and fall back to. **Chosen by the owner.**
3. **Own drivers from day one, no stock fallback.** Same learning, much harder
   debugging, no demo until the end. Rejected.

**Second data source / second driver** (after dropping BLE)
- **BLE via an external HCI controller over UART** (Telink, nRF52840, ESP32,
  STM32WB). Would need new hardware and interfacing work. Dropped by the owner.
- **USB Wi-Fi dongle.** Stock driver only; no driver learning. Dropped.
- **Nucleo as a SPI sensor with an own IIO driver.** Uses hardware on hand,
  the owner designs both ends of the interface. **Chosen by the owner.**

## 5. Decisions

Decided by the owner:
- Approach 2 and its phase order (section 7).
- No BLE, no Wi-Fi; uplink over Ethernet.
- Second driver is a SPI sensor driver for the Nucleo-emulated device.
- The owner writes both drivers; Claude guides (section 8).

Proposed by Claude (owner may override):
- **OS build: Buildroot** with a `BR2_EXTERNAL` tree in this repo. Smaller and
  faster to understand than Yocto; every layer is visible. Kernel: the mainline
  LTS that Buildroot's BBB defconfig uses at the time of starting.
- **Sensor driver uses the IIO subsystem** with `regmap-spi`, exposing
  channels in sysfs and a triggered buffer fed by the data-ready interrupt.
  IIO is where real accelerometer drivers live, so the patterns transfer.
- **Uplink: MQTT** (Mosquitto broker). Light on a single-core board, easy to
  watch with `mosquitto_sub`. Payload: Protobuf.
- **Gateway daemon language: C**, with `nanopb` for Protobuf and
  `libmosquitto` for MQTT. One language close to the kernel work.
- **Cloud receiver: Python** script plus Mosquitto in Docker on the laptop,
  storing messages in SQLite. A real cloud VM is optional, later.
- **Nucleo firmware: STM32 HAL / CubeMX**, CAN sender and SPI slave in one
  firmware. `cangen`/`canplayer` on `vcan0` on the laptop for daemon
  development without hardware.

## 6. Architecture

```
                   ┌──────────── CAN 500k ─────────────► SN65HVD230 ─► DCAN1 ─[c_can → mtcu_dcan]─► can0 ──┐
 STM32 Nucleo ─────┤                                                                                         ├─► mtcu-gw (C)
  F446RE           └── SPI (slave) + DRDY GPIO ───────────────────────► SPI0 ──[mtcu_accel (IIO)]─► iio:device0 ┘      │
                                                                                                                       ▼
                                                                                      nanopb ─► libmosquitto ─► MQTT over Ethernet
                                                                                                                       │
                                                                                     laptop: Mosquitto + receiver.py → SQLite
```

### Emulated sensor interface (Claude's proposal; owner may change)

SPI mode 0, ≤ 1 MHz. Transaction: first byte = `R/W̄ bit (bit 7) | address`,
then data bytes; auto-increment on multi-byte reads.

| Addr | Name | Access | Meaning |
|---|---|---|---|
| 0x00 | `WHO_AM_I` | R | fixed `0x5A` |
| 0x01 | `CTRL` | R/W | bit0 enable, bits 3:1 output data rate (1/10/50/100 Hz), bit7 soft reset |
| 0x02 | `STATUS` | R | bit0 data ready (cleared by reading `DATA`) |
| 0x03 | `INT_CFG` | R/W | bit0 enable data-ready interrupt on the DRDY pin (active high) |
| 0x10–0x15 | `DATA_X/Y/Z` | R | int16 little-endian, 1 LSB = 1 mg |
| 0x16–0x17 | `TEMP` | R | int16, 1 LSB = 0.01 °C |
| 0x18 | `SEQ` | R | sample counter, wraps at 255 |

The Nucleo produces plausible values (gravity on Z plus slow sinusoids, temp
drifting slowly). The register map lives in one header shared by the firmware
and the driver.

### Repo layout

| Dir | Contents |
|---|---|
| `br2-external/` | Buildroot external tree: defconfig, board files, DT overlays, rootfs overlay, packages for `mtcu-gw` and the drivers |
| `drivers/mtcu_dcan/` | out-of-tree kernel module + Kbuild |
| `drivers/mtcu_accel/` | out-of-tree kernel module + Kbuild |
| `gateway/` | `mtcu-gw` daemon: CAN input, IIO input, decode, publish |
| `proto/` | `telemetry.proto` + nanopb options |
| `cloud/` | `docker-compose.yml`, `receiver.py` |
| `firmware/nucleo/` | F446RE firmware: CAN sender + SPI sensor |
| `include/` | headers shared by firmware, drivers, and daemon (CAN signal table, sensor register map) |
| `scripts/` | flash SD card, deploy module over ssh, vcan setup, test runners |
| `docs/` | this design, wiring diagram, bring-up log |

## 7. Phases and exit criteria

| # | Phase | Exit criterion |
|---|---|---|
| 1 | **Bring-up**: Buildroot image, U-Boot, kernel, DT overlays enabling DCAN1 and SPI0 with pinmux | BBB boots own image from SD; `ip link` shows `can0`; SPI0 controller probed; ssh works over USB and Ethernet |
| 2 | **CAN path on `c_can`**: Nucleo CAN sender, wiring, `mtcu-gw` reads and decodes | `candump can0` shows Nucleo frames; daemon logs decoded signals; 10 min run with 0 missed frames at 100 frames/s |
| 3 | **Uplink**: `telemetry.proto`, MQTT publish over Ethernet, laptop receiver | receiver stores one message per second with current signal values |
| 4 | **Own `mtcu_dcan`** | with `c_can` disabled, phase-2 and phase-3 tests pass unchanged; `ip -details -statistics link show can0` shows sane counters; bus-off recovery works when CAN-H/CAN-L are shorted then released |
| 5 | **Nucleo SPI sensor** firmware, checked from a logic analyser or a temporary user-space `spidev` test (test tool only, not the product path) | `WHO_AM_I` reads `0x5A`; `SEQ` increments at the set rate; DRDY toggles |
| 6 | **Own `mtcu_accel` IIO driver** and daemon integration | `in_accel_{x,y,z}_raw` and `in_temp_raw` readable in sysfs; triggered buffer at 100 Hz for 10 min with no `SEQ` gaps; samples appear in the cloud receiver |
| 7 | **Extras (optional)** | debugfs counters, runtime PM, a USB Wi-Fi dongle on its stock driver — owner picks |

The test runs for phases 2–3 are scripted in `scripts/` so phase 4 re-runs
exactly the same checks against `mtcu_dcan`. Missed CAN frames are counted
with a rolling sequence byte in every Nucleo frame.

### Driver scope

`mtcu_dcan` must implement: platform driver bound by its own DT `compatible`
(`mtcu,am335x-dcan`) so it never conflicts with `c_can`; clock and reset
handling; bit-timing via the CAN core (`can_bittiming_const`); `net_device`
ops; RX through NAPI from message objects; TX with flow control; error-state
reporting (error-active / warning / passive / bus-off) and restart via
`restart-ms`. Interrupt-driven. Not required: CAN FD (hardware has none), DMA,
power management.

`mtcu_accel` must implement: SPI driver bound by DT `compatible`
(`mtcu,accel`); `WHO_AM_I` check at probe; `regmap-spi` for register access;
IIO channels for X/Y/Z acceleration and temperature with `scale`; selectable
sampling frequency via `sampling_frequency`; triggered buffer driven by the
DRDY interrupt (threaded IRQ); clean remove/unbind. Not required: FIFO, power
management, events/thresholds.

## 8. Who builds what

Decided by the owner:
- **The owner writes both kernel drivers.** Claude guides and reviews; Claude
  does not produce driver code. Phases 4 and 6 in the plan are a guided
  learning path, not implementation tasks: for each step, what to read (TRM
  section, kernel docs, a reference driver), what to build, how to test it,
  and a review checkpoint.

Proposed by Claude (owner may override):
- **Drivers are written from the AM335x TRM and kernel APIs.** Mainline
  `c_can` and existing IIO SPI accelerometer drivers may be read as references
  and diffed against, but not copied.
- Driver steps, roughly:
  - `mtcu_dcan`: probe + DT binding → clocks/reset → register access and
    message-object setup → bit timing → TX → RX with NAPI → error states and
    bus-off restart → statistics.
  - `mtcu_accel`: probe + `WHO_AM_I` → regmap → IIO raw channels and scale →
    sampling frequency → DRDY IRQ + triggered buffer → remove/unbind.
- **Everything else Claude may write, with the owner reviewing**: Buildroot
  tree and DT overlays, `mtcu-gw` daemon, Nucleo firmware, cloud receiver,
  and test scripts. The owner can take over any of these at any time.

## 9. Left to the builder

- Exact kernel and Buildroot versions (a current LTS that boots).
- Exact pins: DCAN1 (P9.24/P9.26), SPI0 (P9.17/18/21/22), a free GPIO for
  DRDY, and the matching Nucleo pins — record them in `docs/wiring.md`.
- The CAN IDs, signal scaling, and frame rates in the synthetic traffic, as long
  as they stay a plain table in `include/`.
- Daemon internals — prefer one `epoll` loop on the single-core board.
