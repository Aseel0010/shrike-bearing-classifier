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

### What passed

| Experiment | Observation | Evidence |
|---|---|---|
| Carry investigation, earlier INT8 build | Corrected candidate passed 40/40 diagnostics. Instance 38 changed one carry input and the two images differed in three bits. The physical cause remains open. | [Board output](evidence/carry-trial.png) · [Netlist comparison](evidence/comparison.txt) |
| Frozen precision comparison | Both builds matched their own reference scores on 240/240 recordings. Both classified 144/240 correctly. | [First run](evidence/frozen-test-a.png) · [Second run](evidence/frozen-test-b.png) |
| Phase 14 diagnostic panel | 177/240 correct. Healthy K006 contributed 14 false alarms in 80 recordings. | [Validator](board/validate_features.py) · [Model confusion matrix](model/model.json) |
| Later fault panels | Phase 14 detected 223/240 and 135/238 faults. Both evaluations reused healthy control K006. Generalization varies by specimen. | [First panel](evidence/phase15.csv) · [Second panel](evidence/phase16.csv) |
| Phase 11 implementation | 80 logic RBBs; vendor reports 58% utilization. Typical-corner achievable frequency 57.277 MHz; tool auto constraint 2 ns. Intended core clock 25 MHz. All-corner closure remains unverified. | [Placement](evidence/PNR_PLACER_RESOURCE.log) · [Timing](evidence/PNR_TIMING.log) |

### Reproduce

**RTL** — With Icarus Verilog installed, run from the repository root:

```sh
(cd tb && iverilog -g2012 -s board_regression -o /tmp/shrike-sim ../rtl/*.v board_tb.v && vvp /tmp/shrike-sim)
```

Expected: RAM readback and 480 reference score pairs pass for the included Phase 11 fixture.

**Phase 14 on the board** — In Thonny, select the Shrike MicroPython interpreter. Upload board/p11_fp16.bin and board/p14_vectors.bin to the device root. Open board/validate_features.py on the computer and press F5. The validator verifies both hashes, programs the FPGA, reads back parameter RAM and checks the 240 score pairs. HARDWARE PASS describes agreement with the reference.

**Benchmark** — The [captured MicroPython run](evidence/micropython-benchmark.png) compares the earlier carryfix image against interpreted CPU inference. The [native C benchmark](bench/main.c) uses Phase 14 parameters. Configure the FPGA with p11_fp16.bin, enter the RP2040 bootloader with machine.bootloader(), copy bench/shrike_benchmark_ram.uf2 onto RPI-RP2 with power maintained, close Thonny and run python3 bench/capture.py on Linux with pyserial installed. The program checks both scores before reporting results. A normal power cycle returns to MicroPython. Native timings require a board transcript.

Recorded data originates from the [Paderborn Bearing DataCenter](https://mb.uni-paderborn.de/en/kat/research/bearing-datacenter). The board fixture contains precomputed features and expected scores.
