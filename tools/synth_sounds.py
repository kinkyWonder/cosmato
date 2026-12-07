# Procedural sound effects for RoomLink. Original work, released CC0.
import numpy as np, os, sys
from scipy.signal import butter, sosfilt
from scipy.io import wavfile
SR = 44100
OUT = sys.argv[1]
os.makedirs(OUT, exist_ok=True)
rng = np.random.default_rng(20261207)

def t(sec): return np.arange(int(sec * SR)) / SR
def noise(sec): return rng.uniform(-1, 1, int(sec * SR))
def lp(x, f, o=2): return sosfilt(butter(o, f, 'low', fs=SR, output='sos'), x)
def hp(x, f, o=2): return sosfilt(butter(o, f, 'high', fs=SR, output='sos'), x)
def bp(x, a, b, o=2): return sosfilt(butter(o, [a, b], 'band', fs=SR, output='sos'), x)
def env(n, attack, decay):
    tt = np.arange(n) / SR
    a = np.clip(tt / max(attack, 1e-5), 0, 1)
    return a * np.exp(-tt / decay)
def pad(x, sec):
    y = np.zeros(int(sec * SR)); y[:min(len(x), len(y))] += x[:len(y)]; return y
def mix(*parts):
    n = max(len(p) for p in parts); y = np.zeros(n)
    for p in parts: y[:len(p)] += p
    return y
def at(x, sec, total):
    y = np.zeros(int(total * SR)); s = int(sec * SR); e = min(len(y), s + len(x)); y[s:e] += x[:e - s]; return y
def save(name, x, peak=0.97):
    x = x - np.mean(x)
    fade = min(len(x), int(0.004 * SR)); x[-fade:] *= np.linspace(1, 0, fade)
    m = np.max(np.abs(x)) or 1.0
    wavfile.write(os.path.join(OUT, name + '.wav'), SR, (x / m * peak * 32767).astype(np.int16))

# Dry rubber sole on rough concrete: non-resonant heel, body weight, and a
# short unpitched scrape. The concrete has no vibrating sheet or long tail.
def concrete_step(kind, seed):
    presets = {
        "walk": (0.157, 1.0, 0.031, 0.28, 0.020, 0.95),
        "run": (0.135, 1.25, 0.023, 0.24, 0.014, 0.81),
        "crouch": (0.185, 0.57, 0.049, 0.43, 0.028, 1.15),
    }
    length, weight, toe_at, grit, press, scrape = presets[kind]
    local = np.random.default_rng(12801 + seed + 37 * tuple(presets).index(kind))
    n = int(length * SR)
    def broad(lo, hi):
        return bp(local.normal(0.0, 1.0, n), lo, hi, 3)

    # Broad bands keep weight audible on phone speakers; no oscillators.
    heel = (broad(95, 490) * 0.95 + broad(310, 1060) * 0.62)
    heel *= env(n, 0.0035, press) * weight
    roll = broad(200, 980) * env(n, 0.012, 0.027 * scrape) * (0.44 + 0.20 * weight)
    toe = broad(260, 1450) * env(n, 0.005, 0.013 * scrape) * 0.52 * weight
    heel += at(roll, 0.008 + local.uniform(0.0, 0.003), length)
    heel += at(toe, toe_at + local.uniform(-0.005, 0.006), length)

    # Irregular sole grains give a short "shff" instead of a bright click.
    grit_at = 0.019 + toe_at * 0.24
    scuff = broad(780, 2820) * env(n, 0.010, 0.025 * scrape) * grit
    particles = np.zeros(n)
    for _ in range(13):
        burst_length = local.uniform(0.0015, 0.0040)
        burst_n = int(burst_length * SR)
        grain = bp(local.normal(0.0, 1.0, burst_n), 1050, 3400)
        grain *= np.hanning(burst_n) * local.uniform(0.08, 0.24)
        delay = grit_at + local.uniform(0.0, 0.038 * scrape)
        particles += at(grain, delay, length)
    curve = np.tanh(0.95 * (heel + at(scuff, grit_at, length) + particles))
    tail = int(0.014 * SR)
    curve[-tail:] *= np.linspace(1.0, 0.0, tail)
    return curve


def write_footsteps():
    for kind in ("walk", "run", "crouch"):
        for i in range(4):
            save("step_%s_%d" % (kind, i), concrete_step(kind, i), 0.84)


if "--footsteps-only" in sys.argv[2:]:
    write_footsteps()
    sys.exit(0)


# --- gunshot: hard crack, chest thump, mechanical slide, short room tail baked lightly
def gunshot(seed):
    L = 0.9; n = int(L * SR); tt = t(L)
    crack = hp(noise(L), 1800, 4) * env(n, 0.0002, 0.0045) * 1.6
    blast = lp(noise(L), 3200, 2) * env(n, 0.0004, 0.028) * 1.1
    f = 150 * np.exp(-tt * 9) + 55
    thump = np.sin(2 * np.pi * np.cumsum(f) / SR) * env(n, 0.0008, 0.07) * 0.95
    mech = bp(noise(L), 2500, 6500) * env(n, 0.0005, 0.006)
    mech = at(mech[:int(0.03 * SR)], 0.045, L) * 0.25
    tail = lp(noise(L), 1400) * env(n, 0.02, 0.18) * 0.22
    x = crack + blast + thump + mech + tail
    return np.tanh(x * 1.8)
for i in range(3): save('gunshot_%d' % i, gunshot(i))

def dry_fire():
    L = 0.12; n = int(L * SR)
    a = hp(noise(L), 3000, 4) * env(n, 0.0002, 0.0025)
    b = at(bp(noise(0.02), 1500, 5000) * env(int(0.02 * SR), 0.0002, 0.003), 0.018, L) * 0.6
    return a + b
save('dry_fire', dry_fire())

# --- explosion: sub boom with pitch drop, broadband blast, crackle and long rumble
def explosion():
    L = 3.2; n = int(L * SR); tt = t(L)
    f = 95 * np.exp(-tt * 3.0) + 28
    sub = np.sin(2 * np.pi * np.cumsum(f) / SR) * env(n, 0.002, 0.55) * 1.2
    blast = lp(noise(L), 5000, 2) * env(n, 0.0006, 0.09) * 1.5
    body = lp(noise(L), 600, 2) * env(n, 0.004, 0.45) * 2.2
    rumble = lp(noise(L), 160, 3) * env(n, 0.05, 0.9) * 3.0
    crackle = np.zeros(n)
    for k in range(70):
        s = int(rng.uniform(0.02, 1.3) ** 1.6 * SR)
        g = rng.uniform(0.1, 0.5) * np.exp(-s / SR * 2.0)
        piece = hp(noise(0.006), 2000) * env(int(0.006 * SR), 0.0001, 0.0015) * g
        crackle[s:s + len(piece)] += piece[:max(0, n - s)]
    x = sub + blast + body + rumble + crackle
    return np.tanh(x * 1.4)
save('explosion', explosion())
def blast_echo():
    L = 2.0; n = int(L * SR)
    x = lp(noise(L), 700, 3) * env(n, 0.02, 0.35) * 1.5 + lp(noise(L), 140, 2) * env(n, 0.05, 0.6) * 2
    return x
save('blast_echo', blast_echo())

# --- tinnitus ring (loopable): two close high tones
L = 2.0; tt = t(L)
save('tinnitus', np.sin(2 * np.pi * 3600 * tt) * 0.7 + np.sin(2 * np.pi * 3650 * tt) * 0.3, 0.6)

write_footsteps()

def land(heavy):
    L = 0.4; n = int(L * SR); tt = t(L)
    thud = lp(noise(L), 400, 3) * env(n, 0.001, 0.06) * 2.0
    tone = np.sin(2 * np.pi * (90 * np.exp(-tt * 12) + 45) * tt) * env(n, 0.001, 0.05)
    gear = bp(noise(L), 1500, 5000) * env(n, 0.003, 0.05) * 0.3
    return thud + tone + gear
save('land', land(True))
def jump():
    L = 0.3; n = int(L * SR)
    push = lp(noise(L), 700) * env(n, 0.002, 0.03)
    cloth = bp(noise(L), 600, 3000) * env(n, 0.04, 0.07) * 0.5
    return push + cloth
save('jump', jump())

# --- weapon handling
def metal_click(f1, f2, dec, L=0.15):
    n = int(L * SR); tt = t(L)
    tick = hp(noise(L), 2500, 4) * env(n, 0.0002, dec)
    ring = (np.sin(2 * np.pi * f1 * tt) + 0.6 * np.sin(2 * np.pi * f2 * tt)) * env(n, 0.0003, dec * 4) * 0.25
    return tick + ring
save('mag_release', mix(metal_click(2400, 3900, 0.003), at(metal_click(1700, 2900, 0.004), 0.02, 0.15) * 0.6))
def mag_out():
    L = 0.35; n = int(L * SR)
    slide = bp(noise(L), 900, 4000) * env(n, 0.03, 0.06) * 0.6
    return mix(metal_click(1500, 2600, 0.004, L) * 0.6, slide)
save('mag_eject', mag_out())
def mag_in():
    L = 0.3; n = int(L * SR)
    slide = at(bp(noise(0.12), 800, 3500) * env(int(0.12 * SR), 0.04, 0.03) * 0.4, 0.0, L)
    clack = at(metal_click(1300, 2100, 0.006, 0.2) * 1.4 + lp(noise(0.2), 600) * env(int(0.2 * SR), 0.0005, 0.015) * 0.8, 0.09, L)
    return slide + clack
save('mag_insert', mag_in())
def slide_rack():
    L = 0.4
    back = metal_click(1900, 3200, 0.004, 0.2)
    rail = at(bp(noise(0.08), 1200, 5000) * env(int(0.08 * SR), 0.01, 0.025) * 0.5, 0.01, 0.4)
    fwd = at(metal_click(1500, 2500, 0.006, 0.2) * 1.3, 0.13, 0.4)
    return pad(back, L) + rail + fwd
save('slide_rack', slide_rack())
def mag_drop():
    L = 0.5; n = int(L * SR)
    a = metal_click(900, 1700, 0.006, L) + lp(noise(L), 500) * env(n, 0.0005, 0.02)
    b = at(metal_click(1100, 1900, 0.004, 0.2) * 0.35, 0.12, L)
    return a + b
save('mag_drop', mag_drop())

def casing(seed):
    L = 0.9; n = int(L * SR); tt = t(L)
    y = np.zeros(n); s = 0.0; g = 1.0
    freqs = rng.uniform(4200, 6800, 3)
    for k in range(4):
        m = int((L - s) * SR)
        if m <= 0: break
        tk = np.arange(m) / SR
        ping = sum(np.sin(2 * np.pi * f * tk + rng.uniform(0, 6)) for f in freqs) * np.exp(-tk / 0.035)
        ping += hp(rng.uniform(-1, 1, m), 4000) * np.exp(-tk / 0.002)
        y[int(s * SR):int(s * SR) + m] += ping * g
        s += rng.uniform(0.07, 0.16) * g + 0.03; g *= 0.45
    return y
for i in range(3): save('casing_%d' % i, casing(i), 0.6)

# --- items
def pickup():
    L = 0.3; n = int(L * SR)
    cloth = bp(noise(L), 500, 3500) * env(n, 0.03, 0.05) * 0.7
    return cloth + at(metal_click(1200, 2100, 0.005, 0.15) * 0.7, 0.1, L)
save('pickup', pickup())
def drop_thud():
    L = 0.35; n = int(L * SR)
    return lp(noise(L), 700) * env(n, 0.0008, 0.03) * 1.4 + metal_click(800, 1500, 0.004, L) * 0.4
save('item_drop', drop_thud())
def whoosh(L=0.35):
    n = int(L * SR); tt = t(L)
    x = noise(L); y = np.zeros(n)
    sos_bank = [butter(2, [400 + 1500 * k / 8, 600 + 1500 * k / 8 + 300], 'band', fs=SR, output='sos') for k in range(8)]
    shape = np.sin(np.pi * np.clip(tt / L, 0, 1)) ** 2
    for k, s in enumerate(sos_bank):
        w = np.exp(-((tt / L - k / 8) ** 2) / 0.02)
        y += sosfilt(s, x) * w
    return y * shape
save('throw', whoosh())
save('fuse', bp(noise(1.0), 2500, 9000) * (0.7 + 0.3 * rng.uniform(0, 1, int(SR))) * 0.6 +
     hp(noise(1.0), 6000) * (rng.uniform(0, 1, int(SR)) > 0.997) * 1.5, 0.45)
def charge_bounce():
    L = 0.3; n = int(L * SR)
    return lp(noise(L), 500) * env(n, 0.0008, 0.025) * 1.2 + bp(noise(L), 700, 2500) * env(n, 0.001, 0.01) * 0.5
save('charge_bounce', charge_bounce())

# --- impacts
def body_hit(seed):
    L = 0.4; n = int(L * SR); tt = t(L)
    thump = np.sin(2 * np.pi * (120 * np.exp(-tt * 20) + 60) * tt) * env(n, 0.0005, 0.04) * 1.2
    smack = bp(noise(L), 400, 2500) * env(n, 0.0003, 0.012) * 1.1
    wet = lp(noise(L), 1200) * env(n, 0.005, 0.05) * 0.4
    return thump + smack + wet
for i in range(2): save('hit_body_%d' % i, body_hit(i))
def wall_hit(seed):
    L = 0.5; n = int(L * SR); tt = t(L)
    crack = hp(noise(L), 2000, 4) * env(n, 0.0002, 0.006) * 1.2
    chip = bp(noise(L), 600, 4000) * env(n, 0.0005, 0.03) * 0.7
    debris = np.zeros(n)
    for k in range(10):
        s = int(rng.uniform(0.03, 0.3) * SR)
        p = hp(noise(0.004), 3000) * env(int(0.004 * SR), 0.0001, 0.001) * rng.uniform(0.05, 0.25)
        debris[s:s + len(p)] += p[:max(0, n - s)]
    whine = np.zeros(n)
    if seed == 1:
        f = 2600 * np.exp(-tt * 2.2) + 900
        whine = np.sin(2 * np.pi * np.cumsum(f) / SR) * env(n, 0.01, 0.12) * 0.22
    return crack + chip + debris + whine
for i in range(2): save('hit_wall_%d' % i, wall_hit(i))

# --- breathing / pain (formant-filtered noise)
def breath(L, rate, strain):
    n = int(L * SR); tt = t(L)
    x = noise(L)
    voiced = bp(x, 400, 1400, 2) * 0.6 + bp(x, 1600, 3200, 2) * 0.35
    cycle = np.sin(np.pi * ((tt * rate) % 1.0)) ** 1.5
    inhale = ((tt * rate) % 2.0) < 1.0
    amp = cycle * np.where(inhale, 0.55, 1.0)
    return voiced * amp * strain
save('breath_heavy', breath(4.0, 1.5, 1.0), 0.5)
def grunt(seed):
    L = 0.45; n = int(L * SR); tt = t(L)
    f0 = 130 + 40 * seed
    pitch = f0 * (1.15 - 0.3 * tt / L)
    ph = 2 * np.pi * np.cumsum(pitch) / SR
    src = sum(np.sin(ph * k) / k for k in range(1, 14))
    src += noise(L) * 0.4
    v = bp(src, 500, 900) * 1.0 + bp(src, 1100, 1700) * 0.6 + bp(src, 2400, 3000) * 0.25
    return v * env(n, 0.015, 0.12)
for i in range(2): save('pain_%d' % i, grunt(i), 0.7)

# --- UI
L = 0.06; n = int(L * SR); tt = t(L)
save('ui_click', (np.sin(2 * np.pi * 1800 * tt) * 0.5 + hp(noise(L), 3000) * 0.5) * env(n, 0.0005, 0.008), 0.5)
print('ok', len(os.listdir(OUT)))
