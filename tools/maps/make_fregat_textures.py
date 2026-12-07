#!/usr/bin/env python3
"""Tileable procedural textures for the Fregat map (albedo + normal), 512 px = 2 m."""
import numpy as np
from PIL import Image, ImageFilter
from pathlib import Path

OUT = Path(__file__).resolve().parents[2] / "game/maps/fregat/textures"
N = 512
rng = np.random.default_rng(11)


def noise(scale, octaves=4):
    acc = np.zeros((N, N))
    amp = 1.0
    total = 0.0
    for o in range(octaves):
        cells = scale * 2 ** o
        g = rng.random((cells, cells))
        img = Image.fromarray((g * 255).astype(np.uint8)).resize((N, N), Image.BICUBIC)
        # make tileable by wrapping the small grid before resize
        g2 = np.pad(g, ((0, 1), (0, 1)), mode="wrap")
        img = Image.fromarray((g2 * 255).astype(np.uint8)).resize((N + N // cells, N + N // cells), Image.BICUBIC)
        arr = np.asarray(img, float)[:N, :N] / 255.0
        acc += arr * amp
        total += amp
        amp *= 0.5
    return acc / total


def seams(h, lines_x, lines_y, width=3):
    yy, xx = np.mgrid[0:N, 0:N]
    for x in lines_x:
        d = np.minimum(np.abs(xx - x), N - np.abs(xx - x))
        h = np.minimum(h, np.clip(d / width, 0, 1) * 0.6 + 0.4)
    for y in lines_y:
        d = np.minimum(np.abs(yy - y), N - np.abs(yy - y))
        h = np.minimum(h, np.clip(d / width, 0, 1) * 0.6 + 0.4)
    return h


def normal_from_height(h, strength):
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * strength
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * strength
    n = np.dstack([-dx, dy, np.ones_like(h)])
    n /= np.linalg.norm(n, axis=2, keepdims=True)
    return Image.fromarray(((n * 0.5 + 0.5) * 255).astype(np.uint8), "RGB")


def save(name, albedo, height, strength=2.5):
    a = np.clip(albedo, 0, 1)
    Image.fromarray((a * 255).astype(np.uint8), "L").convert("RGB").save(OUT / f"{name}_albedo.png")
    normal_from_height(height, strength).save(OUT / f"{name}_normal.png")


def bolts(h, points, r=4):
    yy, xx = np.mgrid[0:N, 0:N]
    for (px, py) in points:
        d = np.sqrt(((xx - px + N / 2) % N - N / 2) ** 2 + ((yy - py + N / 2) % N - N / 2) ** 2)
        h = np.where(d < r, 1.0 + 0.15 * (1 - d / r), h)
    return h


OUT.mkdir(parents=True, exist_ok=True)
n1 = noise(4)
n2 = noise(16, 3)

# hull panels: two staggered rows of large plates per tile, a fine groove in each plate
h = np.ones((N, N))
yy, xx = np.mgrid[0:N, 0:N]
h = seams(h, [], [0, 256], 2)
for i, y in enumerate((0, 256)):
    x = 0 if i == 0 else 256
    band = (yy >= y) & (yy < y + 256)
    d = np.minimum(np.abs(xx - x), N - np.abs(xx - x))
    h = np.where(band, np.minimum(h, np.clip(d / 2, 0, 1) * 0.6 + 0.4), h)
    g = np.abs(yy - (y + 200))
    h = np.where(band & (g < 2), np.minimum(h, 0.85), h)
plate = np.zeros((N, N))
for i, y in enumerate((0, 256)):
    for j in range(2):
        x0 = (j * 256 + (0 if i == 0 else 256)) % N
        m = (yy >= y) & (yy < y + 256) & (((xx - x0) % N) < 256)
        plate[m] = rng.uniform(-0.03, 0.03)
alb = 0.92 + plate * 0.6 + (n1 - 0.5) * 0.05 + (n2 - 0.5) * 0.02 - (1 - h) * 0.22
save("hull", alb, h * 0.6 + n2 * 0.02, 3.0)

# floor: 1 m tiles with bolts and wear
h = seams(np.ones((N, N)), [0, 256], [0, 256], 3)
h = bolts(h, [(x, y) for x in (20, 236, 276, 492) for y in (20, 236, 276, 492)], 4)
plate = np.zeros((N, N))
for i in range(2):
    for j in range(2):
        plate[i * 256:(i + 1) * 256, j * 256:(j + 1) * 256] = rng.uniform(-0.04, 0.04)
wear = noise(8) * noise(32, 2)
alb = 0.9 + plate * 0.6 + (n1 - 0.5) * 0.06 + (wear - 0.25) * 0.05 - (1 - np.minimum(h, 1)) * 0.25
save("floor", alb, np.minimum(h, 1.15) * 0.6 + n2 * 0.03, 3.0)

# crate: panel border and cross ribs, 1 m repeat
h = np.ones((N, N)) * 0.8
border = (np.minimum(np.minimum(xx, N - 1 - xx), np.minimum(yy, N - 1 - yy)))
for k in (0, 256):
    b = np.minimum(np.minimum((xx - k) % 256, 255 - (xx - k) % 256), np.minimum(yy % 256, 255 - yy % 256))
    h = np.where(b < 18, 1.0, h)
    h = np.where((b >= 18) & (b < 21), 0.6, h)
alb = 0.92 + (n1 - 0.5) * 0.06 - (1 - h) * 0.15 + (h - 0.8) * 0.15
save("crate", alb, h + n2 * 0.02, 4.0)

# plain metal: subtle brushed noise, for trims, rails and pillars
streak = np.asarray(Image.fromarray((rng.random((N, 8)) * 255).astype(np.uint8)).resize((N, N), Image.BICUBIC), float) / 255
alb = 0.9 + (n1 - 0.5) * 0.10 + (streak - 0.5) * 0.04
save("metal", alb, n2 * 0.3 + streak * 0.05, 1.5)
print("textures in", OUT)

# planet: equirectangular 1024x512, icy blue world with cloud bands
W, H = 1024, 512
yy, xx = np.mgrid[0:H, 0:W]
lat = (yy / H - 0.5) * np.pi
def wnoise(cx, cy, octs):
    acc = np.zeros((H, W)); amp = 1.0; tot = 0.0
    for o in range(octs):
        g = rng.random((cy * 2 ** o, cx * 2 ** o))
        g = np.pad(g, ((0, 1), (0, 1)), mode="wrap")
        img = Image.fromarray((g * 255).astype(np.uint8)).resize((W + W // (cx * 2 ** o), H + H // (cy * 2 ** o)), Image.BICUBIC)
        acc += np.asarray(img, float)[:H, :W] / 255 * amp; tot += amp; amp *= 0.5
    return acc / tot
land = wnoise(8, 4, 5)
clouds = wnoise(16, 6, 4)
ocean = np.dstack([0.16 + 0 * land, 0.30 + 0 * land, 0.55 + 0 * land])
ice = np.dstack([0.78 + 0 * land, 0.84 + 0 * land, 0.92 + 0 * land])
cont = np.dstack([0.38 + 0 * land, 0.46 + 0 * land, 0.52 + 0 * land])
m = np.clip((land - 0.52) * 8, 0, 1)[..., None]
col = ocean * (1 - m) + cont * m
polar = np.clip((np.abs(lat) - 1.0) * 3.0, 0, 1)[..., None]
col = col * (1 - polar) + ice * polar
band = 0.5 + 0.5 * np.sin(lat * 9 + clouds * 6)
cl = np.clip((clouds * 0.7 + band * 0.3 - 0.5) * 3.0, 0, 1)[..., None] * 0.85
col = col * (1 - cl) + np.array([0.92, 0.94, 0.98]) * cl
Image.fromarray((np.clip(col, 0, 1) * 255).astype(np.uint8), "RGB").save(OUT / "planet_albedo.png")
print("planet done")
