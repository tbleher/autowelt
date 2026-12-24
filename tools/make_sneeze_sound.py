#!/usr/bin/env python3
"""Makes the little dragon's sneeze (nature/animals/sounds/dragon_sneeze.wav): "ha - haa - tshoo", with
the puff of a flame in it. Its times fit nature/animals/dragon_sneeze.gd.

    python3 tools/make_sneeze_sound.py        then --import
"""
import os
import wave

import numpy as np

RATE = 22050
LENGTH = 1.9
SNEEZE_AT = 1.0
TARGET = os.path.join(os.path.dirname(__file__), "../nature/animals/sounds/dragon_sneeze.wav")

rng = np.random.default_rng(7)
clock = np.arange(int(LENGTH * RATE)) / RATE


def noise(low, high):
    """Noise between two frequencies, with soft edges."""
    spectrum = np.fft.rfft(rng.standard_normal(len(clock)))
    f = np.fft.rfftfreq(len(clock), 1 / RATE)
    spectrum *= 1 / (1 + (low / np.maximum(f, 1)) ** 6) / (1 + (f / high) ** 6)
    sound = np.fft.irfft(spectrum, len(clock))
    return sound / np.abs(sound).max()


def swell(begin, peak, end):
    return np.interp(clock, [begin, peak, end], [0, 1, 0]) ** 1.5


def voice(begin, end, low, high):
    """A small voice gliding from one pitch to another."""
    pitch = np.interp(clock, [begin, end], [low, high]) * (1 + 0.02 * np.sin(TAU * 11 * clock))
    phase = TAU * np.cumsum(pitch) / RATE
    return np.sin(phase) + 0.45 * np.sin(2 * phase) + 0.25 * np.sin(3 * phase)


TAU = 2 * np.pi
sound = np.zeros(len(clock))
# Breathing in twice, the second time longer and higher.
sound += (0.16 * voice(0.02, 0.32, 420, 560) + 0.22 * noise(900, 3500)) * swell(0.02, 0.24, 0.34)
sound += (0.22 * voice(0.42, 0.92, 480, 820) + 0.30 * noise(1100, 4500)) * swell(0.42, 0.84, 0.94)
# The sneeze: a hiss, a falling voice, and the flame below it.
since = np.maximum(clock - SNEEZE_AT, 0)
on = clock >= SNEEZE_AT
sound += on * 0.85 * noise(2200, 8000) * np.exp(-since / 0.07)
sound += on * 0.45 * voice(SNEEZE_AT, SNEEZE_AT + 0.35, 900, 330) * np.exp(-since / 0.11) * np.minimum(since / 0.03, 1)
sound += on * 0.70 * noise(90, 700) * np.minimum(since / 0.04, 1) * np.exp(-since / 0.2)
sound *= np.minimum((LENGTH - clock) / 0.1, 1)
sound *= 0.85 / np.abs(sound).max()
with wave.open(TARGET, "wb") as file:
    file.setnchannels(1)
    file.setsampwidth(2)
    file.setframerate(RATE)
    file.writeframes((sound * 32767).astype("<i2").tobytes())
