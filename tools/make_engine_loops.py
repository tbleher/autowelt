"""Cuts engine loops at fixed engine speeds from a recording of free revs.

Usage: python3 -I tools/make_engine_loops.py <recording> [--plot <file.png>]

The recording is listed in CREDITS.md (Rover 216 GSi, revved up to 7000 rpm).
Needs ffmpeg, NumPy and SciPy; --plot also needs Matplotlib.

The engine speed is tracked from the firing frequency (4 cylinders: rpm / 30).
Each loop is cut around a moment at the wanted speed, from a rising rev for the
engine pulling ("power") or a falling rev for the engine coasting ("coast"). The
piece is then resampled so that the speed is constant, cut to whole engine
cycles and cross-faded into itself, so it loops without a click.

Writes the loops to car/engine/rover/ and lists them in car/engine/rover.tres
(an EngineSamples resource; the idle loop is the first of the coasting ones).
Loop mode "Forward" is set in their .import files after the first import.
"""
import pathlib
import subprocess
import sys

import numpy as np
import scipy.io.wavfile
import scipy.signal

ROOT = pathlib.Path(__file__).resolve().parent.parent
TARGET = ROOT / "car/engine/rover"
RESOURCE = ROOT / "car/engine/rover.tres"
RATE = 48000
CYLINDERS = 4
HOP = 0.005  # s, between engine speed estimates
LOUDNESS = -16.0  # dB RMS of every loop, as loud as the synthesised ones

# Loops to make: set, wanted engine speed, then whether the speed must rise or
# fall there (None: steady), and which part of the recording to search (s).
LOOPS = (
    # The recording has no clean idle: the slowest steady moments are the turns
    # between small revs, at about 1100 rpm.
    [("idle", 1100, None, (4.0, 9.0))]
    + [("coast", rpm, "fall", (4.0, 21.0)) for rpm in range(1500, 6501, 500)]
    + [("power", rpm, "rise", (10.5, 18.0)) for rpm in range(2000, 6501, 500)]
)
# Length of a loop in engine cycles (2 revolutions each), and of its cross-fade.
LOOP_CYCLES = {"idle": 8, "coast": 10, "power": 6}
FADE_CYCLES = {"idle": 2, "coast": 3, "power": 2}


def read(path):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-ac", "1", "-ar", str(RATE),
                          "-af", "highpass=f=18", "-f", "f32le", "-"], capture_output=True, check=True)
    return np.frombuffer(raw.stdout, dtype=np.float32).astype(np.float64)


def track_firing_frequency(x):
    """Firing frequency (Hz) every HOP seconds; NaN where the engine is too quiet."""
    window = 4096
    hop = int(HOP * RATE)
    pad = 65536
    freqs = np.fft.rfftfreq(pad, 1.0 / RATE)
    starts = range(0, len(x) - window, hop)
    taper = np.hanning(window)
    result = np.full(len(starts), np.nan)
    previous = np.nan
    for i, start in enumerate(starts):
        frame = x[start:start + window]
        if np.sqrt(np.mean(frame ** 2)) < 0.004:
            previous = np.nan
            continue
        spectrum = np.abs(np.fft.rfft(frame * taper, pad))
        # Score each candidate by its first harmonics, to avoid octave errors.
        candidates = np.arange(20.0, 260.0, 0.25)
        score = np.zeros_like(candidates)
        for k in range(1, 5):
            score += np.log(np.interp(candidates * k, freqs, spectrum) + 1e-9) / k
        if not np.isnan(previous):
            # Engine speed changes smoothly: prefer candidates near the last one.
            score -= np.abs(np.log(candidates / previous)) * 6.0
        previous = candidates[np.argmax(score)]
        result[i] = previous
    return result


def smooth(f):
    good = ~np.isnan(f)
    out = f.copy()
    out[good] = scipy.signal.medfilt(f[good], 9)
    return out


def find_moment(f, rpm, direction, span):
    """Index of the best moment at the wanted speed: on a steady slope, as slow as possible."""
    want = rpm / 60.0 * CYLINDERS / 2.0
    t = np.arange(len(f)) * HOP
    slope = np.gradient(f, HOP)
    best, best_score = None, np.inf
    for i in range(2, len(f) - 2):
        if not (span[0] <= t[i] <= span[1]) or np.isnan(f[i - 2:i + 3]).any():
            continue
        if abs(f[i] - want) > want * 0.03:
            continue
        if direction == "rise" and slope[i] < 20.0 or direction == "fall" and slope[i] > -5.0:
            continue
        score = abs(slope[i]) / want + abs(f[i] - want) / want * 20.0
        if score < best_score:
            best, best_score = i, score
    if best is None:
        raise SystemExit(f"No moment found for {rpm} rpm ({direction})")
    return best


def make_loop(x, f, index, rpm, cycles, fade_cycles):
    """Resample around index to a constant speed and loop it with a cross-fade."""
    want = rpm / 60.0 * CYLINDERS / 2.0  # firing frequency
    per_cycle = CYLINDERS  # firings per engine cycle
    needed = (cycles + fade_cycles) * per_cycle  # firings in the piece
    # Firing phase over time, from the tracked frequency.
    t = np.arange(len(f)) * HOP
    good = ~np.isnan(f)
    freq = np.interp(t, t[good], f[good])
    phase = np.concatenate([[0.0], np.cumsum((freq[1:] + freq[:-1]) / 2.0 * HOP)])
    centre = phase[index]
    # Output sample n lies at firing phase centre - needed/2 + n * want / RATE.
    length = int(round(needed / want * RATE))
    out_phase = centre - needed / 2.0 + np.arange(length) * want / RATE
    if out_phase[0] < phase[0] or out_phase[-1] > phase[-1]:
        raise SystemExit(f"Loop at {rpm} rpm runs past the recording")
    source_time = np.interp(out_phase, phase, t)
    piece = np.interp(source_time * RATE, np.arange(len(x)), x)
    # Cross-fade the extra end into the start (equal power), then drop it.
    loop_len = int(round(cycles * per_cycle / want * RATE))
    fade = len(piece) - loop_len
    ramp = np.linspace(0.0, 1.0, fade)
    loop = piece[:loop_len].copy()
    loop[:fade] = loop[:fade] * np.sin(ramp * np.pi / 2) + piece[loop_len:] * np.cos(ramp * np.pi / 2)
    loop -= np.mean(loop)
    loop *= 10 ** (LOUDNESS / 20.0) / np.sqrt(np.mean(loop ** 2))
    return loop, source_time[0], source_time[-1]


def main():
    args = sys.argv[1:]
    if not args:
        raise SystemExit(__doc__)
    x = read(args[0])
    f = smooth(track_firing_frequency(x))
    TARGET.mkdir(parents=True, exist_ok=True)
    pieces = []
    for name, rpm, direction, span in LOOPS:
        index = find_moment(f, rpm, direction, span)
        loop, start, end = make_loop(x, f, index, rpm, LOOP_CYCLES[name], FADE_CYCLES[name])
        if np.max(np.abs(loop)) > 0.98:
            loop *= 0.98 / np.max(np.abs(loop))
        path = TARGET / f"{name}_{rpm}.wav"
        scipy.io.wavfile.write(path, RATE, (loop * 32767).astype(np.int16))
        pieces.append((name, rpm, start, end))
        print(f"{path.name}: {start:6.2f}-{end:6.2f} s, {len(loop) / RATE:.3f} s")
    write_resource(pieces)
    if "--plot" in args:
        plot(x, f, pieces, args[args.index("--plot") + 1])


def write_resource(pieces):
    lines = ['[gd_resource type="Resource" script_class="EngineSamples" format=3]', "",
             '[ext_resource type="Script" path="res://car/engine/engine_samples.gd" id="1"]']
    ids = {}
    for name, rpm, _, _ in pieces:
        ids[(name, rpm)] = str(len(ids) + 2)
        lines.append(f'[ext_resource type="AudioStream" path="res://car/engine/rover/{name}_{rpm}.wav" '
                     f'id="{ids[(name, rpm)]}"]')
    lines += ["", "[resource]", 'script = ExtResource("1")']
    for field, names in (("coast", ("idle", "coast")), ("power", ("power",))):
        chosen = sorted((rpm, ids[(name, rpm)]) for name, rpm, _, _ in pieces if name in names)
        streams = ", ".join(f'ExtResource("{i}")' for _, i in chosen)
        rpms = ", ".join(str(rpm) for rpm, _ in chosen)
        lines.append(f"{field} = Array[AudioStream]([{streams}])")
        lines.append(f"{field}_rpm = PackedFloat32Array({rpms})")
    RESOURCE.write_text("\n".join(lines) + "\n")


def plot(x, f, pieces, path):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    freqs, times, s = scipy.signal.spectrogram(x, RATE, nperseg=8192, noverlap=8192 - 480)
    plt.figure(figsize=(18, 7))
    plt.pcolormesh(times, freqs, 20 * np.log10(s + 1e-12), vmin=-130, vmax=-50, shading="auto")
    plt.plot(np.arange(len(f)) * HOP + 4096 / 2 / RATE, f, "r", lw=0.8)
    colours = {"idle": "white", "coast": "cyan", "power": "orange"}
    for name, rpm, start, end in pieces:
        want = rpm / 30.0
        plt.plot([start, end], [want, want], color=colours[name], lw=3)
    plt.ylim(0, 300)
    plt.savefig(path, dpi=60, bbox_inches="tight")


if __name__ == "__main__":
    main()
