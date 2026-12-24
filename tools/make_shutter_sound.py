#!/usr/bin/env python3
"""Makes ui/photo/shutter.wav: the two soft clicks of a camera."""
import wave
from pathlib import Path

import numpy as np

RATE = 32000
rng = np.random.default_rng(2)
t = np.arange(int(RATE * 0.22)) / RATE


def click(at, pitch, loud):
    s = np.maximum(t - at, 0)
    body = np.sin(2 * np.pi * pitch * s) * np.exp(-s * 160)
    snap = np.convolve(rng.normal(size=t.size), np.ones(3) / 3, "same") * np.exp(-s * 330)
    return loud * (0.6 * body + 0.8 * snap) * (t >= at) * np.minimum(s / 0.0008, 1)


sound = click(0.004, 900, 0.8) + click(0.085, 620, 1.0) + click(0.1, 1400, 0.35)
sound *= 0.8 / np.abs(sound).max()
with wave.open(str(Path(__file__).resolve().parent.parent / "ui/photo/shutter.wav"), "wb") as file:
    file.setnchannels(1)
    file.setsampwidth(2)
    file.setframerate(RATE)
    file.writeframes((sound * 32767).astype("<i2").tobytes())
