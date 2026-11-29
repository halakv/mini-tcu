# Mini-TCU: CAN + SPI sensor → Cloud gateway (BeagleBone Black)

A from-scratch vehicle-to-cloud telemetry gateway on a BeagleBone Black, built
to learn Linux kernel drivers. The board runs a self-built Buildroot image; the
CAN controller and the SPI sensor are driven by drivers written in this project.

Full design: [docs/superpowers/specs/2026-11-28-mini-tcu-design.md](docs/superpowers/specs/2026-11-28-mini-tcu-design.md)

## Architecture

```
                 ┌─ CAN 500k ─► SN65HVD230 ─► DCAN1 ─[c_can → mtcu_dcan]─► can0 ───────┐
 STM32 Nucleo ───┤                                                                       ├─► mtcu-gw ─► Protobuf ─► MQTT (Ethernet) ─► cloud receiver
  F446RE         └─ SPI + DRDY ─────────────► SPI0 ──[mtcu_accel (IIO)]──► iio:device0 ──┘
```

The Nucleo plays both roles: a CAN node sending synthetic vehicle signals, and
a SPI "accelerometer" with a register map defined in this repo.

## Phases

1. **Bring-up**: Buildroot image, U-Boot, kernel, device-tree overlays (DCAN1, SPI0)
2. **CAN path** on the stock `c_can` driver
3. **Uplink**: Protobuf over MQTT to a receiver on the laptop
4. **Own CAN driver** `mtcu_dcan` replaces `c_can`, same tests pass
5. **Nucleo SPI sensor** firmware
6. **Own IIO driver** `mtcu_accel`, samples reach the cloud
7. Extras (optional)

## Layout

| Dir | Purpose |
|---|---|
| `br2-external/` | Buildroot external tree: defconfig, board files, DT overlays, packages |
| `drivers/mtcu_dcan/` | Own D_CAN network driver (out-of-tree module) |
| `drivers/mtcu_accel/` | Own SPI IIO sensor driver (out-of-tree module) |
| `gateway/` | `mtcu-gw` daemon (C): CAN + IIO input, decode, publish |
| `proto/` | `telemetry.proto` + nanopb options |
| `cloud/` | Mosquitto (Docker) + `receiver.py` → SQLite |
| `firmware/nucleo/` | F446RE firmware: CAN sender + SPI sensor |
| `include/` | Shared headers: CAN signal table, sensor register map |
| `scripts/` | SD flashing, module deploy, vcan setup, test runners |
| `docs/` | Design, wiring, bring-up log |

## Hardware

- BeagleBone Black (no Wi-Fi/BLE; uplink over Ethernet)
- STM32 NUCLEO-F446RE
- 2× SN65HVD230 3.3 V CAN transceiver breakouts, 120 Ω termination at each end
- USB-serial cable for the BBB debug UART, jumper wires

## Build

```bash
scripts/build.sh                  # host build (Buildroot host prerequisites needed)
scripts/build.sh --docker         # same build in the pinned container (docker/Dockerfile)
scripts/build.sh [--docker] linux # any make target; a defconfig name configures
```

- `MTCU_OUTPUT` (default `output`) selects the Buildroot output directory under the
  repo, e.g. `MTCU_OUTPUT=output-docker scripts/build.sh --docker`.
- **One environment per output dir.** `<output>/.build-env` records `host` or
  `docker`; `build.sh` refuses to build in the other one, because host tools built
  in one environment break in the other. Use a different `MTCU_OUTPUT` or delete the
  directory. An output dir that predates the marker is treated as `host`.
- The image is `mtcu-build:<hash of docker/Dockerfile>` and is built on first use
  (base `debian:bookworm-20250203`, apt from the normal Debian mirrors). The repo is
  mounted at the same absolute path and the build runs as your uid/gid.
- ccache is enabled (`BR2_CCACHE`, cache in `.ccache/`, shared by host and container).
  On an existing tree, re-run `scripts/build.sh mtcu_bbb_defconfig`; it takes effect
  for packages rebuilt afterwards, not for ones already built.

## Quick local test (no hardware)

```bash
sudo modprobe vcan
sudo ip link add dev vcan0 type vcan && sudo ip link set up vcan0
cangen vcan0 &
candump vcan0
```
