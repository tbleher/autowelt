"""Cuts the recordings listed in CREDITS.md into single animal calls.

Usage: python3 tools/make_animal_sounds.py <folder with the downloaded files> [names]

With names (such as sheep), only those calls are made.

Needs ffmpeg and NumPy. Calls are found by their loudness or cut at given times,
made equally loud, faded at both ends and saved as mono Ogg Vorbis.
"""
import pathlib
import subprocess
import sys

import numpy as np

TARGET = pathlib.Path(__file__).resolve().parent.parent / "nature/animals/sounds"
RATE = 32000
STEP = RATE // 50
LOUDNESS = -17.0  # dB, of the loudest part
PEAK = 0.85

# Name -> start of the source's file name, then either times in seconds (start,
# end) or a threshold in dB for finding the calls, and the length of the fades.
CALLS = {
    "cow": ("Boerlaedje_vatches", -27.0, 0.06),
    "horse_a": ("Wiehern", [(0.0, 1.7)], 0.05),
    "horse_b": ("Mares_Prefer_the_Voices_of_Highly_Fertile_Stallions_pone.0118468.s002", [(0.6, 2.85)], 0.05),
    "horse_c": ("Mares_Prefer_the_Voices_of_Highly_Fertile_Stallions_pone.0118468.s003", [(0.5, 3.25)], 0.05),
    "donkey": ("157763_felix_blume", [(0.15, 9.4), (3.6, 9.4)], 0.15),
    "dog": ("dog_barking_mono", -50.0, 0.01),
    "wolf": ("Wolf_howls", [(0.0, 7.4), (13.2, 19.8)], 0.8),
    "fox": ("Bellender_Fuchs", -40.0, 0.03),
    "stag": ("Hirsch_roehrt", -41.0, 0.1),
    "sheep": ("Sheep_bleat", [(0.0, 0.5)], 0.03),
    "elephant": ("Elephant_voice", [(0.0, 1.44)], 0.04),
    "bear": ("Yellowstone_sound_library_-_Grizzly_Bears_Roar", [(1.0, 3.3), (2.9, 5.6), (5.4, 8.8)], 0.3),
}


def to_db(samples):
    return 10 * np.log10(np.mean(samples ** 2) + 1e-12)


def read(path):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-ac", "1", "-ar", str(RATE), "-af", "highpass=f=80", "-f", "f32le", "-"], capture_output=True, check=True)
    return np.frombuffer(raw.stdout, np.float32)


def find_calls(samples, threshold):
    """Returns the loud parts; pauses shorter than 0.15 s do not split a call."""
    loud = [i for i in range(len(samples) // STEP) if to_db(samples[i * STEP:(i + 1) * STEP]) > threshold]
    groups = [[loud[0], loud[0]]]
    for i in loud[1:]:
        if i - groups[-1][1] > 8:
            groups.append([i, i])
        groups[-1][1] = i
    return [(max(a * STEP / RATE - 0.05, 0.0), (b + 1) * STEP / RATE + 0.12) for a, b in groups if b - a > 7]


TARGET.mkdir(parents=True, exist_ok=True)
for name, (start, cuts, fade) in CALLS.items():
    if len(sys.argv) > 2 and name not in sys.argv[2:]:
        continue
    source = next(p for p in pathlib.Path(sys.argv[1]).iterdir() if p.name.startswith(start))
    samples = read(source)
    if not isinstance(cuts, list):
        cuts = find_calls(samples, cuts)
    for number, (begin, end) in enumerate(cuts, 1):
        call = samples[int(begin * RATE):int(end * RATE)].copy()
        blocks = [to_db(call[i:i + RATE // 10]) for i in range(0, max(len(call) - RATE // 10, 1), RATE // 20)]
        call *= 10 ** ((LOUDNESS - max(blocks)) / 20)
        # Soft limit, so that single peaks do not decide the volume.
        call = np.tanh(call / PEAK) * PEAK
        length = int(fade * RATE)
        call[:length] *= np.linspace(0, 1, length)
        call[-length:] *= np.linspace(1, 0, length)
        target = TARGET / (name + ("_%d" % number if len(cuts) > 1 else "") + ".ogg")
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(RATE), "-ac", "1", "-i", "-", "-map_metadata", "-1", "-c:a", "libvorbis", "-q:a", "4", target], input=call.astype(np.float32).tobytes(), check=True)
        print("%s %.2f s" % (target.name, end - begin))
