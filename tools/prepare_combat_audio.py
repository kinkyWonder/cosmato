"""Prepare mono game cues from the CC0 recordings listed in CREDITS.md."""

import argparse
from math import gcd
from pathlib import Path

import numpy as np
from scipy.io import wavfile
from scipy.signal import butter, resample_poly, sosfilt


RATE = 44_100


def load(path):
    rate, pcm = wavfile.read(path)
    if np.issubdtype(pcm.dtype, np.integer):
        samples = pcm.astype(np.float64) / (np.iinfo(pcm.dtype).max + 1)
    else:
        samples = pcm.astype(np.float64)
    if samples.ndim == 2:
        samples = samples.mean(axis=1)
    divisor = gcd(rate, RATE)
    samples = resample_poly(samples, RATE // divisor, rate // divisor)
    return sosfilt(butter(2, 32, 'highpass', fs=RATE, output='sos'), samples)


def clip(samples, time, duration):
    start = max(0, round((time - 0.075) * RATE))
    stop = round((time + 0.075) * RATE)
    attack = start + np.argmax(np.abs(samples[start:stop]))
    start = max(0, attack - round(0.018 * RATE))
    return samples[start:start + round(duration * RATE)].copy()


def save(folder, name, samples, peak, tail=0.07):
    samples = samples.copy()
    samples[:88] *= np.linspace(0, 1, 88)
    length = min(len(samples) // 2, round(tail * RATE))
    samples[-length:] *= np.linspace(1, 0, length) ** 2
    samples *= peak / np.max(np.abs(samples))
    wavfile.write(folder / f'{name}.wav', RATE, np.round(samples * 32767).astype(np.int16))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('library', type=Path, help='extracted Prepared SFX Library directory')
    parser.add_argument('blast', type=Path)
    parser.add_argument('reload', type=Path)
    parser.add_argument('output', type=Path)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    close = load(args.library / '1911' / 'A_42P.wav')
    far = load(args.library / '1911' / 'A_34P.wav')
    automatic = load(args.library / 'AK-47' / 'C_28P.wav')
    automatic_far = load(args.library / 'AR-15' / 'D_24P.wav')
    for index, time in enumerate((0.94, 5.0)):
        save(args.output, f'gunshot_{index}', clip(close, time, 0.43), 0.76)
    save(args.output, 'gunshot_2', clip(far, 1.54, 0.66), 0.65)
    save(args.output, 'gunshot_far', clip(far, 6.66, 0.78), 0.65)
    for index, time in enumerate((0.61, 3.26, 6.02, 9.15)):
        save(args.output, f'automatic_{index}', clip(automatic, time, 0.30), 0.68)
    save(args.output, 'automatic_far', clip(automatic_far, 0.55, 0.52), 0.64)

    blast = load(args.blast)
    impact = blast[round(1.48 * RATE):round(3.52 * RATE)]
    save(args.output, 'explosion', impact, 0.85, 0.24)
    diffuse = sosfilt(butter(2, 1000, 'lowpass', fs=RATE, output='sos'), impact)
    save(args.output, 'blast_echo', diffuse[round(0.26 * RATE):], 0.62, 0.24)

    reload = load(args.reload)
    save(args.output, 'mag_eject', clip(reload, 0.11, 0.31), 0.62)
    save(args.output, 'mag_insert', clip(reload, 0.69, 0.29), 0.62)
    save(args.output, 'slide_rack', clip(reload, 1.19, 0.35), 0.62)


if __name__ == '__main__':
    main()
