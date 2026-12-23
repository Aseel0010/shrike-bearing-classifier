"""Linux host: capture one complete benchmark run and report matched timings."""
import re
import sys
import time
from serial import Serial
from serial.tools.list_ports import comports

ports = [p.device for p in comports() if (p.vid,p.pid) == (0x2e8a,0x000a)]
if len(ports) != 1:
    sys.exit(f'Expected one Pico SDK serial port, found {ports}. Close Thonny and check the UF2 was loaded.')
cpu = {}
results = {}
with Serial(ports[0], 115200, timeout=1, exclusive=True) as port:
    deadline = time.monotonic()+90
    while time.monotonic() < deadline:
        line = port.readline().decode(errors='replace').strip()
        if not line:
            continue
        print(line, flush=True)
        if line.startswith('FAIL'):
            sys.exit(1)
        match = re.fullmatch(r'(cpu|fpga) batch (1|16) baud (\d+) total_us (\d+) correct 240', line)
        if match:
            kind, batch, baud, elapsed = match.groups()
            if kind == 'cpu':
                cpu[batch] = int(elapsed)
            else:
                results[baud,batch] = int(elapsed)
        if line == 'BENCH PASS':
            break
    else:
        sys.exit('Capture timed out before BENCH PASS')
if set(cpu) != {'1','16'} or len(results) != 10:
    sys.exit('Incomplete transcript; repeat from MicroPython.')
for (baud,batch), elapsed in results.items():
    print(f'baud={baud} batch={batch} C={cpu[batch]/240:.2f} us/sample '
          f'FPGA={elapsed/240:.2f} us/sample C_time/FPGA_time={cpu[batch]/elapsed:.3f}x')
