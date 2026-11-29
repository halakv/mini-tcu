# Wiring

All signals are 3.3 V. Share a common ground between the BBB, the Nucleo, and each transceiver.

## BBB debug UART (J1, 6-pin header)

| J1 pin | Signal | USB-serial cable (3.3 V) |
|---|---|---|
| 1 (white dot) | GND | GND |
| 4 | RX (BBB receives) | TX |
| 5 | TX (BBB transmits) | RX |

115200 8N1. Pins 2, 3, 6 not connected.

## DCAN1 → SN65HVD230 (phase 2, not wired yet)

| BBB pin | Pad (mode 2) | Signal | Transceiver |
|---|---|---|---|
| P9.24 | `uart1_txd` | `dcan1_rx` | R (RXD) |
| P9.26 | `uart1_rxd` | `dcan1_tx` | D (TXD) |
| P9.3 / P9.4 | — | 3.3 V | VCC |
| P9.1 / P9.2 | — | GND | GND |

The pad names look inverted relative to the CAN signals — that is correct (`uart1_rxd` pad
carries `dcan1_tx`). Bus: CANH/CANL to the Nucleo's transceiver, 120 Ω at each end, 500 kbit/s.

## SPI0 → Nucleo SPI slave (phase 5, not wired yet)

| BBB pin | Signal |
|---|---|
| P9.22 | SPI0 SCLK |
| P9.21 | SPI0 D0 (MISO — BBB input) |
| P9.18 | SPI0 D1 (MOSI — BBB output) |
| P9.17 | SPI0 CS0 |
| TBD | DRDY interrupt from the Nucleo (free GPIO, chosen in phase 5) |

Mode 0, ≤ 1 MHz. Nucleo pins are chosen in phase 5.
