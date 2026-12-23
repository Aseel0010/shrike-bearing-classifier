"""Package the single SRAM load segment of this Cortex-M0+ ELF and verify readback."""
from pathlib import Path
import struct
import sys

def require(test, message):
    if not test:
        raise SystemExit(message)

elf = Path(sys.argv[1]).read_bytes()
dest = Path(sys.argv[2])
require(elf[:7] == b'\x7fELF\x01\x01\x01', 'expected little-endian ELF32')
machine, = struct.unpack_from('<H', elf, 18)
entry, phoff = struct.unpack_from('<II', elf, 24)
stride, count = struct.unpack_from('<HH', elf, 42)
segments = [struct.unpack_from('<8I', elf, phoff + i*stride) for i in range(count)]
loads = [p for p in segments if p[0] == 1]
require(machine == 40 and len(loads) == 1, 'expected one ARM load segment')
_, offset, virt, addr, size, memsize, flags, _ = loads[0]
require(virt == addr == 0x20000000 and entry == addr+1 and flags & 1, 'invalid SRAM entry')
require(0 < size <= memsize <= 264*1024 and offset+size <= len(elf), 'invalid SRAM extent')
data = elf[offset:offset+size]
pages = (size+255)//256
blocks = []
for i in range(pages):
    header = struct.pack('<8I', 0x0a324655,0x9e5d5157,0x2000,addr+i*256,
                         256,i,pages,0xe48bff56)
    blocks.append(header + data[i*256:(i+1)*256].ljust(476,b'\0') + struct.pack('<I',0x0ab16f30))
dest.write_bytes(b''.join(blocks))
packed = dest.read_bytes()
require(len(packed) == 512*pages, 'UF2 length mismatch')
replayed = bytearray()
for i in range(pages):
    block = packed[i*512:(i+1)*512]
    fields = struct.unpack_from('<8I',block)
    require(fields == (0x0a324655,0x9e5d5157,0x2000,0x20000000+i*256,256,i,pages,0xe48bff56)
            and block[-4:] == bytes.fromhex('306fb10a'), 'invalid UF2 block')
    require(fields[3]+256 <= 0x20042000, 'UF2 extends outside SRAM')
    replayed.extend(block[32:288])
require(replayed == data.ljust(pages*256,b'\0'), 'UF2 differs from ELF')
print(f'VERIFIED {pages} RP2040 UF2 blocks in SRAM [0x{addr:08x}, 0x{addr+pages*256:08x}); ELF entry 0x{entry:08x}; payload matches ELF.')
