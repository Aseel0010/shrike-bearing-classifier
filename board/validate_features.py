"""Single flash of p11_fp16.bin on a freshly connected Shrike-Lite."""
from machine import Pin, SPI
from time import sleep_ms, sleep_us, ticks_ms, ticks_diff
from binascii import unhexlify, hexlify
import hashlib
import os
import shrike

TRIAL_SHA = "cc8055e37bf34ef70ef34e8db35705b197d1a802c26b6be7c94d9d53cb2c2d4d"
PARAMS = unhexlify("7700c2f9d40451feca2c00005907f6f56afcfe02fc130400d104c410ef0088007591000007ff14f73c13e4f7077300000afae208a8f31af067c0ffffde0542f7340c141024630000")
def digest(name):
    h = hashlib.sha256()
    with open(name, "rb") as f:
        while True:
            block = f.read(512)
            if not block:
                break
            h.update(block)
    return hexlify(h.digest()).decode()


def configure(name):
    global cs, spi
    shrike.flash(name)
    cs = Pin(1, Pin.OUT, value=1)
    reset = Pin(14, Pin.OUT, value=0)
    spi = SPI(0, baudrate=100000, polarity=0, phase=0,
              sck=Pin(2), mosi=Pin(3), miso=Pin(0))
    sleep_ms(10)
    reset.value(1)
    sleep_ms(10)
    if transfer(0x80) != 0:
        raise RuntimeError("Bad reset status on " + name)


def transfer(command, data=0):
    tx = bytes((command, data))
    rx = bytearray(2)
    cs(0)
    try:
        sleep_us(2)
        spi.write_readinto(tx, rx)
        sleep_us(2)
    finally:
        cs(1)
    sleep_us(2)
    return rx[1]


def load(p):
    if len(p) != 72 or transfer(0x80) & 1:
        raise RuntimeError("Bad image length or busy core")
    for addr, value in enumerate(p):
        transfer(addr, value)
    for addr, value in enumerate(p):
        transfer(0x78, addr)
        got = transfer(0x89)
        if got != value:
            print("RAM mismatch at", addr, "expected", value, "got", got)
            raise RuntimeError("Stop before interpreting scores")


def infer(x):
    for i, v in enumerate(x):
        transfer(72+i, v & 255)
    transfer(0x70)
    start = ticks_ms()
    while True:
        status = transfer(0x80)
        if status in (2, 6):
            break
        if ticks_diff(ticks_ms(), start) > 200:
            raise RuntimeError("Missing valid status, last value " + str(status))
    scores = []
    for base in (0x81, 0x85):
        value = sum(transfer(base+i) << (8*i) for i in range(4))
        scores.append(value - (1 << 32) if value & (1 << 31) else value)
    return scores, status >> 2


import struct

def main():
    if digest("p14_vectors.bin") != "d2c23179b677e42ae5ee673be1f53e88a9cbdb8d19e35987ffc03c8c0d5e343f" or digest("p11_fp16.bin") != TRIAL_SHA:
        raise RuntimeError("File hash mismatch. Check both Pico files.")
    configure("p11_fp16.bin")
    if transfer(0x8a) != 0xb1:
        raise RuntimeError("Unexpected FPGA protocol ID")
    load(PARAMS)
    print("RAM verified. Starting 240 samples")
    exact = agree = errors = 0
    cm = [0, 0, 0, 0]
    with open("p14_vectors.bin", "rb") as f:
        for i in range(240):
            row = struct.unpack("<4biiB", f.read(13))
            expected = [row[4], row[5]]
            pred = int(row[5] > row[4])
            scores, chosen = infer(row[:4])
            exact += int(scores == expected)
            agree += int(chosen == pred)
            cm[2*row[6]+chosen] += 1
            if scores != expected or chosen != pred:
                errors += 1
                if errors <= 5:
                    print("Mismatch", i+1, row[:4], scores, chosen, "expected", expected, pred)
            if (i+1) % 80 == 0:
                print(i+1, "of 240, mismatches", errors)
    print("Exact score pairs", exact, "/ 240")
    print("Class agreement", agree, "/ 240")
    print("TN FP FN TP", cm)
    print("Correct labels", cm[0]+cm[3], "/ 240")
    print("HARDWARE PASS" if errors == 0 and cm == [66, 14, 49, 111] else "HARDWARE FAIL")

if __name__ == "__main__":
    main()
