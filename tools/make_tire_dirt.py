#!/usr/bin/env python3
"""Synthesises car/tire_dirt.wav: tyres rolling on a muddy dirt road.

Usage: python3 -I tools/make_tire_dirt.py

A seamless 4 s loop (mono, 32 kHz), played by TireSound on all hard ground
with its pitch following the speed. Three layers:
- rumble: low band noise, swelling slowly like a tyre on uneven ground;
- mud: short, soft squelches in the mids;
- pebbles: a few quiet ticks. The old version had 14 hard clicks a second,
  which sounded like crackling gravel and too much for the muddy texture.

All noise is filtered over the whole loop in the frequency domain, so it is
periodic and the seam cannot click. Grains wrap around the end of the loop.
"""
import wave
from pathlib import Path

import numpy as np

RATE = 32000
LENGTH = 4.0  # s
SEED = 7
OUT = Path(__file__).resolve().parent.parent / "car" / "tire_dirt.wav"
RMS = 0.12  # loudness of the old sound, so the mix in TireSound stays the same

RUMBLE_BAND = (90.0, 700.0)  # Hz
RUMBLE_SWELL = 0.3  # depth of the slow level changes (0-1)
MUD_PER_SECOND = 7.0
MUD_LEVEL = 0.9  # relative to the rumble
MUD_BAND = (300.0, 2500.0)  # Hz
PEBBLES_PER_SECOND = 2.5
PEBBLE_LEVEL = 0.3  # relative to the rumble's peak; the old clicks were about 1.0
PEBBLE_BAND = (1500.0, 3500.0)  # Hz


def band_noise(rng, n, low, high, tilt=0.0):
	"""Periodic noise of length n between low and high Hz; tilt < 0 favours lows."""
	spec = rng.normal(size=n // 2 + 1) + 1j * rng.normal(size=n // 2 + 1)
	f = np.fft.rfftfreq(n, 1.0 / RATE)
	# Soft band edges (half an octave) instead of a brick wall.
	shape = 1.0 / (1.0 + (low / np.maximum(f, 1.0)) ** 4) / (1.0 + (f / high) ** 4)
	shape *= np.maximum(f, 1.0) ** tilt
	out = np.fft.irfft(spec * shape, n)
	return out / np.sqrt((out ** 2).mean())


def slow_swell(rng, n, cutoff):
	"""Periodic random level curve around 1, changing below cutoff Hz."""
	curve = band_noise(rng, n, 0.5, cutoff)
	return 1.0 + RUMBLE_SWELL * np.tanh(curve * 0.7)


def add_grains(rng, out, count, length_range, band, level):
	"""Adds count Hann-windowed noise grains at random places, wrapping around."""
	n = len(out)
	for _ in range(count):
		size = int(rng.uniform(*length_range) * RATE)
		grain = band_noise(rng, size, *band) * np.hanning(size)
		grain *= level * rng.uniform(0.4, 1.0)
		start = rng.integers(n)
		idx = (start + np.arange(size)) % n
		out[idx] += grain


def main() -> None:
	rng = np.random.default_rng(SEED)
	n = int(LENGTH * RATE)
	rumble = band_noise(rng, n, *RUMBLE_BAND, tilt=-0.3) * slow_swell(rng, n, 6.0)
	peak = np.abs(rumble).max()
	mud = np.zeros(n)
	add_grains(rng, mud, int(MUD_PER_SECOND * LENGTH), (0.025, 0.07), MUD_BAND, MUD_LEVEL)
	pebbles = np.zeros(n)
	add_grains(rng, pebbles, int(PEBBLES_PER_SECOND * LENGTH), (0.003, 0.006), PEBBLE_BAND,
			PEBBLE_LEVEL * peak)
	out = rumble + mud + pebbles
	out *= RMS / np.sqrt((out ** 2).mean())
	assert np.abs(out).max() < 1.0
	with wave.open(str(OUT), "wb") as w:
		w.setnchannels(1)
		w.setsampwidth(2)
		w.setframerate(RATE)
		w.writeframes((out * 32767).astype("<i2").tobytes())
	print(f"{OUT}: peak {np.abs(out).max():.2f}, rms {np.sqrt((out ** 2).mean()):.3f}")


if __name__ == "__main__":
	main()
