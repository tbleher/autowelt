"""Creates the siren loops in car/. Needs numpy. Usage: python3 tools/make_sirens.py"""
import pathlib
import wave

import numpy as np

RATE = 32000
CAR = pathlib.Path(__file__).resolve().parent.parent / "car"


def horn(freq, harmonics, falloff):
    """Tone with the given frequency per sample; ends in phase so that it loops."""
    cycles = np.cumsum(freq) / RATE
    cycles *= round(cycles[-1]) / cycles[-1]
    out = np.zeros(len(freq))
    for n in range(1, harmonics + 1):
        audible = np.clip((13000 - freq * n) / 2000, 0, 1)
        out += audible * np.sin(2 * np.pi * n * cycles + n * n * 0.7) / n**falloff
    return out


def two_tone(low, high, seconds, harmonics, falloff):
    """Alternates between two notes, as European fire engines and ambulances do."""
    n = int(RATE * seconds)
    freq = np.concatenate([np.full(n, float(low)), np.full(n, float(high))])
    kernel = np.hanning(int(RATE * 0.012))
    padded = np.concatenate([freq[-len(kernel):], freq, freq[:len(kernel)]])
    freq = np.convolve(padded, kernel / kernel.sum(), "same")[len(kernel):-len(kernel)]
    # Two horns that are slightly out of tune sound fuller than one.
    return horn(freq, harmonics, falloff) + 0.6 * horn(freq * 1.004, harmonics, falloff)


def wail(low, high, seconds, harmonics, falloff):
    """Rises quickly and falls slowly, as American police sirens do."""
    t = np.arange(int(RATE * seconds)) / (RATE * seconds)
    angle = np.where(t < 0.38, t / 0.38, 1 - (t - 0.38) / 0.62) * np.pi / 2
    shape = np.sin(angle) ** 1.3
    return horn(low * (high / low) ** shape, harmonics, falloff)


def save(name, samples):
    data = np.tanh(samples / np.sqrt(np.mean(samples**2)) * 0.45)
    data *= 0.25 / np.sqrt(np.mean(data**2))
    assert np.abs(data).max() < 1
    with wave.open(str(CAR / name), "wb") as file:
        file.setnchannels(1)
        file.setsampwidth(2)
        file.setframerate(RATE)
        file.writeframes((data * 32767).astype("<i2").tobytes())


save("siren_police.wav", wail(620, 1400, 3.6, 7, 1.5))
save("siren_ambulance.wav", two_tone(466, 622, 0.55, 12, 1.2))
save("siren_firetruck.wav", two_tone(370, 493, 0.8, 16, 0.95))
