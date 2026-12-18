#!/usr/bin/env python3
"""Synthesises every sound and music track used by the game (all original).

Output:
  assets/audio/sfx/*.wav        short effects and engine loops
  assets/audio/ambience/*.ogg   ambience loops
  assets/audio/music/*.ogg      background music (plus playlist.json)

Requires numpy and ffmpeg (libvorbis). Re-run to regenerate; replace any file
with your own of the same name, or drop new tracks into assets/audio/music/.
"""
import json, os, subprocess, wave
import numpy as np

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "audio")
SR = 22050
MSR = 32000
rng = np.random.default_rng(7)

def write_wav(path, x, sr=SR):
    x = np.clip(x, -1, 1)
    data = (x * 32767).astype(np.int16)
    with wave.open(path, "wb") as w:
        w.setnchannels(1 if data.ndim == 1 else 2)
        w.setsampwidth(2)
        w.setframerate(sr)
        w.writeframes(data.tobytes() if data.ndim == 1 else data.reshape(-1).tobytes())

def write_ogg(path, x, sr, q=4):
    tmp = path + ".tmp.wav"
    write_wav(tmp, x, sr)
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", tmp, "-c:a", "libvorbis", "-q:a", str(q), path], check=True)
    os.remove(tmp)

def norm(x, peak=0.9):
    m = np.max(np.abs(x)) + 1e-9
    return x / m * peak

def lowpass(x, cutoff, sr):
    X = np.fft.rfft(x, axis=0)
    f = np.fft.rfftfreq(x.shape[0], 1 / sr)
    resp = 1 / np.sqrt(1 + (f / cutoff) ** 4)
    if X.ndim == 2:
        resp = resp[:, None]
    return np.fft.irfft(X * resp, n=x.shape[0], axis=0)

def highpass(x, cutoff, sr):
    X = np.fft.rfft(x, axis=0)
    f = np.fft.rfftfreq(x.shape[0], 1 / sr)
    resp = 1 - 1 / np.sqrt(1 + (f / cutoff) ** 4)
    if X.ndim == 2:
        resp = resp[:, None]
    return np.fft.irfft(X * resp, n=x.shape[0], axis=0)

def bandpass(x, lo, hi, sr):
    return highpass(lowpass(x, hi, sr), lo, sr)

def reverb(x, sr, seconds=2.2, mix=0.3, seed=1):
    r = np.random.default_rng(seed)
    n = int(sr * seconds)
    t = np.arange(n) / sr
    ir = r.standard_normal(n) * np.exp(-t * 6.9 / seconds)
    ir = lowpass(ir, 5000, sr)
    ir[0] = 0
    ir /= np.sqrt(np.sum(ir ** 2)) + 1e-9
    def conv(sig):
        L = len(sig) + n
        size = 1 << (L - 1).bit_length()
        y = np.fft.irfft(np.fft.rfft(sig, size) * np.fft.rfft(ir, size), size)[:len(sig)]
        return y
    if x.ndim == 1:
        return x * (1 - mix) + conv(x) * mix
    return np.stack([x[:, c] * (1 - mix) + conv(x[:, c]) * mix for c in range(x.shape[1])], axis=1)

def env_adsr(n, sr, a=0.01, d=0.1, s=0.7, r=0.2):
    e = np.ones(n) * s
    na, nd, nr = int(a * sr), int(d * sr), int(r * sr)
    na = max(na, 1)
    e[:na] = np.linspace(0, 1, na)
    if na + nd < n:
        e[na:na + nd] = np.linspace(1, s, nd)
    if nr < n:
        e[-nr:] *= np.linspace(1, 0, nr)
    return e

def midi(n):
    return 440.0 * 2 ** ((n - 69) / 12)

# ------------------------------------------------------------------ SFX
def engine_loop(kind):
    """Seamless loop at a base firing frequency; game pitch-shifts by RPM."""
    base = {"small": 50.0, "medium": 45.0, "diesel": 36.0, "sport": 60.0}[kind]
    cycles = int(base * 2.0)
    n = int(round(cycles / base * SR))
    t = np.arange(n) / SR
    f = cycles / (n / SR)
    x = np.zeros(n)
    harm = {"small": [1, .5, .35, .25, .12, .08], "medium": [1, .6, .4, .3, .2, .1, .05],
            "diesel": [1, .8, .7, .5, .45, .35, .3, .2], "sport": [1, .7, .55, .5, .4, .35, .3, .25, .2]}[kind]
    for i, a in enumerate(harm):
        ph = rng.uniform(0, 2 * np.pi)
        x += a * np.sin(2 * np.pi * f * (i + 1) * t + ph)
    # half-order component (uneven firing) for character
    x += 0.25 * np.sin(2 * np.pi * f * 0.5 * t)
    # combustion noise synced to firing
    pulse = (np.sin(2 * np.pi * f * t) > 0.6).astype(float)
    noise = rng.standard_normal(n)
    noise = bandpass(noise, 200, 3000 if kind != "diesel" else 5000, SR)
    x += noise * pulse * (0.35 if kind == "diesel" else 0.18)
    x = np.tanh(x * (1.6 if kind in ("sport", "diesel") else 1.2))
    x = lowpass(x, 2600 if kind != "sport" else 4200, SR)
    # crossfade ends for a seamless loop
    fade = int(0.01 * SR)
    x[:fade] = x[:fade] * np.linspace(0, 1, fade) + x[-fade:] * np.linspace(1, 0, fade)
    return norm(x, 0.8)

def noise_loop(seconds, lo, hi, amp_mod=0.0, seed=0, sr=SR):
    r = np.random.default_rng(seed)
    n = int(seconds * sr)
    x = bandpass(r.standard_normal(n), lo, hi, sr)
    if amp_mod > 0:
        m = lowpass(r.standard_normal(n), 1.5, sr)
        m = m / (np.max(np.abs(m)) + 1e-9)
        x *= 1 + amp_mod * m
    fade = int(0.25 * sr)
    x[:fade] = x[:fade] * np.linspace(0, 1, fade) + x[-fade:] * np.linspace(1, 0, fade)
    x = x[:-fade]
    return norm(x, 0.7)

def rain(heavy, seconds=8.0):
    n = int(seconds * SR)
    base = noise_loop(seconds + 0.25, 400 if heavy else 900, 9000, 0.25, seed=3 if heavy else 4)
    base = base[:n] if len(base) >= n else np.pad(base, (0, n - len(base)))
    drops = np.zeros(n)
    count = 1800 if heavy else 500
    for _ in range(count):
        p = rng.integers(0, n - 300)
        l = rng.integers(40, 220)
        drops[p:p + l] += rng.uniform(0.1, 0.6) * np.exp(-np.arange(l) / (l / 5)) * rng.standard_normal(l)
    drops = highpass(drops, 1500, SR)
    x = base * (0.8 if heavy else 0.5) + drops * 0.6
    return norm(x, 0.7)

def thunder(seed):
    r = np.random.default_rng(seed)
    n = int(6 * SR)
    t = np.arange(n) / SR
    x = lowpass(r.standard_normal(n), 300, SR)
    env = np.exp(-t * 0.8) * (1 + 0.6 * np.sin(2 * np.pi * 0.7 * t + r.uniform(0, 6)))
    crack = np.zeros(n)
    crack[:int(0.4 * SR)] = highpass(r.standard_normal(int(0.4 * SR)), 800, SR) * np.exp(-np.arange(int(0.4 * SR)) / (0.08 * SR))
    env[:int(0.05 * SR)] *= np.linspace(0, 1, int(0.05 * SR))
    x = x * env + crack * 0.5
    return norm(reverb(x, SR, 3.0, 0.4), 0.9)

def horn():
    n = int(0.6 * SR)
    t = np.arange(n) / SR
    x = np.zeros(n)
    for f in (415.0, 523.0):
        x += np.sign(np.sin(2 * np.pi * f * t)) * 0.4 + np.sin(2 * np.pi * f * 2 * t) * 0.2
    x = lowpass(x, 2500, SR)
    return norm(x, 0.8)

def skid():
    n = int(2.0 * SR)
    t = np.arange(n) / SR
    x = bandpass(rng.standard_normal(n), 600, 2400, SR)
    x += 0.3 * np.sin(2 * np.pi * 900 * t + 3 * np.sin(2 * np.pi * 7 * t))
    fade = int(0.05 * SR)
    x[:fade] = x[:fade] * np.linspace(0, 1, fade) + x[-fade:] * np.linspace(1, 0, fade)
    return norm(x, 0.7)

def impact(seed, big):
    r = np.random.default_rng(seed)
    n = int((1.2 if big else 0.5) * SR)
    t = np.arange(n) / SR
    x = lowpass(r.standard_normal(n), 900 if big else 1800, SR) * np.exp(-t * (5 if big else 12))
    x += 0.5 * np.sin(2 * np.pi * 70 * t) * np.exp(-t * 8)
    clank = sum(np.sin(2 * np.pi * f * t) * np.exp(-t * d) for f, d in ((1240, 9), (1730, 11), (2610, 14)))
    return norm(x + clank * 0.08, 0.9)

def tick(hi=True):
    n = int(0.05 * SR)
    t = np.arange(n) / SR
    x = np.sin(2 * np.pi * (1800 if hi else 1300) * t) * np.exp(-t * 120)
    return norm(x, 0.6)

def chime():
    n = int(1.4 * SR)
    t = np.arange(n) / SR
    x = np.zeros(n)
    for i, f in enumerate((midi(76), midi(79), midi(84))):
        st = int(i * 0.09 * SR)
        x[st:] += np.sin(2 * np.pi * f * t[:n - st]) * np.exp(-t[:n - st] * 3.5) * 0.5
    return norm(reverb(x, SR, 1.5, 0.3), 0.7)

def click():
    n = int(0.03 * SR)
    t = np.arange(n) / SR
    return norm(np.sin(2 * np.pi * 2400 * t) * np.exp(-t * 200), 0.4)

def siren(kind):
    n = int(4.0 * SR)
    t = np.arange(n) / SR
    if kind == "ambulance":
        f = np.where((t % 1.0) < 0.5, 960, 770).astype(float)
    else:
        f = 700 + 500 * (0.5 + 0.5 * np.sin(2 * np.pi * 0.5 * t))
    ph = 2 * np.pi * np.cumsum(f) / SR
    x = np.sin(ph) + 0.3 * np.sin(2 * ph)
    return norm(lowpass(x, 3000, SR), 0.6)

def toll_beep():
    n = int(0.35 * SR)
    t = np.arange(n) / SR
    x = np.sin(2 * np.pi * 1568 * t) * (t < 0.12) + np.sin(2 * np.pi * 2093 * t) * (t > 0.16) * (t < 0.3)
    return norm(x * 0.6, 0.6)

# ------------------------------------------------------------------ ambience
def birds(seconds=20.0):
    n = int(seconds * SR)
    x = noise_loop(seconds + 0.25, 200, 2000, 0.4, seed=11)[:n] * 0.15
    t = np.arange(n) / SR
    for _ in range(70):
        st = rng.integers(0, n - SR)
        dur = rng.uniform(0.08, 0.3)
        m = int(dur * SR)
        tt = np.arange(m) / SR
        f0 = rng.uniform(2200, 4800)
        sweep = f0 * (1 + rng.uniform(-0.3, 0.3) * tt / dur)
        chirp = np.sin(2 * np.pi * np.cumsum(sweep) / SR) * np.sin(np.pi * tt / dur) ** 2
        reps = rng.integers(1, 4)
        for k in range(reps):
            o = st + int(k * dur * 1.3 * SR)
            if o + m < n:
                x[o:o + m] += chirp * rng.uniform(0.2, 0.5)
    return norm(reverb(x, SR, 1.2, 0.25), 0.6)

def crickets(seconds=16.0):
    n = int(seconds * SR)
    t = np.arange(n) / SR
    x = noise_loop(seconds + 0.25, 100, 1500, 0.3, seed=12)[:n] * 0.08
    for k in range(6):
        f = rng.uniform(4200, 6200)
        rate = rng.uniform(12, 22)
        gate = (np.sin(2 * np.pi * rate * t + rng.uniform(0, 6)) > 0.2).astype(float)
        slow = (np.sin(2 * np.pi * rng.uniform(0.1, 0.4) * t + k) > -0.3).astype(float)
        x += np.sin(2 * np.pi * f * t) * gate * slow * 0.12
    # frogs (kodok) in the paddies
    for _ in range(40):
        st = rng.integers(0, n - SR)
        m = int(0.12 * SR)
        tt = np.arange(m) / SR
        x[st:st + m] += np.sin(2 * np.pi * rng.uniform(300, 520) * tt) * np.sign(np.sin(2 * np.pi * 40 * tt)) * np.exp(-tt * 18) * 0.3
    return norm(x, 0.6)

def city(seconds=16.0):
    n = int(seconds * SR)
    x = noise_loop(seconds + 0.25, 60, 1200, 0.5, seed=13)[:n] * 0.6
    t = np.arange(n) / SR
    # distant motorbikes passing
    for _ in range(14):
        st = rng.integers(0, n - 4 * SR)
        m = int(rng.uniform(2.0, 4.0) * SR)
        tt = np.arange(m) / SR
        f = rng.uniform(90, 140) * (1 + 0.15 * tt / tt[-1])
        bike = np.sin(2 * np.pi * np.cumsum(f) / SR) + 0.5 * np.sign(np.sin(2 * np.pi * np.cumsum(f * 2) / SR))
        x[st:st + m] += lowpass(bike, 1500, SR) * np.sin(np.pi * tt / tt[-1]) ** 2 * 0.15
    # occasional distant horns (tin-tin!)
    for _ in range(5):
        st = rng.integers(0, n - SR)
        m = int(0.25 * SR)
        tt = np.arange(m) / SR
        x[st:st + m] += np.sign(np.sin(2 * np.pi * 440 * tt)) * 0.05 * np.exp(-tt * 3)
    return norm(lowpass(x, 3000, SR), 0.6)

# ------------------------------------------------------------------ music
def ep_note(f, dur, sr, vel=0.6):
    n = int(dur * sr)
    t = np.arange(n) / sr
    mod = np.sin(2 * np.pi * f * 1.0 * t) * 1.8 * np.exp(-t * 3)
    x = np.sin(2 * np.pi * f * t + mod) * np.exp(-t * 1.6) + 0.25 * np.sin(2 * np.pi * f * 2 * t) * np.exp(-t * 4)
    x *= env_adsr(n, sr, 0.004, 0.2, 0.6, 0.15)
    return x * vel

def pad_note(f, dur, sr, bright=1500):
    n = int(dur * sr)
    t = np.arange(n) / sr
    x = np.zeros(n)
    for d in (-0.08, 0.0, 0.07):
        ff = f * 2 ** (d / 12)
        x += 2 * ((t * ff) % 1.0) - 1
    x = lowpass(x, bright, sr)
    return x * env_adsr(n, sr, 0.8, 0.5, 0.8, 1.2) * 0.25

def pluck(f, dur, sr, bright=0.5):
    n = int(dur * sr)
    period = int(sr / f)
    buf = rng.uniform(-1, 1, period) * 0.8
    buf = lowpass(buf, 2000 + bright * 4000, sr) if period > 32 else buf
    out = np.zeros(n)
    for i in range(n):
        out[i] = buf[i % period]
        buf[i % period] = 0.5 * (buf[i % period] + buf[(i + 1) % period]) * 0.996
    return out * env_adsr(n, sr, 0.001, 0.05, 1.0, 0.1)

def bass_note(f, dur, sr):
    n = int(dur * sr)
    t = np.arange(n) / sr
    x = np.sin(2 * np.pi * f * t) + 0.25 * np.sin(4 * np.pi * f * t)
    return np.tanh(x * 1.3) * env_adsr(n, sr, 0.01, 0.1, 0.8, 0.08) * 0.5

def metallophone(f, dur, sr, vel=0.5):
    """Gamelan-like bronze bar: inharmonic partials and 'ombak' beating."""
    n = int(dur * sr)
    t = np.arange(n) / sr
    x = np.zeros(n)
    for ratio, amp, dec in ((1.0, 1.0, 1.2), (2.76, 0.35, 3.0), (5.4, 0.15, 6.0), (8.93, 0.06, 9.0)):
        x += amp * np.sin(2 * np.pi * f * ratio * t) * np.exp(-t * dec)
        x += amp * 0.8 * np.sin(2 * np.pi * (f * ratio + 4.5) * t) * np.exp(-t * dec)
    x *= np.minimum(1, t / 0.003)
    return x * vel * 0.5

def gong(f, dur, sr):
    n = int(dur * sr)
    t = np.arange(n) / sr
    x = np.sin(2 * np.pi * f * t) * np.exp(-t * 0.5) + 0.5 * np.sin(2 * np.pi * (f + 1.7) * t) * np.exp(-t * 0.6)
    x += 0.3 * np.sin(2 * np.pi * f * 2.02 * t) * np.exp(-t * 1.2)
    return x * np.minimum(1, t / 0.01) * 0.5

def kick(sr):
    n = int(0.4 * sr)
    t = np.arange(n) / sr
    f = 50 + 90 * np.exp(-t * 30)
    return np.sin(2 * np.pi * np.cumsum(f) / sr) * np.exp(-t * 9)

def snare(sr, soft=1.0):
    n = int(0.25 * sr)
    t = np.arange(n) / sr
    x = bandpass(rng.standard_normal(n), 900, 6000, sr) * np.exp(-t * 18) * 0.6 + np.sin(2 * np.pi * 190 * t) * np.exp(-t * 25) * 0.4
    return x * soft

def hat(sr, open_=False):
    n = int((0.25 if open_ else 0.06) * sr)
    t = np.arange(n) / sr
    return highpass(rng.standard_normal(n), 7000, sr) * np.exp(-t * (14 if open_ else 70)) * 0.25

def kendang(sr, low=True):
    n = int(0.3 * sr)
    t = np.arange(n) / sr
    f = (95 if low else 180) * (1 + 0.6 * np.exp(-t * 40))
    return np.sin(2 * np.pi * np.cumsum(f) / sr) * np.exp(-t * (10 if low else 16)) * 0.6

def place(buf, x, start, gain=1.0, pan=0.0):
    s = int(start)
    if s >= buf.shape[0]:
        return
    e = min(buf.shape[0], s + len(x))
    l = np.cos((pan + 1) * np.pi / 4)
    r = np.sin((pan + 1) * np.pi / 4)
    buf[s:e, 0] += x[:e - s] * gain * l
    buf[s:e, 1] += x[:e - s] * gain * r

CHORDS = {  # midi notes
    "Fmaj7": [53, 57, 60, 64], "Em7": [52, 55, 59, 62], "Dm7": [50, 53, 57, 60], "Cmaj7": [48, 52, 55, 59],
    "Am": [57, 60, 64], "F": [53, 57, 60], "C": [48, 52, 55], "G": [55, 59, 62], "Am7": [57, 60, 64, 67],
    "G/B": [47, 55, 59, 62], "Gsus": [55, 60, 62], "Bbmaj7": [46, 50, 53, 57], "Ebmaj7": [51, 55, 58, 62],
}

def track_lofi():
    sr, bpm = MSR, 78
    beat = 60 / bpm
    prog = ["Fmaj7", "Em7", "Dm7", "Cmaj7"]
    bars = 32
    n = int(bars * 4 * beat * sr) + sr * 3
    buf = np.zeros((n, 2))
    for bar in range(bars):
        ch = CHORDS[prog[bar % 4]]
        t0 = bar * 4 * beat * sr
        for i, m in enumerate(ch):
            place(buf, ep_note(midi(m + 12), beat * 3.6, sr, 0.35), t0 + i * 0.012 * sr, 1.0, -0.2 + i * 0.13)
        if bar % 2 == 1:
            place(buf, ep_note(midi(ch[-1] + 24), beat * 1.5, sr, 0.18), t0 + 2.5 * beat * sr, 1.0, 0.4)
        place(buf, bass_note(midi(ch[0] - 12), beat * 1.8, sr), t0, 0.9)
        place(buf, bass_note(midi(ch[0] - 12 + 7), beat * 0.9, sr), t0 + 2.5 * beat * sr, 0.7)
        if bar >= 2:
            for b in range(4):
                tb = t0 + b * beat * sr
                if b in (0, 2):
                    place(buf, kick(sr), tb, 0.7)
                if b in (1, 3):
                    place(buf, snare(sr, 0.6), tb, 0.5, 0.1)
                for h in range(2):
                    swing = 0.0 if h == 0 else 0.62
                    place(buf, hat(sr), tb + swing * beat * sr, 0.5 + 0.2 * h, 0.3)
            if bar % 4 == 3:
                place(buf, kick(sr), t0 + 3.5 * beat * sr, 0.5)
    crackle = np.zeros(n)
    idx = rng.integers(0, n, 3000)
    crackle[idx] = rng.uniform(-0.3, 0.3, 3000)
    buf[:, 0] += highpass(crackle, 2000, sr) * 0.15
    buf[:, 1] += highpass(np.roll(crackle, 731), 2000, sr) * 0.15
    buf += np.stack([lowpass(rng.standard_normal(n), 400, sr)] * 2, axis=1) * 0.01
    buf = lowpass(buf, 6500, sr)
    return norm(reverb(buf, sr, 1.8, 0.22), 0.85)

def track_chill():
    sr, bpm = MSR, 100
    beat = 60 / bpm
    prog = ["Am7", "F", "C", "G"]
    bars = 40
    n = int(bars * 4 * beat * sr) + sr * 3
    buf = np.zeros((n, 2))
    arp_pat = [0, 1, 2, 3, 2, 1, 2, 3]
    for bar in range(bars):
        ch = CHORDS[prog[bar % 4]]
        t0 = bar * 4 * beat * sr
        for m in ch:
            place(buf, pad_note(midi(m), beat * 4.2, sr, 1200 + 600 * np.sin(bar * 0.3)), t0, 0.7, rng.uniform(-0.5, 0.5))
        if bar >= 4:
            for k in range(8):
                m = ch[arp_pat[k] % len(ch)] + 12
                place(buf, pluck(midi(m), beat * 0.6, sr, 0.3), t0 + k * 0.5 * beat * sr, 0.35, 0.35 if k % 2 else -0.35)
        place(buf, bass_note(midi(ch[0] - 12), beat * 0.9, sr), t0, 0.8)
        place(buf, bass_note(midi(ch[0] - 12), beat * 0.4, sr), t0 + 1.5 * beat * sr, 0.6)
        place(buf, bass_note(midi(ch[0] - 12), beat * 0.9, sr), t0 + 2 * beat * sr, 0.7)
        if 8 <= bar < 36:
            for b in range(4):
                tb = t0 + b * beat * sr
                place(buf, kick(sr), tb, 0.55)
                place(buf, hat(sr, open_=True), tb + 0.5 * beat * sr, 0.35, 0.2)
                if b in (1, 3):
                    place(buf, snare(sr, 0.4), tb, 0.35)
    buf = lowpass(buf, 7000, sr)
    return norm(reverb(buf, sr, 2.4, 0.3, seed=3), 0.85)

def track_ambient():
    sr = MSR
    dur = 110.0
    n = int(dur * sr)
    buf = np.zeros((n, 2))
    roots = [50, 45, 47, 43]  # D A B G
    seg = dur / 4
    for i, r in enumerate(roots):
        for m in (r, r + 7, r + 12, r + 16 if i % 2 == 0 else r + 15):
            place(buf, pad_note(midi(m), seg * 1.6, sr, 900), i * seg * sr, 0.6, rng.uniform(-0.6, 0.6))
    scale = [62, 64, 66, 69, 71, 74, 76, 78]
    t = 4.0
    while t < dur - 6:
        m = scale[rng.integers(0, len(scale))]
        place(buf, metallophone(midi(m), 5.0, sr, 0.35), t * sr, 0.6, rng.uniform(-0.7, 0.7))
        t += rng.choice([1.5, 2.25, 3.0, 4.5])
    wind = lowpass(rng.standard_normal(n), 600, sr) * (0.5 + 0.5 * np.sin(np.linspace(0, 9, n)))
    buf[:, 0] += wind * 0.04
    buf[:, 1] += np.roll(wind, 5000) * 0.04
    return norm(reverb(buf, sr, 4.0, 0.45, seed=5), 0.8)

def track_gamelan():
    sr, bpm = MSR, 84
    beat = 60 / bpm
    # slendro-like 5-tone scale (approximated in cents), root ~ D4
    root = 293.0
    cents = [0, 240, 480, 720, 960]
    sl = [root * 2 ** (c / 1200) for c in cents]
    tones = sl + [f * 2 for f in sl]
    balungan = [2, 1, 2, 3, 2, 1, 6, 5, 3, 5, 6, 7, 6, 5, 3, 2]   # skeletal melody (indexes)
    cycles = 6
    n = int(cycles * 16 * beat * sr) + sr * 6
    buf = np.zeros((n, 2))
    for c in range(cycles):
        for i, deg in enumerate(balungan):
            tb = (c * 16 + i) * beat * sr
            f = tones[deg % len(tones)]
            place(buf, metallophone(f, beat * 2.5, sr, 0.5), tb, 0.8, -0.2)
            # bonang-like elaboration (double time) after the first cycle
            if c >= 1:
                nxt = tones[balungan[(i + 1) % 16] % len(tones)]
                place(buf, metallophone(f * 2, beat * 0.8, sr, 0.25), tb, 0.6, 0.4)
                place(buf, metallophone(nxt * 2, beat * 0.8, sr, 0.22), tb + 0.5 * beat * sr, 0.6, 0.45)
            if i % 4 == 3:
                place(buf, metallophone(tones[deg % 5] / 2, beat * 3.5, sr, 0.4), tb, 0.7, 0.0)
            if c >= 2:
                place(buf, kendang(sr, i % 2 == 0), tb + (0.5 * beat * sr if i % 4 == 1 else 0), 0.5, 0.15)
        place(buf, gong(root / 4, 9.0, sr), (c * 16 + 15) * beat * sr, 1.0)
    # soft pad underneath for a modern relaxing feel
    for c in range(cycles):
        place(buf, pad_note(root / 2, 16 * beat * 1.1, sr, 700), c * 16 * beat * sr, 0.5)
        place(buf, pad_note(root * 2 ** (720 / 1200) / 2, 16 * beat * 1.1, sr, 700), c * 16 * beat * sr, 0.35)
    return norm(reverb(lowpass(buf, 7000, sr), sr, 2.8, 0.32, seed=9), 0.85)

def track_drive():
    sr, bpm = MSR, 92
    beat = 60 / bpm
    prog = ["C", "G/B", "Am", "F", "C", "G/B", "F", "Gsus"]
    bars = 32
    n = int(bars * 4 * beat * sr) + sr * 3
    buf = np.zeros((n, 2))
    strum = [0, 0.5, 1.0, 1.75, 2.5, 3.0, 3.5]
    for bar in range(bars):
        ch = CHORDS[prog[bar % 8]]
        t0 = bar * 4 * beat * sr
        for k, sb in enumerate(strum):
            down = k % 2 == 0
            order = ch if down else ch[::-1]
            for j, m in enumerate(order):
                place(buf, pluck(midi(m + 12), beat * 1.2, sr, 0.4), t0 + (sb * beat + j * 0.011) * sr, 0.22 if down else 0.14, -0.3 + j * 0.15)
        place(buf, bass_note(midi(ch[0] - 12), beat * 1.9, sr), t0, 0.75)
        place(buf, bass_note(midi(ch[0] - 12 + (7 if bar % 2 else 12)), beat * 1.9, sr), t0 + 2 * beat * sr, 0.6)
        if bar >= 4:
            for b in range(4):
                tb = t0 + b * beat * sr
                place(buf, kick(sr), tb, 0.45 if b in (0, 2) else 0.0)
                place(buf, snare(sr, 0.3), tb, 0.3 if b in (1, 3) else 0.0)
                place(buf, hat(sr), tb + 0.5 * beat * sr, 0.3, 0.25)
        if bar >= 8 and bar % 2 == 0:
            mel = [ch[-1] + 12, ch[1] + 12, ch[2] + 12]
            for k, m in enumerate(mel):
                place(buf, ep_note(midi(m), beat * 1.4, sr, 0.25), t0 + (k * 1.5) * beat * sr, 0.6, 0.2)
    return norm(reverb(lowpass(buf, 7000, sr), sr, 1.6, 0.2, seed=4), 0.85)

def main():
    for d in ("sfx", "ambience", "music"):
        os.makedirs(os.path.join(ROOT, d), exist_ok=True)
    sfx = os.path.join(ROOT, "sfx")
    for k in ("small", "medium", "diesel", "sport"):
        write_wav(os.path.join(sfx, f"engine_{k}.wav"), engine_loop(k))
    write_wav(os.path.join(sfx, "tire_skid.wav"), skid())
    write_wav(os.path.join(sfx, "horn.wav"), horn())
    write_wav(os.path.join(sfx, "impact_small.wav"), impact(1, False))
    write_wav(os.path.join(sfx, "impact_big.wav"), impact(2, True))
    write_wav(os.path.join(sfx, "indicator_tick.wav"), tick(True))
    write_wav(os.path.join(sfx, "indicator_tock.wav"), tick(False))
    write_wav(os.path.join(sfx, "reward.wav"), chime())
    write_wav(os.path.join(sfx, "ui_click.wav"), click())
    write_wav(os.path.join(sfx, "toll_beep.wav"), toll_beep())
    write_wav(os.path.join(sfx, "siren_ambulance.wav"), siren("ambulance"))
    write_wav(os.path.join(sfx, "siren_police.wav"), siren("police"))
    write_wav(os.path.join(sfx, "thunder_1.wav"), thunder(21))
    write_wav(os.path.join(sfx, "thunder_2.wav"), thunder(22))
    amb = os.path.join(ROOT, "ambience")
    write_ogg(os.path.join(amb, "rain_light.ogg"), rain(False), SR)
    write_ogg(os.path.join(amb, "rain_heavy.ogg"), rain(True), SR)
    write_ogg(os.path.join(amb, "wind.ogg"), noise_loop(8.0, 80, 900, 0.6, seed=5), SR)
    write_ogg(os.path.join(amb, "road_noise.ogg"), noise_loop(6.0, 60, 700, 0.15, seed=6), SR)
    write_ogg(os.path.join(amb, "birds_day.ogg"), birds(), SR)
    write_ogg(os.path.join(amb, "night_insects.ogg"), crickets(), SR)
    write_ogg(os.path.join(amb, "city_traffic.ogg"), city(), SR)
    mus = os.path.join(ROOT, "music")
    tracks = [
        ("senja_di_sawah.ogg", "Senja di Sawah", "Lo-fi", track_lofi),
        ("jalan_tol_malam.ogg", "Jalan Tol Malam", "Chill electronic", track_chill),
        ("kabut_seruni.ogg", "Kabut Seruni", "Ambient", track_ambient),
        ("gamelan_pagi.ogg", "Gamelan Pagi", "Relaxing instrumental", track_gamelan),
        ("pulang_kampung.ogg", "Pulang Kampung", "Calm driving", track_drive),
    ]
    playlist = []
    for fname, title, genre, fn in tracks:
        print("music:", title)
        write_ogg(os.path.join(mus, fname), fn(), MSR, q=4)
        playlist.append({"file": fname, "title": title, "artist": "IOR Studio", "genre": genre})
    with open(os.path.join(mus, "playlist.json"), "w") as f:
        json.dump({"_doc": "Tracks listed here play in this order. Any other .ogg/.mp3/.wav dropped in this folder is added automatically.", "tracks": playlist}, f, indent=1)

if __name__ == "__main__":
    main()
