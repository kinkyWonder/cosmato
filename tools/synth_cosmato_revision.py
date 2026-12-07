"""Generate Cosmato's original stylized game audio. CC0 1.0; no samples."""
from pathlib import Path
import argparse

import numpy as np
from scipy.io import wavfile
from scipy.signal import butter, sosfilt

SR = 44100


def samples(seconds):
    return int(SR * seconds)


def time(length):
    return np.arange(length) / SR


def shape(length, attack, decay):
    t = time(length)
    return (1.0 - np.exp(-t / attack)) * np.exp(-t / decay)


def band(rng, length, low, high, order=3):
    white = rng.standard_normal(length)
    return sosfilt(butter(order, (low, high), btype="bandpass", fs=SR, output="sos"), white)


def add(track, part, delay):
    start = samples(delay)
    count = min(len(part), len(track) - start)
    if count > 0:
        track[start:start + count] += part[:count]


def write(out, name, signal, peak):
    signal -= np.mean(signal)
    fade = min(len(signal), samples(0.010))
    signal[-fade:] *= np.linspace(1.0, 0.0, fade)
    pcm = np.round(signal / max(1e-8, np.max(np.abs(signal))) * peak * 32767.0).astype(np.int16)
    wavfile.write(out / (name + ".wav"), SR, pcm)


def footstep(stance, variant):
    # A dull sole loads first; the soft surface folds and releases around it.
    presets = {
        "walk": (0.194, 0.86, 0.039, 0.60, 0.040),
        "run": (0.159, 1.09, 0.027, 0.54, 0.030),
        "crouch": (0.218, 0.64, 0.045, 0.71, 0.051),
    }
    length, load, roll_at, brush, brush_decay = presets[stance]
    rng = np.random.default_rng(55027 + 91 * tuple(presets).index(stance) + variant)
    n = samples(length)
    impact = 1.55 * band(rng, n, 80, 460) + 0.70 * band(rng, n, 260, 680)
    sole = impact * shape(n, 0.006, 0.029) * load
    roll = band(rng, n, 110, 510) * shape(n, 0.012, 0.027) * 0.62 * load
    add(sole, roll, roll_at + rng.uniform(-0.006, 0.006))
    # Broad noise rather than metal resonance, layered as a squash and whisper.
    crush = (band(rng, n, 210, 890) * 0.83 + band(rng, n, 620, 1500) * 0.24)
    crush *= shape(n, 0.012, brush_decay) * brush
    add(sole, crush, 0.016)
    for _ in range(8):
        grain_n = samples(rng.uniform(0.003, 0.007))
        grain = band(rng, grain_n, 520, 1600) * np.hanning(grain_n)
        add(sole, grain * rng.uniform(0.035, 0.11), rng.uniform(0.025, 0.092))
    return np.tanh(0.9 * sole)


def game_report(name, variant, distant=False):
    # Invented sci-fi action cue: short snap, compact mid-bass body, diffuse tail.
    pistol = name == "gunshot"
    rifle = name == "rifle"
    seed = {"gunshot": 28961, "automatic": 78971, "rifle": 23807}[name]
    rng = np.random.default_rng(seed + variant + 773 * distant)
    n = samples((0.39 if rifle else 0.35) if distant else 0.30 if rifle else 0.26 if pistol else 0.21)
    t = time(n)
    if distant:
        center = 560 if pistol else 470 if rifle else 425
        air = band(rng, n, 125, center) * shape(n, 0.011, 0.049 if not rifle else 0.066) * 4.5
        add(air, band(rng, n, 175, 720) * shape(n, 0.010, 0.044) * 1.3, 0.039)
        return np.tanh(air)
    snap = band(rng, n, 870 if pistol else 630, 3700 if pistol else 3150 if rifle else 2720)
    snap *= shape(n, 0.0007, 0.0040 if pistol else 0.0085 if rifle else 0.0065) * 1.45
    body = band(rng, n, 95 if pistol else 62, 740 if pistol else 515 if rifle else 610)
    body *= shape(n, 0.0019, 0.022 if pistol else 0.032 if rifle else 0.019) * (2.90 if pistol else 4.0)
    # A short, damped descending color differentiates the synthetic cues
    # without placing a long tonal tail on repeated shots.
    center = (175 if pistol else 82 if rifle else 113) + rng.uniform(-12, 12)
    drop = center * np.exp(-t * 44.0) + (54 if pistol else 49)
    color = np.sin(2.0 * np.pi * np.cumsum(drop) / SR) * shape(n, 0.0038, 0.021)
    tail = band(rng, n, 245, 1600) * shape(n, 0.010, 0.039 if rifle else 0.026) * (0.32 if pistol or rifle else 0.15)
    add(body, tail, 0.029 if rifle else 0.026 if pistol else 0.016)
    return np.tanh(1.16 * (snap + body + color * (0.20 if pistol else 0.62 if rifle else 0.52)))


def game_blast(reflected=False):
    rng = np.random.default_rng(62708 + reflected)
    n = samples(0.67 if reflected else 1.28)
    if reflected:
        soft = band(rng, n, 58, 280) * shape(n, 0.015, 0.12) * 2.4
        soft += band(rng, n, 170, 920) * shape(n, 0.022, 0.085) * 0.60
        return np.tanh(soft)
    flash = band(rng, n, 300, 3850) * shape(n, 0.0011, 0.015) * 1.2
    body = band(rng, n, 49, 585) * shape(n, 0.0035, 0.105) * 2.8
    roil = band(rng, n, 38, 246) * shape(n, 0.039, 0.285) * 1.35
    roil *= 0.71 + 0.29 * np.sin(2 * np.pi * time(n) * 12.0)
    dust = band(rng, n, 270, 1920) * shape(n, 0.035, 0.130) * 0.38
    add(body, dust, 0.085)
    for _ in range(13):
        burst_n = samples(rng.uniform(0.012, 0.039))
        burst = band(rng, burst_n, 210, 1350) * shape(burst_n, 0.002, 0.011)
        add(body, burst * rng.uniform(0.04, 0.14), rng.uniform(0.055, 0.43))
    return np.tanh(1.32 * (flash + body + roil))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    args.destination.mkdir(parents=True, exist_ok=True)
    for stance in ("walk", "run", "crouch"):
        for variant in range(4):
            write(args.destination, f"step_{stance}_{variant}", footstep(stance, variant), 0.73)
    for family, count in (("gunshot", 3), ("automatic", 4), ("rifle", 3)):
        for variant in range(count):
            write(args.destination, f"{family}_{variant}", game_report(family, variant), 0.91)
        write(args.destination, f"{family}_far", game_report(family, 0, distant=True), 0.72)
    write(args.destination, "explosion", game_blast(), 0.93)
    write(args.destination, "blast_echo", game_blast(reflected=True), 0.74)


if __name__ == "__main__":
    main()
