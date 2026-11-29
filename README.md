# Mini-TCU: CAN → BLE → Cloud gateway (BeagleBone Black)

A small, portfolio-grade vehicle-to-cloud stack running on a BeagleBone Black.

## Architecture

```
 CAN bus ──► SN65HVD230 ──► BBB DCAN0/1 (SocketCAN)
                                  │
                                  ▼
                           mini-tcu daemon ──► Protobuf ──► MQTT / gRPC ──► cloud endpoint
                                  │
                                  ▼
                 BLE host (BTstack / BlueZ) ──UART H4──► Telink MCU (HCI controller)
```

## Components

| Dir        | Purpose |
|------------|---------|
| `can/`     | SocketCAN reader on DCAN0/1; frame decoding. Test with `can-utils` (`cangen`, `canplayer`, `candump`) or an STM32F446RE bxCAN node as a second peer. |
| `ble/`     | BLE host on the BBB (BTstack or BlueZ) talking to a Telink MCU over UART H4 (host/controller split). |
| `proto/`   | Protobuf schemas for telemetry messages. |
| `uplink/`  | MQTT or gRPC client publishing encoded telemetry. |
| `cloud/`   | Minimal cloud/backend endpoint that receives and stores telemetry. |
| `scripts/` | Board setup (device tree overlays for DCAN, UART), vcan helpers, flashing. |
| `docs/`    | Design notes, wiring, bring-up log. |

## Hardware

- BeagleBone Black
- 3.3 V CAN transceiver (SN65HVD230 breakout) on DCAN0 and/or DCAN1
- Telink BLE MCU flashed as an HCI controller (UART H4)
- Optional: STM32F446RE Nucleo as a second CAN node

## Quick local test (no hardware)

```bash
sudo modprobe vcan
sudo ip link add dev vcan0 type vcan && sudo ip link set up vcan0
cangen vcan0 &
candump vcan0
```
