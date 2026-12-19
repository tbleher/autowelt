#!/usr/bin/env python3
"""Makes world/ball/bounce.wav: the hollow thump of a big rubber ball."""
import math
import random
import struct
import wave
from pathlib import Path

RATE = 44100
LENGTH = 0.45
OUT = Path(__file__).resolve().parent.parent / "world/ball/bounce.wav"

random.seed(1)
samples = []
phase = 0.0
noise = 0.0
for i in range(int(RATE * LENGTH)):
    t = i / RATE
    # The skin gives way: the pitch drops quickly, then the air inside rings.
    phase += 2 * math.pi * (95 + 110 * math.exp(-t * 45)) / RATE
    body = math.sin(phase) * math.exp(-t * 13)
    ring = 0.22 * math.sin(2 * math.pi * 330 * t) * math.exp(-t * 22)
    noise += 0.18 * (random.uniform(-1, 1) - noise)
    slap = 1.1 * noise * math.exp(-t * 90)
    fade = min(t / 0.002, 1.0, (LENGTH - t) / 0.05)
    samples.append((body + ring + slap) * fade)
peak = max(map(abs, samples))
with wave.open(str(OUT), "wb") as f:
    f.setparams((1, 2, RATE, 0, "NONE", ""))
    f.writeframes(b"".join(struct.pack("<h", round(s / peak * 29000)) for s in samples))
