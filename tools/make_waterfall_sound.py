#!/usr/bin/env python3
"""Makes world/waterfall/waterfall.wav: the steady roar of falling water, as a loop."""
import struct
import wave
from pathlib import Path

import numpy as np

RATE = 44100
LENGTH = 4.0
FADE = 0.5
OUT = Path(__file__).resolve().parent.parent / "world/waterfall/waterfall.wav"

rng = np.random.default_rng(3)
count = int(RATE * (LENGTH + FADE))
white = rng.uniform(-1, 1, count)


def lowpass(signal, cutoff):
    """One-pole low-pass filter."""
    a = np.exp(-2 * np.pi * cutoff / RATE)
    out = np.empty_like(signal)
    level = 0.0
    for i, s in enumerate(signal):
        level = a * level + (1 - a) * s
        out[i] = level
    return out


# Hiss of the spray, the rush of the curtain and the rumble where it lands.
hiss = white - lowpass(white, 2500)
rush = lowpass(white, 1200) - lowpass(white, 250)
rumble = lowpass(rng.uniform(-1, 1, count), 120)
t = np.arange(count) / RATE
# Slow swelling, with periods that fit into the loop.
swell = 1 + 0.12 * np.sin(2 * np.pi * t / 2.0) + 0.08 * np.sin(2 * np.pi * t / 0.8 + 1.0)
sound = (0.25 * hiss / np.abs(hiss).max() + rush / np.abs(rush).max()
         + 0.9 * rumble / np.abs(rumble).max()) * swell

# The end fades into the start, so that the loop has no seam.
loop_len = int(RATE * LENGTH)
fade_len = count - loop_len
ramp = np.linspace(0, 1, fade_len)
loop = sound[:loop_len].copy()
loop[:fade_len] = loop[:fade_len] * ramp + sound[loop_len:] * (1 - ramp)
loop /= np.abs(loop).max()
with wave.open(str(OUT), "wb") as f:
    f.setparams((1, 2, RATE, 0, "NONE", ""))
    f.writeframes(b"".join(struct.pack("<h", round(s * 26000)) for s in loop))
