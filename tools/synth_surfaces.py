"""Create the original mono deck, gravel and parquet Foley for Cosmato (CC0)."""
from pathlib import Path
import numpy as np
from synth_cosmato_revision import SR, add, band, footstep, samples, shape, time, write


def surface(name, variant):
    # The boot remains recognisable on all floors. Keep the texture up front
    # and short so the room never sounds like it has a second set of feet.
    seed = {"gravel": 1713, "deck": 9341, "wood": 1948}[name]
    rng = np.random.default_rng(seed + variant)
    boot = footstep("walk", variant)
    boot = boot / max(abs(boot))
    n = len(boot)
    colour = np.zeros(n)
    t = time(n)
    if name == "gravel":
        for _ in range(34):
            d = samples(rng.uniform(0.003, 0.015))
            stone = band(rng, d, 1500, 6200) * np.hanning(d) * rng.uniform(.14, .75)
            add(colour, stone, rng.uniform(.003, .115))
        colour += band(rng, n, 850, 3500) * shape(n, 0.009, 0.057)
    else:
        wood = name == "wood"
        modes = (187, 301, 510, 801) if wood else (456, 879, 1510, 3198)
        tuning = rng.uniform(.97, 1.03)
        for i, freq in enumerate(modes):
            tone = np.sin(t * np.pi * 2 * freq * tuning)
            decay = (.033 if wood else .044) / (1 + i * .52)
            colour += tone * shape(n, .0013, decay) * .78 ** i
        colour += band(rng, n, 1200, 4200) * shape(n, .0007, .011)
    colour /= max(abs(colour))
    return np.tanh(.94 * boot + (.64 if name == "gravel" else .45) * colour)


if __name__ == "__main__":
    out = Path(__file__).resolve().parents[1] / "assets" / "sounds"
    for surface_name in ("gravel", "deck", "wood"):
        for v in range(3):
            write(out, f"sole_{surface_name}_{v}", surface(surface_name, v), .73)
    rng = np.random.default_rng(5157)
    count = samples(.43)
    slide = band(rng, count, 150, 1000) * shape(count, .019, .145)
    slide += band(rng, count, 1150, 3100) * shape(count, .005, .102) * .19
    write(out, "sole_slide", slide, .62)
