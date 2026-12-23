# Bearing fault inference on Shrike-Lite

A four-input neural network classifies recorded bearing vibration on a Renesas ForgeFPGA. The RP2040 owns the SPI bus. The classifier fits by reusing one serial multiply–accumulate unit for all six neurons. This repository contains the deployed Phase 11 hardware and frozen Phase 14 parameters.

### Signal path

```mermaid
flowchart LR
  A["Vibration + shaft speed<br/>4 s recording"] --> B["Host Python<br/>band statistics and envelope spectrum"]
  B --> C["Condition profile<br/>scale and clip four inputs to int8"]
  C --> D["RP2040<br/>four feature writes"]
  D -->|"16-bit mode-0 frames"| E["ForgeFPGA<br/>4 → 4 → 2"]
  E -->|"two signed 32-bit score words"| D
```

Feature extraction runs offline so that the logic budget goes to inference. The coefficient exporter maps weights onto a Q12 grid. The datapath consumes signed 14-bit coefficients and uses a 23-bit accumulator. The build name “FP16” refers to the weight workflow. [Feature extraction](model/features.py) · [Frozen parameters](model/model.json) · [Core RTL](rtl/spi_target.v)

### One neuron on the shared datapath

```mermaid
flowchart TD
  B["BIAS · assemble four RAM bytes"] --> L["LOW / HIGH · fetch one coefficient"]
  L --> M["MAC · shift and accumulate eight multiplier bits"]
  M -->|"another input"| L
  M -->|"four products complete"| S["STORE"]
  S -->|"neurons 0–3"| H["Round and saturate hidden activation"]
  S -->|"neuron 4"| O["Latch first score"]
  H --> B
  O --> B
  S -->|"neuron 5"| F["Latch second score, compare, assert done"]
```

The host writes 0x70 to start and polls 0x80 for valid. It reads the scores at 0x81–0x88 before starting another inference. The target samples CS and MOSI through two registers and detects SCK edges with three. [SPI and compute state machines](rtl/spi_target.v) · [Host transaction](board/validate_features.py)

### SPI timing on the first inference

![Simulation of the synchronized start and completion of one inference](docs/spi.svg)

**VERIFIED in RTL simulation.** These are two 320 ns excerpts of one transaction. On the final rising SCK edge the host finishes sending the frame. The synchronized edge detector then asserts start; the next core clock enters the busy state. At completion the core pulses done and the SPI controller registers valid one clock later. Absolute simulation timestamps show the gap between the excerpts. The testbench supplies a 40 ns core period.

Recreate the figure from the repository root with Icarus Verilog and Python 3:

```bash
(cd tb && iverilog -g2012 -s board_regression -s spi_trace -o /tmp/shrike-observe ../rtl/*.v board_tb.v spi_trace.v && vvp /tmp/shrike-observe +limit=1 > /tmp/shrike.trace)
python3 tb/render_trace.py /tmp/shrike.trace docs/spi.svg
```

### Debugging a score offset on the INT8 board build

**VERIFIED.** A board inference returned 1686 and −1558 where the reference expected 1686 and −1686. Parameter RAM readback passed. Forcing a carry fault in simulation reproduced 17 measured diagnostic cases, including the 128-count offset. Ordinary gate simulation passed. [Simulation transcript](evidence/carry-simulation.log)

**VERIFIED.** At carry instance 38 the control netlist connected both DI[0] and S[0] to net 306. With the carry mux equation `CO = S ? CI : DI`, tying DI to zero preserves the truth table: when S is zero the original DI is already zero; when S is one the mux selects CI. After that change the checker warning for net 306 disappeared and three bitstream bytes each changed by one bit. The candidate passed 40/40 on the board. [Controlled comparison](evidence/comparison.txt) · [Thonny output](evidence/carry-trial.png)

**UNKNOWN.** The bit-level electrical mechanism remains unresolved. A one-primitive reproducer probed across the carry truth table or a vendor decode of those configuration bits would distinguish the proposed fault from other mechanisms.

### What passed

| Experiment | Observation | Evidence |
|---|---|---|
| Carry investigation, earlier INT8 build | Corrected candidate passed 40/40 diagnostics. Instance 38 changed one carry input and the two images differed in three bits. The physical cause remains open. | [Board output](evidence/carry-trial.png) · [Netlist comparison](evidence/comparison.txt) |
| Frozen precision comparison | Both builds matched their own reference scores on 240/240 recordings. Both classified 144/240 correctly. | [First run](evidence/frozen-test-a.png) · [Second run](evidence/frozen-test-b.png) |
| Phase 14 diagnostic panel | Board matched both reference scores and class on 240/240 recordings. 177/240 labels correct (73.75%). Healthy K006 contributed 14 false alarms in 80 recordings. | [Thonny run and SHA-256 hashes](evidence/phase14-board.png) · [Validator](board/validate_features.py) · [Model confusion matrix](model/model.json) |
| Later fault panels | Phase 14 detected 223/240 and 135/238 faults. Both evaluations reused healthy control K006. Generalization varies by specimen. | [First panel](evidence/phase15.csv) · [Second panel](evidence/phase16.csv) |
| Phase 11 implementation | 80 logic RBBs; vendor reports 58% utilization. Typical-corner achievable frequency 57.277 MHz; tool auto constraint 2 ns. Intended core clock 25 MHz. All-corner closure remains unverified. | [Placement](evidence/PNR_PLACER_RESOURCE.log) · [Timing](evidence/PNR_TIMING.log) |

### Reproduce

**RTL** — With Icarus Verilog installed, run from the repository root:

```sh
(cd tb && iverilog -g2012 -s board_regression -o /tmp/shrike-sim ../rtl/*.v board_tb.v && vvp /tmp/shrike-sim)
```

Expected: RAM readback and 480 reference score pairs pass for the included Phase 11 fixture.

**Phase 14 on the board** — In Thonny, select the Shrike MicroPython interpreter. Upload board/p11_fp16.bin and board/p14_vectors.bin to the device root. Open board/validate_features.py on the computer and press F5. The validator verifies both hashes, programs the FPGA, reads back parameter RAM and checks the 240 score pairs. HARDWARE PASS describes agreement with the reference.

### Native C versus FPGA round trip

![Single-call latency versus SPI clock](docs/latency.svg)

**Verified rows, incomplete capture.** At 125 MHz the RP2040 averaged 2.56 µs per native call. The fastest FPGA round trip averaged 225.00 µs at an SDK-reported 1,953,125 Hz, taking 88 times as long (54,001 / 614). Both paths used the same precomputed inputs. Each of the 12 rows checked 240 score pairs. The host timed out before receiving BENCH PASS. [Raw v2 output](evidence/native-benchmark-v2.txt)

The FPGA path includes four input writes, start, polling and eight score reads. Even one poll requires 14 frames × 16 bits, or 114.69 µs on the wire at the fastest setting. The driver also waits around chip select. Grouping 16 sequential calls gave 225.07 µs per FPGA call and 2.40 µs for C. The grouping amortizes timer reads while preserving every SPI transaction. [Timing loop](bench/main.c)

The v3 SRAM image adds a USB flush and keeps the firmware running after the last line. Its completion marker awaits board confirmation. [Earlier MicroPython comparison on carryfix](evidence/micropython-benchmark.png)

Recorded data originates from the [Paderborn Bearing DataCenter](https://mb.uni-paderborn.de/en/kat/research/bearing-datacenter). The board fixture contains precomputed features and expected scores.

[Capture the Phase 14 board and native C benchmark transcripts](docs/board-capture.md)
