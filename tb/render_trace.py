"""Render two event-aligned views of the first inference (simulation time in ns)."""
import sys
from pathlib import Path

lines = Path(sys.argv[1]).read_text().splitlines()
events = [(int(t), bits) for tag, t, bits in
          (line.split() for line in lines if line.startswith('TRACE '))]
names = ['clk', 'CS_n', 'SCK', 'MOSI', 'start', 'busy', 'done', 'valid']
svg = ['<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 850 456" style="background:white;font:14px monospace">']
for panel, (marker, title) in enumerate([('ACCEPT', '16th SCK edge and synchronized start'),
                                         ('VALID', 'Completion and score availability')]):
    center = int(next(line.split()[1] for line in lines if line.startswith(marker+' ')))
    lo, hi = center-160, center+160
    y0 = 24+panel*225
    svg.append(f'<text x="8" y="{y0}">{title} | {lo} to {hi} ns</text>')
    for row, name in enumerate(names):
        base = y0+22+20*row
        def level(bits):
            return base-10*int(bits[row])
        last = level(next(bits for t,bits in reversed(events) if t <= lo))
        path = f'M 90 {last}'
        for t,bits in events:
            if lo < t <= hi and level(bits) != last:
                last = level(bits)
                path += f' H {90+2*(t-lo)} V {last}'
        svg.append(f'<text x="8" y="{base}">{name}</text><path d="{path} H 730" stroke="#225775" fill="none"/>')
    for offset in range(0,321,80):
        svg.append(f'<text x="{75+2*offset}" y="{y0+190}">{lo+offset}</text>')
svg.append('</svg>')
Path(sys.argv[2]).write_text('\n'.join(svg))
