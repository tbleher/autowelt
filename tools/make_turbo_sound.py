#!/usr/bin/env python3
"""Makes car/turbo.wav: the whoosh of a built object with a turbo."""
import wave
from pathlib import Path

import numpy as np

RATE = 32000
rng = np.random.default_rng(5)
n = int(RATE * 0.75)
t = np.arange(n) / RATE

# Noise through a band that rises and falls, made in short overlapping pieces.
size = 1024
sound = np.zeros(n + size)
window = np.hanning(size)
freq = np.fft.rfftfreq(size, 1 / RATE)
for start in range(0, n, size // 4):
    at = start / n
    middle = 350 + 1500 * np.sin(np.pi * min(at * 1.25, 1.0)) ** 1.5
    band = np.exp(-(np.log((freq + 1) / middle) / 0.45) ** 2)
    piece = np.fft.irfft(np.fft.rfft(rng.normal(size=size) * window) * band, size)
    sound[start:start + size] += piece * window / max(np.sqrt((band ** 2).mean()), 1e-3) * 0.1
sound = sound[:n]
# A rising tone below it gives the push.
sweep = np.sin(2 * np.pi * np.cumsum(110 + 170 * t / t[-1]) / RATE)
sound = sound / np.abs(sound).max() + 0.25 * sweep
sound *= np.minimum(t / 0.05, 1) * np.clip((t[-1] - t) / 0.45, 0, 1) ** 1.5
sound *= 0.75 / np.abs(sound).max()
with wave.open(str(Path(__file__).resolve().parent.parent / "car/turbo.wav"), "wb") as file:
    file.setnchannels(1)
    file.setsampwidth(2)
    file.setframerate(RATE)
    file.writeframes((sound * 32767).astype("<i2").tobytes())
