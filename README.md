# FPGA-Based Wireless Telemetry Frame Synchronizer

**A noise-adaptive FPGA receiver demonstrated through a real-time acoustic data link.**

![Verilog](https://img.shields.io/badge/RTL-Verilog-blue)
![FPGA](https://img.shields.io/badge/FPGA-Intel%20MAX%2010-0071C5)
![Python](https://img.shields.io/badge/Host-Python-3776AB)
![Platform](https://img.shields.io/badge/Board-DE10--Lite-lightgrey)

## Overview

Bursty telemetry systems must recover short packets from a continuously changing noise background. This project implements a hardware frame synchronizer that detects a known preamble, adapts its detection threshold to the incoming noise power, recovers frame boundaries and rejects invalid data before forwarding the payload.

The design was first verified using digital test vectors and bit-exact Python reference models. It was subsequently extended to an acoustic demonstrator using an INMP441 digital microphone, a DE10-Lite FPGA and a browser-based receiver dashboard.

The acoustic link is a proof of concept for the receiver architecture, not an RF radio implementation.

## Highlights

- Barker-11 preamble detection and a 47-tap envelope-matched correlator
- Dynamic noise estimation with dual adaptive thresholds and peak picking
- Resource-conscious serial multiply-accumulate (MAC) architecture
- Manchester decoding, start-byte validation and CRC-8 frame checking
- 16 × 8-bit FIFO for verified payloads
- Real-time I²S microphone acquisition and UART output
- Python/HTML dashboard with live monitoring, capture replay and simulated input
- 12 controlled hardware runs covering 1,200 transmitted packets; 1,127 correctly recovered

## System architecture

```mermaid
flowchart TD
    TX["Python transmitter: WAV + expected payloads"] --> SP["Laptop speaker: 2 kHz OOK"]
    SP --> MIC["INMP441 microphone"]
    MIC --> I2S["I2S receiver"]
    I2S --> FE["Audio front end: DC removal, rectification, filtering, decimation"]
    FE --> CORR["47-tap template correlator"]
    FE --> NOISE["Noise-power estimator"]
    CORR --> DET["Dual adaptive threshold + peak picker"]
    NOISE --> DET
    DET --> FSM["Frame synchronization FSM"]
    FE --> DEC["Manchester decoder"]
    FSM --> DEC
    DEC --> PACK["Payload sampler"]
    PACK --> CHECK["Start byte + CRC-8 validation"]
    CHECK --> FIFO["Payload FIFO"]
    FIFO --> UART["UART packetizer + transmitter"]
    UART --> PC["Python receiver + web dashboard"]
```

## Implementation

### Phase 1 — Digital frame synchronizer

The original receiver detects a bipolar Barker-11 preamble using cross-correlation. A 32-sample noise-power estimate, delayed by 11 samples, excludes the candidate preamble from its noise reference.

```text
R[n]  = Σ x[n-k] × c[k], k = 0…10
C[n]  = R[n]²
NF[n] = (Σ x[n-i]²) / 32, i = 0…31
T[n]  = 128 × NF[n-11]

Detect when C[n] ≥ T[n]
```

The serial MAC design is reused for correlation and squared-power estimation. Candidate frames must pass start-byte and CRC checks before their payload enters the FIFO.

### Phase 2 — Acoustic hardware receiver

The audio front end converts microphone samples into a lower-rate envelope using DC removal, rectification, an 80-sample running sum, scaling and decimation by 20. A 47-tap zero-mean template matches the filtered Barker preamble.

```text
P[n] = (Σ e[n-i]²) >> 5, i = 0…46

Detect when:
C[n] ≥ max(A1 × P[n-47], A2 × P[n], FLOOR)

A1    = 1,476,766
A2    = 138,816
FLOOR = 2^30
```

The delayed power term measures preceding background noise, the current-power term reacts to sudden noise increases, and the floor suppresses detections during silence. Peak picking selects the strongest correlation across the initial hit and the following three envelope ticks.

Manchester decoding compares the first four envelope samples with the last four for each bit. The frame checker rejects incorrect start bytes early and releases payloads only after CRC validation.

## Technical specifications

| Parameter | Value |
| --- | --- |
| FPGA board | Terasic DE10-Lite |
| FPGA device | Intel MAX 10 (10M50DAF484C7G) |
| System clock | 50 MHz |
| Microphone | INMP441 digital I²S |
| Audio sample rate | ~15,943.9 Hz |
| Acoustic carrier | 2 kHz, on-off keying |
| Envelope rate | ~797.2 Hz |
| Preamble | 11 Barker chips |
| Correlator | 47 taps in acoustic mode |
| Chip duration | ~5.018 ms |
| Manchester bit rate | ~99.6 bit/s |
| Frame length | 32 bits, excluding preamble |
| Payload | 2 bytes per frame |
| Packet interval | ~0.976 s including silence |
| UART | 115200 baud, 8N1 (RTL: ~115207 baud) |

## Communication protocol

**Acoustic frame**

```text
[Barker-11 preamble] [0xA5] [Payload 0] [Payload 1] [CRC-8]
       11 chips             32 bits / 64 Manchester chips
```

Manchester mapping: bit 1 = ON/OFF, bit 0 = OFF/ON.
CRC-8 uses polynomial `0x07`, initial value `0x00`, MSB-first, no reflection or final XOR, calculated over the start byte and both payload bytes.

**UART output (7 bytes)**

| Byte | Field | Meaning |
| --- | --- | --- |
| 0 | 0xA7 | UART synchronization marker |
| 1 | ok | Accepted-frame counter |
| 2 | p0 | First payload byte |
| 3 | p1 | Second payload byte |
| 4 | bad_start | Invalid start-byte counter |
| 5 | bad_crc | CRC rejection counter |
| 6 | checksum | XOR of bytes 1–5 |

The UART checksum protects the serial transport independently of the acoustic-frame CRC.

## Repository structure

Suggested organization for this release; preserve existing relative paths in the Quartus project, testbenches and Python tools when arranging files.

```text
fpga-telemetry-frame-synchronizer/
├── rtl/                        # Verilog receiver modules
├── simulation/                 # ModelSim testbenches and golden vectors
├── quartus/                    # Quartus project and pin constraints
├── receiver_dashboard/
│   ├── dashboard_server.py
│   ├── dashboard.html
│   ├── rx_collect.py
│   ├── tx_make_wav.py
│   ├── sim_stream.py
│   ├── check_dashboard.py
│   ├── speech_link.py
│   ├── expected_master.csv
│   ├── tx_packets.wav           # Generated or supplied test audio
│   ├── captures/
│   ├── runs/
│   └── speech_test/
├── screenshots/                # Dashboard screenshots
├── docs/                       # Project report and diagrams
└── README.md
```

### Main RTL modules

| Module | Responsibility |
| --- | --- |
| `audio_top.v` | Board-level integration, reset and LEDs |
| `i2s_rx.v` | Microphone interface and sample acquisition |
| `audio_frontend.v` | Audio-to-envelope conversion |
| `audio_core.v` | Detection and frame-processing orchestration |
| `dsp_top.v` | Reusable serial MAC engine |
| `delay_line.v`, `coeff_bank.v` | Sample history and template storage |
| `mac_controller.v`, `mac_datapath.v` | MAC sequencing and arithmetic |
| `corr_squarer.v` | Converts correlation amplitude into power |
| `dual_threshold.v` | Noise-adaptive detection threshold |
| `peak_pick.v` | Selects the strongest candidate peak |
| `frame_sync_fsm.v` | Search, lock, read and early-abort control |
| `manchester_dec.v` | Converts envelope groups into bits |
| `payload_sampler.v` | Packs decoded bits into bytes |
| `frame_checker.v` | Validates start byte and CRC-8 |
| `payload_fifo.v` | Buffers accepted payload bytes |
| `uart_packetizer.v`, `uart_tx.v` | UART framing and transmission |

## Getting started

### Prerequisites

- Python 3 and pip
- A modern web browser
- Intel Quartus Prime with MAX 10 device support (for FPGA builds)
- ModelSim with Verilog support (for RTL simulation)
- DE10-Lite, INMP441 microphone and a 3.3 V-compatible USB-UART adapter (for live hardware)

The dashboard can be demonstrated without FPGA hardware.

Clone your repository using its GitHub **Code → HTTPS** URL, then open the local project directory. In the folder containing `dashboard_server.py`, install the dashboard dependency:

```bash
python -m pip install pyserial
```

### 1. Run the dashboard without hardware

From the directory containing `dashboard_server.py`, `dashboard.html` and `rx_collect.py`:

```bash
python dashboard_server.py
```

Open **http://localhost:8765**.

1. Select **Live run → Random packet test**.
2. Choose **Simulated stream** as the source.
3. Select `expected_master.csv`.
4. Set a seed, packet-loss percentage and replay speed (e.g. 10×).
5. Click **Start listening**.
6. Observe decoded packets, error counters and success rate.
7. Stop and save the run; use **Compare runs** to review saved results.

To replay a real capture, choose **Replay a byte capture** and select a saved `.bin` file.

Optional server settings:

```bash
python dashboard_server.py --port 9000
python dashboard_server.py --root /path/to/project
```

Stop the server using Ctrl+C. Opening `dashboard.html` directly provides preview mode only; it does not access the serial port or save runs.

### 2. Simulate the RTL

1. Open the supplied ModelSim project or simulation scripts.
2. Compile the RTL dependencies, then the relevant testbench.
3. Keep its `.hex` input and expected-output vectors available at the relative paths used by the testbench.
4. Load the testbench in ModelSim and run the simulation.

For manual compilation, use the following ModelSim console sequence, replacing the filenames and testbench name with the corresponding ones in your checkout:

```tcl
vlib work
# Compile the actual module dependencies and selected testbench:
# vlog <rtl-files> <testbench-file>
# vsim work.<testbench-module>
# run -all
```

Verify the correlation and noise-estimator outputs against the golden data, threshold crossing and lock timing, Manchester decoding, A5/CRC rejection, and FIFO writes for valid frames only. Keep Phase 1 and Phase 2 test configurations separate.

### 3. Build and program the FPGA

1. Open the supplied Quartus `.qpf` project (if provided), or create a MAX 10 project targeting **10M50DAF484C7G**.
2. Add the acoustic receiver RTL and existing constraints. Set `audio_top` as the top-level entity.
3. Confirm the 50 MHz clock constraint and board pin assignments.
4. Run **Processing → Start Compilation**.
5. Connect DE10-Lite over USB and open **Tools → Programmer**.
6. Select the USB-Blaster interface and the generated `.sof` file, enable Program/Configure and start programming.

The compiled configuration is volatile when loaded as a SOF; repeat programming after power cycling as needed.

### 4. Hardware interface

The report documents the following signal assignments. Use the original project constraints as the source of truth and verify the board header orientation and voltage compatibility before connecting peripherals.

| FPGA signal | FPGA pin | Connection |
| --- | --- | --- |
| CLOCK_50 | P11 | Onboard 50 MHz oscillator |
| KEY0 | B8 | Active-low reset button |
| LEDR[3:0] | A8, A9, A10, B10 (in report order) | Onboard status LEDs |
| mic_sck | V10 | INMP441 SCK, GPIO header pin 1 |
| mic_ws | V9 | INMP441 WS, GPIO header pin 3 |
| mic_sd | V8 | INMP441 SD, GPIO header pin 5 |
| uart_tx | V7 | USB-UART RXD, GPIO header pin 7 |
| uart_rx | W6 | USB-UART TXD, GPIO header pin 9 (reserved) |

Use compatible 3.3 V logic, a common ground and the microphone channel selection expected by the I²S receiver. Do not connect 5 V serial signals to the FPGA GPIO. The UART adapter is separate from the board's programming USB connection.

| LED | Event |
| --- | --- |
| LEDR0 | Accepted preamble lock |
| LEDR1 | Accepted frame |
| LEDR2 | Start-byte rejection |
| LEDR3 | CRC rejection |

### 5. Generate or play the transmitter audio

If the supplied `tx_packets.wav` and `expected_master.csv` are available, use that matched pair for reproducible tests.

To generate a fresh transmitter file, run the transmitter script with its documented options:

```bash
python tx_make_wav.py --help
```

Review the script's entry point if it does not provide a help option, then use its supported arguments to produce a WAV and corresponding expected-payload list. Do not independently regenerate the CSV or change timing constants while using an existing WAV.

### 6. Run an end-to-end hardware test

1. Connect the microphone and USB-UART adapter and program the FPGA.
2. Launch the dashboard using the command in Step 1.
3. Select **Live run → Random packet test → COM port**.
4. Choose the adapter's actual serial port (e.g. COM5 on Windows) and set **115200 baud**.
5. Select the expected CSV matching the WAV. Set a run length sufficient for playback and lead-in/out, or choose 0 for manual stop.
6. Reset the FPGA using KEY0, start listening, then play `tx_packets.wav` through the laptop speaker.
7. Allow playback to finish. Stop and save the run using a condition label such as `low_noise_2`.
8. Repeat under different noise conditions while keeping playback volume, distance and payload sequence fixed.

For 100 packets, allow approximately 100 seconds of playback plus logging margin. The recorded experiments lasted about 1.7–1.9 minutes per run.

## Dashboard and verification

The dashboard provides live UART monitoring, matched/sent counts, packet loss, false-lock rate, CRC rejections, checksum errors, packet logs, capture replay, run comparisons and a separate speech test workflow.

The server reuses `parse_stream()`, `match()` and `load_expected()` from `rx_collect.py`. Received payloads are matched in transmission order so missing packets do not disrupt subsequent matches.

Each saved random-packet run produces a CSV, a raw binary capture and run-index metadata. Expected input files are read-only from the dashboard.

Run the dashboard consistency checks from its script directory:

```bash
python check_dashboard.py
```

The project report records 23 passing checks (20 simulated streams and three recorded captures). The current checkout must contain the fixtures required by the script to reproduce those tests.

## Dashboard screenshots

### Live receiver monitoring

![Live receiver dashboard with packet statistics and error counters](screenshots/live-run.png)

### Medium-noise comparison

![Four medium-noise runs with a mean success rate of 99.3%](screenshots/medium-noise.png)

### High-noise comparison

![Earlier four-run high-noise comparison with 90% mean success](screenshots/high-noise.png)

The high-noise screenshot shows an earlier four-run comparison; the final controlled results below include five high-noise runs. The live-run screenshot is illustrative and is not used to establish the final aggregate results.

### Speech transmission and reconstruction

![Speech test dashboard showing packet recovery and reconstructed audio metrics](screenshots/speech-test.png)

The speech demonstration recovered 284 of 313 packets (90.7%) with zero unmatched payloads. The reconstructed audio had an SNR of 11.6 dB and correlation of 0.965 against the quantized reference.

## Experimental results

Results from 12 controlled hardware runs, each transmitting 100 packets:

| Noise condition | Runs | Correct / sent | Success | 95% Wilson interval | False locks/min (mean) |
| --- | ---: | ---: | ---: | ---: | ---: |
| Low | 3 | 297 / 300 | 99.0% | 97.1–99.7% | 0.00 |
| Medium | 4 | 397 / 400 | 99.3% | 97.8–99.7% | 1.69 |
| High | 5 | 433 / 500 | 86.6% | 83.3–89.3% | 9.95 |
| **Overall** | **12** | **1,127 / 1,200** | **93.9%** | — | — |

All 1,127 received packets matched their expected payload in order, and the recorded captures contained no UART XOR errors. This is an observed result, not a guarantee against undetected errors in future runs.

Noise conditions were qualitative; calibrated SPL or SNR was not measured. High noise reduced detection reliability and increased false locks. The early exploratory tests are excluded from this controlled comparison.

## Troubleshooting

| Symptom | Check |
| --- | --- |
| Dashboard cannot open | Server is running; correct port and working directory |
| Serial port unavailable | USB-UART driver, selected port, other serial clients closed |
| No received packets | FPGA programmed, reset released, audio playing, microphone channel and expected timing |
| Many bad_start events | Noise, acoustic level, synchronization and template alignment |
| Many bad_crc events | Acoustic interference and Manchester bit timing |
| Bad-XOR events | UART baud, wiring and logic-level compatibility |
| Low match count despite accepted frames | WAV and expected CSV are from the same generation |
| Testbench cannot open vectors | Simulation working directory and vector paths |

## Limitations and future work

- Improve noise tracking and adaptive sensitivity under sudden or sustained interference.
- Expose threshold parameters as runtime-adjustable registers.
- Add wider counters and explicit end-of-run statistics.
- Improve timing recovery, error correction and throughput.
- Extend the receiver beyond the acoustic demonstrator to other telemetry channels.

## Authors

- Prachi Gulmire
- Mrunmyee Saigan
- Khushi Chavan
- Arpita Kotnis

## License

No open-source license is specified here. Confirm the team's and institution's permissions before publishing or licensing the source, report, photographs or test recordings.
