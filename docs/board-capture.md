# Capture two independent board runs

1. Connect the Shrike-Lite to Thonny using its Shrike MicroPython interpreter. Upload board/p11_fp16.bin and board/p14_vectors.bin to the device root with their original names.
2. Open the **local** board/validate_features.py and press F5. Wait for the prompt. In the Thonny shell enter the following so the transcript includes both device file hashes.
   ```python
   print("p11_fp16.bin", digest("p11_fp16.bin"))
   print("p14_vectors.bin", digest("p14_vectors.bin"))
   ```
3. Select and copy the shell text from the run command through both hashes. Save it on the computer as phase14-board.txt. Include any error lines. The expected passing output contains 240/240 exact score pairs, confusion matrix [66, 14, 49, 111], 177/240 correct labels and HARDWARE PASS.
4. After the successful run, keep USB power connected. From the Thonny shell run `import machine; machine.bootloader()`. Close Thonny. Copy bench/shrike_selfload_v3.uf2 onto the RPI-RP2 USB drive. This SRAM image contains the native benchmark, parameters and vectors. The firmware programs the embedded Phase 11 image before the SPI sweep.
5. From the local repository root in a Linux terminal, run:
   ```bash
   set -o pipefail
   /usr/bin/python3 bench/capture.py 2>&1 | tee "native-benchmark-$(date +%Y%m%d-%H%M%S).txt"
   ```
   The host requires pyserial. Expect the system clock, two CPU rows and ten FPGA rows across five baud settings, BENCH PASS and ten derived comparisons. Each measured row checks both scores on 240 inputs. Keep the full transcript. Compare matching batch sizes; batch 1 measures individual calls. A ratio above one means a shorter FPGA round trip.
6. If image ID or RAM verification fails, retain the output and repeat from step 1. Power-cycle normally when finished to return to MicroPython.
