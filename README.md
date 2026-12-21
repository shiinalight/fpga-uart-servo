# FPGA UART Servo Controller

[![simulation](https://github.com/shiinalight/fpga-uart-servo/actions/workflows/ci.yml/badge.svg)](https://github.com/shiinalight/fpga-uart-servo/actions/workflows/ci.yml)
![VHDL-2008](https://img.shields.io/badge/VHDL-2008-blue)
![GHDL](https://img.shields.io/badge/simulator-GHDL-orange)
![License: MIT](https://img.shields.io/badge/license-MIT-green)
[![Run on EDA Playground](https://img.shields.io/badge/EDA_Playground-run_online-0969da)](https://www.edaplayground.com/x/efka)
[![View waveform](https://img.shields.io/badge/waveform-view_online-8250df)](https://wavedrom.live/?github=shiinalight/fpga-uart-servo/main/docs/servo_uart_top.vcd)

Control a hobby servo from a PC over a serial line, implemented in VHDL.
Type `S90` in a serial terminal: the servo moves to 90° and the FPGA answers `OK`.

The design is board-independent VHDL-2008. Every module has a self-checking testbench, and GitHub Actions runs all of them plus a synthesis check on every push.

![End-to-end waveform](docs/wave_end_to_end.png)

## Try it online, nothing to install

- **[Run the testbench on EDA Playground](https://www.edaplayground.com/x/efka)**: the whole design and the end-to-end test, simulated with GHDL in the browser. Press *Run* and look for `tb_servo_uart_top: PASS` in the log.
- **[Explore the waveform on WaveDrom](https://wavedrom.live/?github=shiinalight/fpga-uart-servo/main/docs/servo_uart_top.vcd)**: the full end-to-end simulation (`docs/servo_uart_top.vcd`), zoomable in the browser.

## Architecture

```mermaid
flowchart LR
    PC["PC<br/>serial terminal"] -- rx --> RX[uart_rx]
    RX -- byte --> F[byte_fifo<br/>16 bytes]
    F --> P[cmd_parser]
    P -- reply bytes --> TX[uart_tx]
    TX -- tx --> PC
    P -- angle 0..180 --> PWM[servo_pwm]
    PWM -- "50 Hz, 1.0–2.0 ms pulse" --> S((Servo))
```

| Module | What it does |
|---|---|
| [`uart_rx`](rtl/uart_rx.vhd) | 8N1 receiver: two-flop input synchronizer, mid-bit sampling, start-bit glitch rejection, framing-error flag |
| [`uart_tx`](rtl/uart_tx.vhd) | 8N1 transmitter with a `busy` handshake |
| [`byte_fifo`](rtl/byte_fifo.vhd) | First-word-fall-through FIFO, 16 bytes: commands arriving during a reply wait here |
| [`cmd_parser`](rtl/cmd_parser.vhd) | Parses `S<angle>`, range-checks it, answers `OK` or `ERR`; after a lost byte it skips to the next line end and answers `ERR` |
| [`servo_pwm`](rtl/servo_pwm.vhd) | 20 ms period; pulse width comes from a ROM computed at elaboration time (no hardware divider); the angle is latched once per period so a pulse is never cut short |
| [`servo_uart_top`](rtl/servo_uart_top.vhd) | Connects everything, synchronizes the reset, reset polarity set by a generic |

## Command protocol

115200 baud, 8N1. A command ends with CR, LF or CRLF.

| Send | Reply | Effect |
|---|---|---|
| `S0` … `S180` (`s` also works) | `OK` | Servo moves to that angle |
| `S200`, `S`, `S9a`, `S1234`, `X12` | `ERR` | Angle unchanged |
| empty line | – | Ignored |

Wait for the reply before sending the next command. A reply can be longer than the command, so a long burst without pauses fills the 16-byte FIFO. If that happens, or if a byte arrives with a bad stop bit, the buffered input is discarded and the reply is `ERR`. A damaged `S180` therefore cannot move the servo to 18° or 10°. One `ERR` can stand for several lost commands.

![Pulse widths](docs/wave_pwm_widths.png)

## Verification

The testbenches check results themselves with assertions, so a bug makes CI fail instead of hiding in a waveform.

| Testbench | Checks |
|---|---|
| [`tb_uart_rx`](tb/tb_uart_rx.vhd) | Back-to-back bytes incl. `0x00`, `0xFF`, `0x55`, `0xAA`; framing error on a bad stop bit |
| [`tb_uart_tx`](tb/tb_uart_tx.vhd) | Serial line decoded independently and compared byte by byte; `busy` handshake; idle level |
| [`tb_byte_fifo`](tb/tb_byte_fifo.vhd) | Order preserved, full/empty flags, overflow, read and write in the same cycle while full |
| [`tb_servo_pwm`](tb/tb_servo_pwm.vhd) | Pulse width for 0°, 1°, 45°, 90°, 180°; clamping of 200°; 20 ms period; reset default |
| [`tb_servo_uart_top`](tb/tb_servo_uart_top.vhd) | End to end like a terminal: sends commands, checks every reply and measures the servo pulse, incl. all error cases, two commands back to back, a framing error inside a command, FIFO overflow and a wider servo range |

The tests were checked by injecting bugs on purpose (wrong bit order in TX and RX, wrong range check, off-by-one pulse width, missing receive buffer, ignored overflow and framing errors); each one made a testbench fail.

## Run it

Needs [GHDL](https://github.com/ghdl/ghdl) and `make` (`sudo apt install ghdl make`).

```bash
make -C sim test                        # run all testbenches
make -C sim wave TB=tb_servo_uart_top   # waveform -> sim/build/tb_servo_uart_top.ghw
```

Open the `.ghw` file in GTKWave, or drag it into [Surfer](https://app.surfer-project.org) in the browser. Every CI run also uploads it as an artifact.

The figures and the online waveform are generated from the simulation:

```bash
make -C sim vcd
python3 tools/plot_waveforms.py sim/build/top.vcd docs/
python3 tools/compact_vcd.py sim/build/top.vcd docs/servo_uart_top.vcd
```

## Run it on a board

1. Take a pin file from [`constraints/`](constraints) (Basys 3 and Tang Nano 9K examples) or write one for your board.
2. Set the generics of `servo_uart_top`: `CLK_FREQ` (board clock, a multiple of 1 MHz) and `RST_ACTIVE_LO`.
3. Wire the servo signal to the chosen pin, power the servo from an **external 5 V supply** and connect the grounds. Most hobby servos accept a 3.3 V control signal.
4. Open a terminal at 115200 8N1, for example `screen /dev/ttyUSB1 115200` or PuTTY, and type `S0`, `S90`, `S180`.

5. Calibrate the range. The default pulse is 1.0–2.0 ms, but many hobby servos need about 0.5–2.5 ms for a full 180°. If `S0` and `S180` do not reach the ends, widen `SERVO_MIN_US` and `SERVO_MAX_US` in small steps and stop before the servo hits its mechanical limit.

**Status:** verified in simulation and checked for synthesis with GHDL. Not tested on an FPGA board yet.

## Servo interface board

A 60 × 40 mm two-layer board in [`hardware/`](hardware) that connects the FPGA to a servo. It takes the PWM signal from a Pmod port and powers the servo from an external 5 V supply, so the servo is not powered by the FPGA board. Version 2 adds protection against a 5 V supply connected the wrong way round.

![Servo interface board](hardware/board-3d.png)

| Schematic | Board from above |
|---|---|
| ![Schematic of the servo board](hardware/schematic.png) | ![Servo board from above](hardware/board-top.png) |

| Part of the board | Why |
|---|---|
| 5 V screw terminal, 470 µF + 100 nF | Separate servo supply; the capacitors cover current peaks and fast noise |
| P-channel MOSFET (AO3401A), gate pulled to ground with 10 kΩ | Reverse-polarity protection: it stays off if the supply is connected backwards, and drops far less voltage than a diode |
| 220 Ω in series with the signal | Limits the current at the FPGA pin |
| 10 kΩ pulldown | Holds the servo signal low when the FPGA is not driving it |
| 2 mm trace for 5 V, ground on both layers | Low-resistance path for the servo current |
| Power LED | Shows that the 5 V supply is on |

Designed in KiCad 10: [schematic](hardware/schematic.pdf), [parts list](hardware/bom.csv), [Gerber and drill files](hardware/gerbers). ERC reports no violations. DRC reports no errors, only silkscreen warnings where the Pmod header reaches over the board edge.

**Status:** not manufactured yet. The Pmod header is mounted on the underside so that pin 1 lines up with the host port. Check this against your board's manual before plugging it in.

## Repository layout

```
rtl/          synthesizable VHDL
tb/           testbenches and a UART simulation package
sim/          GHDL Makefile
constraints/  pin files for example boards
hardware/     servo interface board (KiCad 10)
tools/        waveform figure generator, VCD compactor
docs/         figures and the waveform used in this README
```

## Ideas for later

- Several servo channels (`S1:90`)
- Speed-limited moves that ramp to the target angle
- Formal verification of the UART with SymbiYosys

## License

[MIT](LICENSE)
