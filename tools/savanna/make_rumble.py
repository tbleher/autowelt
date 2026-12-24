#!/usr/bin/env python3
"""Makes the volcano's rumble (world/savanna/volcano/rumble.wav) from filtered noise."""
import os
import wave

import numpy as np

RATE = 22050
LENGTH = 7.0
rng = np.random.default_rng(3)
t = np.arange(int(RATE * LENGTH)) / RATE


def band(low, high):
    spectrum = np.fft.rfft(rng.normal(size=t.size))
    f = np.fft.rfftfreq(t.size, 1 / RATE)
    spectrum *= np.exp(-np.maximum(low - f, 0) / 8 - np.maximum(f - high, 0) / (0.3 * high))
    out = np.fft.irfft(spectrum, t.size)
    return out / np.abs(out).max()


# Deep rolling, a crackling part that phone speakers can play, and a burst at the start.
rolling = 0.6 + 0.4 * band(0.5, 3)
sound = band(35, 90) * rolling + 0.55 * band(120, 420) * rolling ** 2
sound += 0.8 * band(60, 700) * np.exp(-t * 2.2)
sound *= np.minimum(t / 0.08, 1) * np.clip((LENGTH - t) / 4.5, 0, 1) ** 1.3
sound = np.tanh(sound * 1.4)
sound *= 0.85 / np.abs(sound).max()
path = os.path.join(os.path.dirname(__file__), "..", "..", "world", "savanna", "volcano", "rumble.wav")
with wave.open(path, "wb") as file:
    file.setnchannels(1)
    file.setsampwidth(2)
    file.setframerate(RATE)
    file.writeframes((sound * 32767).astype("<i2").tobytes())
