#!/usr/bin/env python3
"""Composes and renders the game's music, ambience and effects into audio/.

Everything is synthesized here from written notes and recipes: no samples, so
nothing to license. The same code gives the same files.

    python3 -m venv /tmp/audio && /tmp/audio/bin/pip install numpy scipy soundfile
    /tmp/audio/bin/python tools/make_audio.py [name ...]

With names (a file's name without its ending, or music, ambience, sfx) only
those are rendered. Loops are written into a ring: a note or an echo that runs
past the end carries on at the start, so they repeat without a seam. The dig
music's layers are all the same length and share one set of chords, so the
game can bring any of them in at any time (game/music.gd).

The rig's caws are not here: game/sound.gd still makes those itself.
"""
import multiprocessing
import os
import sys

import numpy as np
import scipy.signal as sig
import soundfile as sf

SR = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "audio")
TAU = 2 * np.pi


def hz(midi):
    return 440.0 * 2 ** ((midi - 69) / 12)


NAMES = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}


def m(name):
    """"Bb4" to its MIDI number."""
    step = NAMES[name[0]] + name.count("#") - name.count("b")
    return 12 * (int(name[-1]) + 1) + step


def db(x):
    return 10 ** (x / 20)


# ------------------------------------------------------------------ building


def times(dur):
    return np.arange(int(dur * SR)) / SR


def adsr(n, attack, release, curve=1.0):
    """Rises over `attack` seconds, holds, falls over `release` seconds."""
    env = np.ones(n)
    a = min(n, max(1, int(attack * SR)))
    r = min(n, max(1, int(release * SR)))
    env[:a] *= np.linspace(0, 1, a) ** curve
    env[-r:] *= np.linspace(1, 0, r) ** 1.5
    return env


def band(x, lo=None, hi=None, order=2):
    if lo and hi:
        s = sig.butter(order, [lo, hi], "bandpass", fs=SR, output="sos")
    elif lo:
        s = sig.butter(order, lo, "highpass", fs=SR, output="sos")
    else:
        s = sig.butter(order, hi, "lowpass", fs=SR, output="sos")
    return sig.sosfilt(s, x)


def sweep(f0, f1, dur, shape=1.0):
    """The phase of a tone gliding from f0 to f1."""
    t = np.linspace(0, 1, int(dur * SR)) ** shape
    return np.cumsum(TAU * f0 * (f1 / f0) ** t / SR)


class Ring:
    """A loop to write notes into. What runs past the end wraps round."""

    def __init__(self, beats, bpm, swing=0.0):
        self.spb = 60.0 / bpm
        self.n = int(round(beats * self.spb * SR))
        self.dry = np.zeros((self.n, 2))
        self.wet = np.zeros((self.n, 2))
        self.swing = swing

    def at(self, beat):
        # Off-beat eighths come late by the swing.
        whole = np.floor(beat)
        part = beat - whole
        if self.swing and abs(part - 0.5) < 0.01:
            part += self.swing
        return (whole + part) * self.spb

    def add(self, beat, sound, gain=1.0, pan=0.0, send=0.2, late=0.0):
        start = int((self.at(beat) + late) * SR) % self.n
        if sound.ndim == 1:
            angle = (pan + 1) * np.pi / 4
            sound = np.stack([sound * np.cos(angle), sound * np.sin(angle)], 1) * np.sqrt(2)
        idx = (start + np.arange(len(sound))) % self.n
        np.add.at(self.dry, idx, sound * gain) if len(sound) > self.n else self._put(self.dry, start, sound * gain)
        if send:
            self._put(self.wet, start, sound * gain * send)

    def _put(self, buf, start, sound):
        end = start + len(sound)
        if end <= self.n:
            buf[start:end] += sound
        else:
            cut = self.n - start
            buf[start:] += sound[:cut]
            buf[: end - self.n] += sound[cut:]

    def echo(self, beats, feedback, times_, tone=2600.0):
        """Repeats the dry sound, each time duller and swapping sides."""
        step = int(beats * self.spb * SR)
        tap = self.dry.copy()
        for k in range(1, times_ + 1):
            tap = ring_filter(np.roll(tap, step, 0), hi=tone)[:, ::-1] * feedback
            self.dry += tap
            self.wet += tap * 0.3

    def out(self, room=2.0, seed=1, damp=4200.0):
        return self.dry + ring_verb(self.wet, room, seed, damp)


def ring_filter(x, lo=None, hi=None, slope=2):
    """Filters a loop as if it had always been playing."""
    f = np.fft.rfftfreq(len(x), 1 / SR)
    g = np.ones(len(f))
    if hi:
        g /= np.sqrt(1 + (f / hi) ** (2 * slope))
    if lo:
        g *= (np.maximum(f, 1e-9) / lo) ** slope / np.sqrt(1 + (f / lo) ** (2 * slope))
    if x.ndim == 2:
        g = g[:, None]
    return np.fft.irfft(np.fft.rfft(x, axis=0) * g, len(x), axis=0)


def room_ir(seconds, seed, damp):
    rng = np.random.default_rng(seed)
    n = int(seconds * 1.3 * SR)
    t = np.arange(n) / SR
    ir = np.zeros((n, 2))
    # The highs die away first.
    for lo, hi, life in [(180, 900, 1.0), (900, 2600, 0.75), (2600, damp + 2600, 0.4)]:
        for ch in range(2):
            part = band(rng.standard_normal(n), lo, hi)
            ir[:, ch] += part * 10 ** (-3 * t / (seconds * life))
    ir[: int(0.012 * SR)] *= np.linspace(0, 1, int(0.012 * SR))[:, None]
    ir = np.vstack([np.zeros((int(0.018 * SR), 2)), ir])
    return ir / np.sqrt((ir ** 2).sum(0))


def ring_verb(x, seconds, seed, damp):
    ir = room_ir(seconds, seed, damp)
    if len(ir) > len(x):
        ir = ir[: len(x)]
    return np.fft.irfft(np.fft.rfft(x, axis=0) * np.fft.rfft(ir, len(x), axis=0), len(x), axis=0) * 1.6


# --------------------------------------------------------------- instruments

_cache = {}


def kept(fn):
    def get(*a, **k):
        key = (fn.__name__, a, tuple(sorted(k.items())))
        if key not in _cache:
            _cache[key] = fn(*a, **k)
        return _cache[key]
    return get


@kept
def pluck(note, dur=1.2, bright=1.0, mute=0.0):
    """A plucked string; `mute` damps it with the palm."""
    f = hz(note)
    t = times(dur)
    x = np.zeros(len(t))
    for k in range(1, 15):
        if f * k > 9000:
            break
        amp = np.sin(np.pi * k * 0.21) / k ** (1.7 - 0.5 * bright)
        x += amp * np.sin(TAU * f * k * (1 + 0.00012 * k * k) * t) * np.exp(-t * (1.6 + 1.1 * k + mute * (6 + 3 * k)))
    return x * adsr(len(t), 0.002, 0.05)


@kept
def marimba(note, dur=0.9):
    f = hz(note)
    t = times(dur)
    x = np.sin(TAU * f * t) * np.exp(-t * 5.5)
    x += 0.28 * np.sin(TAU * f * 3.93 * t) * np.exp(-t * 16)
    x += 0.10 * np.sin(TAU * f * 9.2 * t) * np.exp(-t * 38) * (f * 9.2 < 12000)
    return x * adsr(len(t), 0.0015, 0.05)


@kept
def bell(note, dur=2.6, hard=1.0):
    f = hz(note)
    t = times(dur)
    x = np.zeros(len(t))
    for ratio, amp, life in [(1, 1, 1.5), (2.0, 0.55, 2.2), (2.76, 0.35 * hard, 3.6), (5.4, 0.18 * hard, 6.5), (8.9, 0.07 * hard, 12)]:
        if f * ratio < 14000:
            x += amp * np.sin(TAU * f * ratio * t) * np.exp(-t * life)
    return x * adsr(len(t), 0.002, 0.2) * 0.6


@kept
def keys(note, dur=2.0, bite=1.0):
    """An electric piano."""
    f = hz(note)
    t = times(dur)
    mod = bite * 1.5 * np.exp(-t * 3.2) * np.sin(TAU * f * t)
    x = np.sin(TAU * f * t + mod) * np.exp(-t * 1.5)
    x += 0.13 * bite * np.sin(TAU * f * 7.0 * t) * np.exp(-t * 11) * (f * 7 < 12000)
    return x * adsr(len(t), 0.003, 0.25)


@kept
def whistle(note, dur=0.6, breath=0.05, scoop=0.7, late_vibrato=0.25):
    """The rig whistling to itself: a round tone that scoops up to its note."""
    n = int((dur + 0.08) * SR)
    t = np.arange(n) / SR
    bend = -scoop * np.exp(-t * 38)
    vib = 0.16 * np.sin(TAU * 5.4 * t) * np.clip((t - late_vibrato) / 0.2, 0, 1)
    ph = np.cumsum(TAU * hz(note) * 2 ** ((bend + vib) / 12) / SR)
    x = np.sin(ph) + 0.16 * np.sin(2 * ph) + 0.07 * np.sin(3 * ph)
    rng = np.random.default_rng(note)
    air = band(rng.standard_normal(n), hz(note) * 0.8, min(9000, hz(note) * 3))
    return (x + breath * air * 2) * adsr(n, 0.018, 0.08)


@kept
def bass(note, dur=0.5, grit=1.6):
    n = int((dur + 0.06) * SR)
    t = np.arange(n) / SR
    f = hz(note)
    x = np.zeros(n)
    for k in range(1, 9):
        x += np.sin(TAU * f * k * t) / k ** 1.25 * np.exp(-t * (0.8 + 0.9 * k))
    # A little drive, so it is still there on a phone's small speaker.
    return np.tanh(x * grit) * adsr(n, 0.004, 0.06)


@kept
def growl(note, dur=0.5, open_=1400.0, swell=0.02):
    """Low brass for trouble."""
    n = int((dur + 0.08) * SR)
    t = np.arange(n) / SR
    f = hz(note)
    x = np.zeros(n)
    for det in (-0.07, 0.05):
        ph = TAU * f * 2 ** (det / 12) * t
        for k in range(1, 22):
            if f * k > 6000:
                break
            lid = open_ * (0.35 + 0.65 * np.exp(-((t - 0.07) / 0.22) ** 2))
            x += np.sin(ph * k + k * det * 9) / k / (1 + (f * k / lid) ** 3)
    return np.tanh(x * 0.9) * adsr(n, swell, 0.08)


def pad(notes, dur, seed, tone=1100.0, attack=1.3, release=1.8):
    """A slow chord, each side slightly out of tune with the other."""
    rng = np.random.default_rng(seed)
    n = int((dur + release) * SR)
    t = np.arange(n) / SR
    x = np.zeros((n, 2))
    breathe = 1 + 0.35 * np.sin(TAU * t / dur - 1.2)
    for note in notes:
        for ch in range(2):
            for det in (-0.06, 0.0, 0.065):
                f = hz(note + det + (0.02 if ch else -0.02))
                p = rng.uniform(0, TAU)
                for k in range(1, 11):
                    if f * k > 5000:
                        break
                    gain = 1 / k / (1 + (f * k / (tone * breathe)) ** 2)
                    x[:, ch] += gain * np.sin(TAU * f * k * t + p * k)
    return x * adsr(n, attack, release)[:, None] / (3 * len(notes))


# ---------------------------------------------------------------- percussion


@kept
def kick(deep=48, punch=1.0, dur=0.32):
    n = int(dur * SR)
    t = np.arange(n) / SR
    ph = np.cumsum(TAU * (deep + 130 * np.exp(-t * 42)) / SR)
    x = np.sin(ph) * np.exp(-t * 11) + 0.25 * punch * np.sin(2 * ph) * np.exp(-t * 22)
    return np.tanh(x * 1.5) * adsr(n, 0.001, 0.05)


@kept
def tom(note, dur=0.45):
    n = int(dur * SR)
    t = np.arange(n) / SR
    f = hz(note)
    ph = np.cumsum(TAU * f * (1 + 0.6 * np.exp(-t * 30)) / SR)
    x = np.sin(ph) * np.exp(-t * 8) + 0.4 * np.sin(1.59 * ph) * np.exp(-t * 13)
    x += 0.2 * band(np.random.default_rng(note).standard_normal(n), 300, 1800) * np.exp(-t * 45)
    return np.tanh(x * 1.3) * adsr(n, 0.001, 0.05)


@kept
def shaker(seed, dur=0.09, lo=5200):
    n = int(dur * SR)
    t = np.arange(n) / SR
    x = band(np.random.default_rng(seed).standard_normal(n), lo, 12500)
    return x * np.minimum(1, t / 0.02) * np.exp(-t * 34) * adsr(n, 0.001, 0.02)


@kept
def brush(seed, dur=0.2):
    n = int(dur * SR)
    t = np.arange(n) / SR
    x = band(np.random.default_rng(seed).standard_normal(n), 900, 7000)
    x = x * (np.exp(-t * 24) + 0.15 * np.exp(-t * 9))
    return (x + 0.5 * np.sin(TAU * 190 * t) * np.exp(-t * 30)) * adsr(n, 0.001, 0.04)


@kept
def clank(note, dur=0.35, dull=1.0):
    """A pick on ore: the drum of a mining song."""
    n = int(dur * SR)
    t = np.arange(n) / SR
    f = hz(note)
    x = np.zeros(n)
    for r, a, life in [(1, 1, 14), (1.47, 0.7, 18), (2.09, 0.6, 22), (2.56, 0.45, 26), (3.9, 0.3, 34), (5.3, 0.2, 45)]:
        if f * r < 13000:
            x += a * np.sin(TAU * f * r * t + r) * np.exp(-t * life * dull)
    x += 0.6 * band(np.random.default_rng(note).standard_normal(n), 2500, 8000) * np.exp(-t * 120)
    return x * adsr(n, 0.0008, 0.04) * 0.5


# --------------------------------------------------------------------- music

# The dig music: 32 bars at 100 to the minute, in D dorian, as A A B A.
DIG_BPM = 100
CHORDS = {
    "Dm9": ("D2", "F3 A3 C4 E4"), "G9": ("G2", "F3 A3 B3 D4"), "Bbmaj7": ("Bb1", "F3 A3 C4 D4"),
    "C6": ("C2", "E3 G3 A3 D4"), "A7sus": ("A1", "E3 G3 A3 D4"), "A7": ("A1", "E3 G3 A3 C#4"),
    "Fmaj7": ("F2", "E3 A3 C4 G4"), "C/E": ("E2", "E3 G3 C4 D4"), "Gm9": ("G2", "F3 A3 Bb3 D4"),
}
A_PART = ["Dm9", "Dm9", "G9", "G9", "Bbmaj7", "Bbmaj7", "C6", "A7sus"]
B_PART = ["Fmaj7", "Fmaj7", "C/E", "C/E", "Gm9", "Gm9", "A7sus", "A7"]
DIG = A_PART + A_PART + B_PART + A_PART

# The tune: per bar, (beat, note, length).
TUNE_A = [
    [(0, "A4", 1.5), (1.5, "C5", 0.5), (2, "D5", 2)], [(0.5, "E5", 0.5), (1, "D5", 1), (2, "A4", 2)],
    [(0, "B4", 1.5), (1.5, "D5", 0.5), (2, "G4", 1.5), (3.5, "A4", 0.5)], [(0, "B4", 3)],
    [(0, "D5", 1.5), (1.5, "C5", 0.5), (2, "A4", 1), (3, "F4", 1)], [(0, "C5", 2), (2, "D5", 2)],
    [(0, "E5", 1), (1, "D5", 0.5), (1.5, "C5", 1.5), (3, "G4", 1)], [(0, "A4", 3)],
]
TUNE_A2 = list(TUNE_A)
TUNE_A2[1] = [(0.5, "F5", 0.5), (1, "E5", 1), (2, "C5", 1), (3, "A4", 1)]
TUNE_A2[7] = [(0, "D5", 1), (1, "E5", 2)]
TUNE_B = [
    [(0, "C5", 1), (1, "A4", 1), (2, "E5", 2)], [(0, "D5", 0.5), (0.5, "C5", 0.5), (1, "A4", 3)],
    [(0, "G4", 1), (1, "C5", 1), (2, "D5", 1), (3, "E5", 1)], [(0, "G5", 1.5), (1.5, "E5", 0.5), (2, "D5", 2)],
    [(0, "D5", 1), (1, "Bb4", 1), (2, "A4", 2)], [(0, "G4", 0.5), (0.5, "A4", 0.5), (1, "Bb4", 1), (2, "D5", 2)],
    [(0, "E5", 2), (2, "D5", 2)], [(0, "C#5", 3)],
]
TUNE = TUNE_A + TUNE_A2 + TUNE_B + TUNE_A2


def root(chord):
    return m(CHORDS[chord][0])


def voicing(chord):
    return [m(x) for x in CHORDS[chord][1].split()]


def tune():
    for bar, notes in enumerate(TUNE):
        for beat, name, length in notes:
            yield bar, bar * 4 + beat, m(name), length


def dig_base():
    """Always there: a slow chord, a deep note, a few keys."""
    r = Ring(128, DIG_BPM)
    rng = np.random.default_rng(11)
    bar = 0
    while bar < 32:
        chord = DIG[bar]
        span = 2 if bar + 1 < 32 and DIG[bar + 1] == chord and bar % 2 == 0 else 1
        r.add(bar * 4, pad(voicing(chord), span * 4 * r.spb, bar, 950), 0.62, 0, 0.35)
        r.add(bar * 4, bass(root(chord) + 12, span * 3.4 * r.spb, 1.1), 0.17, 0, 0.1)
        bar += span
    for bar, chord in enumerate(DIG):
        v = voicing(chord)
        # Keys answer on the off beats, never the same way twice in a row.
        shape = [[(1.5, 2), (2.5, 3)], [(0.5, 1), (3, 3)], [(1.5, 3), (2, 2), (3.5, 1)], [(2.5, 3)]][(bar * 3 + bar // 4) % 4]
        for beat, i in shape:
            r.add(bar * 4 + beat, keys(v[i] + 12, 1.8, 0.7), 0.075 * rng.uniform(0.75, 1), rng.uniform(-0.45, 0.45), 0.5, rng.uniform(0, 0.012))
    return r.out(2.6, 21)


def dig_groove():
    """Comes in as the rock stirs: bass, shaker, pick and marimba."""
    r = Ring(128, DIG_BPM)
    rng = np.random.default_rng(12)
    for bar, chord in enumerate(DIG):
        b = bar * 4
        lo = root(chord)
        lo = lo + 12 if lo < m("C2") else lo
        for beat, step, length in [(0, 0, 0.45), (0.75, 0, 0.2), (1.5, 12, 0.3), (2.5, 7, 0.3), (3, 10 if chord != "Bbmaj7" else 11, 0.25), (3.5, 12, 0.2)]:
            if beat == 3 and bar % 2:
                continue
            step = {"Fmaj7": {10: 9}, "C6": {10: 9}, "C/E": {10: 8, 7: 3}}.get(chord, {}).get(step, step)
            r.add(b + beat, bass(lo + step, length), 0.2, 0, 0.05)
        for k in range(16):
            r.add(b + k / 4, shaker(k % 5), (0.052 if k % 4 == 2 else 0.026) * rng.uniform(0.7, 1), 0.35, 0.12, rng.uniform(0, 0.006))
        for beat in (0, 2.5) if bar % 2 else (0, 2):
            r.add(b + beat, kick(52), 0.26, 0, 0.04)
        r.add(b + 1, clank(m("D6")), 0.07, -0.3, 0.4)
        r.add(b + 3, clank(m("A5")), 0.08, -0.3, 0.4)
        if bar % 4 == 3:
            r.add(b + 3.5, clank(m("F6")), 0.05, 0.3, 0.5)
        v = voicing(chord)
        climb = [v[0], v[2], v[1], v[3], v[2], v[0] + 12, v[3], v[2]]
        for k in range(8):
            if (k + bar) % 8 in (0, 5) and bar % 4 != 2:
                continue
            r.add(b + k / 2 + (0.25 if k % 4 == 3 else 0), marimba(climb[k] + 12), 0.075 * rng.uniform(0.7, 1), 0.25 * (-1) ** k, 0.35, rng.uniform(0, 0.008))
    return r.out(1.5, 22)


def dig_danger():
    """While a brood is out: drums, a low drive and a nagging high string."""
    r = Ring(128, DIG_BPM)
    rng = np.random.default_rng(13)
    for bar, chord in enumerate(DIG):
        b = bar * 4
        for beat in (0, 0.75, 1.5, 2, 2.75, 3.5):
            r.add(b + beat, kick(50, 1.4), 0.3 if beat in (0, 2) else 0.2, 0, 0.05)
        for beat in (1, 3):
            r.add(b + beat, brush(int(beat)), 0.17, 0.05, 0.3)
        fill = bar % 4 == 3
        for k, beat in enumerate([0.5, 1.25, 1.75, 2.5, 3.25, 3.75] if not fill else np.arange(2, 4, 0.25)):
            note = m("D3") - [0, 0, 3, 5, 5, 7, 7, 10][k]
            r.add(b + beat, tom(note), (0.13 if fill else 0.1) * rng.uniform(0.8, 1), -0.4 + 0.11 * k, 0.3)
        lo = root(chord) + (12 if root(chord) < m("C2") else 0)
        for k in range(8):
            r.add(b + k / 2, growl(lo + (12 if k in (3, 6) else 0), 0.16, 900), 0.085 if k % 2 == 0 else 0.06, 0, 0.12)
        top = voicing(chord)[3] + 12
        for k in range(16):
            # Leans a half step up and falls back.
            n = top + (1 if k % 8 == 3 else 0) - (0 if k % 4 < 2 else 5)
            r.add(b + k / 4, pluck(n, 0.25, 1.2, 1.0), 0.07 * (1.25 if k % 4 == 0 else 0.8), 0.45 * (-1) ** (k // 2), 0.3)
    return r.out(1.3, 23)


def dig_boss():
    """While the core is awake, on top of the danger layer."""
    r = Ring(128, DIG_BPM)
    for bar, chord in enumerate(DIG):
        b = bar * 4
        lo = root(chord) + 12
        riff = [(0, 0, 0.7), (0.75, 0, 0.2), (1, 1 if chord in ("Dm9", "A7", "A7sus") else 2, 0.45), (1.5, 0, 0.8)] if bar % 2 == 0 \
            else [(0, 0, 0.45), (0.5, -2 if chord != "Bbmaj7" else -1, 0.45), (1, 0, 1.4), (3, 7, 0.4), (3.5, 5, 0.4)]
        for beat, step, length in riff:
            for part, gain in ((0, 0.12), (12, 0.05)):
                r.add(b + beat, growl(lo + step + part, length * r.spb, 1900, 0.03), gain, -0.12 if part else 0.12, 0.3)
        r.add(b, tom(m("D2"), 0.8), 0.32, 0, 0.35)
        if bar % 2:
            for k in range(4):
                r.add(b + 3 + k / 4, tom(m("D2") + k, 0.4), 0.13 + 0.035 * k, 0.1, 0.3)
        # An alarm bell, far off.
        if bar % 4 == 0:
            r.add(b + 2, bell(m("D5"), 3.0, 1.4), 0.05, -0.5, 0.9)
            r.add(b + 2.5, bell(m("Eb5"), 3.0, 1.4), 0.04, -0.5, 0.9)
    return r.out(2.2, 24)


def color_iron():
    """The tune on a muted string, with its echo."""
    r = Ring(128, DIG_BPM)
    for bar, beat, note, length in tune():
        r.add(beat, pluck(note, max(0.7, length * r.spb + 0.3), 0.9, 0.12), 0.17, -0.15, 0.35)
        if beat % 4 == 0:
            r.add(beat, pluck(voicing(DIG[bar])[0], 1.6, 0.6, 0.1), 0.1, 0.25, 0.3)
    r.echo(0.75, 0.34, 3)
    return r.out(2.0, 31)


def color_ice():
    """Glass bells, high and slow, with a glitter of small ones."""
    r = Ring(128, DIG_BPM)
    rng = np.random.default_rng(32)
    for bar, beat, note, length in tune():
        if length >= 1:
            r.add(beat, bell(note + 12, 3.0), 0.085, 0.3 * np.sin(beat), 0.8)
    for bar, chord in enumerate(DIG):
        v = voicing(chord)
        for k in range(5):
            if bar % 2:
                r.add(bar * 4 + 2 + k / 4, bell(v[k % 4] + 24 + 12 * (k == 4), 1.4, 0.4), 0.022 * rng.uniform(0.6, 1), 0.6 - 0.28 * k, 0.9)
    r.echo(1.5, 0.4, 3, 5000)
    return r.out(3.4, 32, 6500)


def color_lava():
    """The tune down low on brass, over bubbling notes in threes."""
    r = Ring(128, DIG_BPM)
    rng = np.random.default_rng(33)
    for bar, beat, note, length in tune():
        r.add(beat, growl(note - 12, length * r.spb * 0.9, 1300, 0.05), 0.085, -0.1, 0.35)
    for bar, chord in enumerate(DIG):
        v = voicing(chord)
        for k in range(12):
            if (k * 5 + bar) % 7 < 3:
                r.add(bar * 4 + k / 3, marimba(v[(k + bar) % 4], 0.5), 0.085 * rng.uniform(0.6, 1), 0.4 * np.sin(k * 2.1), 0.35)
    return r.out(1.8, 33, 3000)


def color_hollow():
    """A lone whistle down a long cave."""
    r = Ring(128, DIG_BPM)
    for bar, beat, note, length in tune():
        r.add(beat, whistle(note, length * r.spb, 0.16, 0.5), 0.07, 0.1, 1.1)
    r.echo(1.0, 0.36, 4, 1800)
    return r.out(4.0, 34)


def color_tide():
    """Marimba rolling like small waves, the tune floating on top."""
    r = Ring(128, DIG_BPM)
    for bar, chord in enumerate(DIG):
        v = voicing(chord)
        wave = [v[0], v[1], v[2], v[3], v[0] + 12, v[3], v[2], v[1]] * 2
        for k in range(16):
            swell = 0.45 + 0.55 * np.sin(np.pi * (k + 0.5) / 16)
            r.add(bar * 4 + k / 4, marimba(wave[k], 0.8), 0.075 * swell, -0.5 + k / 15, 0.35)
    for bar, beat, note, length in tune():
        r.add(beat, keys(note, length * r.spb + 0.7, 0.45), 0.1, 0.1, 0.6)
    return r.out(2.4, 35)


def color_hive():
    """Short nervous strings, crowding round every note of the tune."""
    r = Ring(128, DIG_BPM)
    rng = np.random.default_rng(36)
    for bar, beat, note, length in tune():
        k = 0
        while k / 4 < length:
            n = note + (1 if k % 4 == 1 and length > 1 else 0) - (12 if k % 2 else 0)
            r.add(beat + k / 4, pluck(n, 0.3, 1.1, 0.9), 0.15 * 0.88 ** k, 0.5 * np.sin(k * 1.7 + bar), 0.3, rng.uniform(0, 0.014))
            k += 1
    for bar, chord in enumerate(DIG):
        if bar % 2 == 0:
            drone = growl(root(chord) + 12, 7.2 * r.spb, 500, 1.2)
            t = np.arange(len(drone)) / SR
            r.add(bar * 4, drone * (0.6 + 0.4 * np.sin(TAU * 11 * t)), 0.04, 0, 0.2)
    return r.out(1.4, 36)


# The home screen's: sixteen chords of two bars, just under 62 to the minute, in
# a D minor that never quite comes home. Two minutes, at a length the FFT is
# quick with. (bass, chord)
HOME_LEN = 5467500
HOME_CH = [
    ("D2", "F3 A3 C4 E4"), ("Bb1", "F3 A3 C4 D4"), ("F2", "G3 A3 C4 E4"), ("C2", "F3 G3 C4 D4"),
    ("D2", "F3 A3 C4 E4"), ("G1", "F3 A3 Bb3 D4"), ("Bb1", "F3 A3 C4 D4"), ("A1", "E3 G3 A3 D4"),
    ("F2", "E3 A3 C4 G4"), ("E2", "E3 G3 C4 D4"), ("G1", "F3 A3 Bb3 D4"), ("Bb1", "F3 A3 D4 E4"),
    ("D2", "F3 A3 C4 E4"), ("Bb1", "F3 A3 C4 D4"), ("G1", "F3 Bb3 D4 A4"), ("A1", "E3 G3 A3 D4"),
]
# The tune, with long rests. (chord, beat, note, length)
HOME_TUNE = [
    (0, 2, "A4", 2), (0, 4, "C5", 1), (0, 5, "D5", 5), (1, 3, "C5", 1.5), (1, 4.5, "A4", 4),
    (2, 3, "G4", 1.5), (2, 4.5, "A4", 1.5), (2, 6, "C5", 5),
    (4, 2, "A4", 2), (4, 4, "C5", 1), (4, 5, "E5", 4), (5, 1, "D5", 2), (5, 3, "Bb4", 1.5), (5, 4.5, "A4", 5),
    (7, 2, "G4", 2), (7, 4, "D4", 5),
    (8, 2, "C5", 2), (8, 4, "E5", 1), (8, 5, "G5", 5), (9, 3, "E5", 1.5), (9, 4.5, "D5", 4),
    (10, 2, "F5", 2), (10, 4, "D5", 1.5), (10, 5.5, "A4", 5),
    (12, 2, "A4", 2), (12, 4, "C5", 1), (12, 5, "D5", 5), (13, 3, "C5", 1.5), (13, 4.5, "A4", 5),
    (15, 2, "G4", 2), (15, 4, "E4", 6),
]
# What the old radio picks up: (chord, beat, notes).
HOME_CALLS = [(3, 2, "D5 G5 A5 D5"), (6, 3, "F5 A5 D5 C5 A4"), (11, 2, "E5 A5 D5 F5"), (14, 3, "D5 A5 G5 D5 Bb4")]


@kept
def glass(note, dur):
    """A soft electric piano with the edge rubbed off."""
    f, t = hz(note), times(dur + 2.2)
    mod = 0.55 * np.exp(-t * 1.6) * np.sin(TAU * f * t)
    x = np.sin(TAU * f * t + mod) * np.exp(-t * 0.75)
    x += 0.10 * np.sin(TAU * f * 2.003 * t) * np.exp(-t * 0.9) + 0.03 * np.sin(TAU * f * 4.01 * t) * np.exp(-t * 2.5)
    return x * adsr(len(t), 0.03, 1.8)


@kept
def radio(note, dur=0.2):
    """A square wave held at 11 kHz in sixteen steps, then dulled: the one trace of an old game."""
    f, t = hz(note), times(dur)
    x = sum(np.sin(TAU * f * k * t + 0.05 * np.sin(TAU * 5 * t) * k) / k for k in range(1, 14, 2))
    x = np.round(x[(np.arange(len(x)) // 4) * 4] * 8) / 8
    return band(x, 250, 1500) * adsr(len(t), 0.012, 0.09)


def home():
    """A signal from far off: slow chords, a tune with room round it, a faint reply."""
    beats = len(HOME_CH) * 8
    bpm = beats * 60 * SR / HOME_LEN
    bed, tune_, call = Ring(beats, bpm), Ring(beats, bpm), Ring(beats, bpm)
    n, span = bed.n, 8 * bed.spb
    t = np.arange(n) / SR
    whole = n / SR
    for i, (lo, chord) in enumerate(HOME_CH):
        notes = [m(x) for x in chord.split()]
        bed.add(i * 8, pad(notes, span, 70 + i, 950 + 330 * np.sin(TAU * i / 16 - 1.2), 3.2, 4.5), 0.8, 0, 0.55)
        # The same chord an octave up, very faint and later: starlight on it.
        bed.add(i * 8 + 2, ring_filter(pad([x + 12 for x in notes[1:]], span * 0.7, 170 + i, 1500, 3.5, 4.5), lo=500), 0.13, 0, 0.9)
        f = hz(m(lo) + (12 if m(lo) < m("A1") else 0))
        deep = times(span + 2.5)
        bed.add(i * 8, (np.sin(TAU * f * deep) + 0.35 * np.sin(TAU * 2 * f * deep) + 0.12 * np.sin(TAU * 3 * f * deep)) * adsr(len(deep), 1.6, 2.8), 0.16, 0, 0.12)
        # A pulse felt more than heard.
        p = times(1.5)
        for k in range(0, 8, 2):
            bed.add(i * 8 + k, (np.sin(TAU * f * p) + 0.4 * np.sin(TAU * 2 * f * p)) * np.exp(-p * 3.2) * adsr(len(p), 0.05, 0.4), 0.045 if k % 4 else 0.075, 0, 0.25)
    # A drone on D and A, in whole turns a loop, each side beating at its own pace.
    for ch in range(2):
        drone = np.zeros(n)
        for note, amp in ((38, 0.5), (45, 0.35), (50, 0.28), (57, 0.1)):
            for det in (-0.09, 0.09 + 0.03 * ch):
                drone += amp * np.sin(TAU * round((hz(note) + det * 2) * whole) / whole * t + ch * 0.8 + note)
        bed.dry[:, ch] += drone * (0.75 + 0.25 * np.sin(TAU * 3 * t / whole + 1.5 * ch)) * 0.055
    # Radio shimmer, coming and going.
    air = np.random.default_rng(5).standard_normal((n, 2))
    air[:, 1] = 0.4 * air[:, 0] + 0.92 * air[:, 1]
    air = ring_filter(air, 2600, 5200)
    gate = np.clip(0.35 + 0.65 * np.sin(TAU * 5 * t / whole) * np.sin(TAU * 7 * t / whole + 1), 0, 1) ** 2
    bed.dry += air / air.std() * gate[:, None] * 0.0035
    for c, beat, name, length in HOME_TUNE:
        tune_.add(c * 8 + beat, glass(m(name), length * tune_.spb), 0.17, 0.12 * np.sin(c + beat), 0.5)
    tune_.echo(1.5, 0.42, 5, 1500)
    for c, beat, run in HOME_CALLS:
        for j, name in enumerate(run.split()):
            call.add(c * 8 + beat + j * 0.5, radio(m(name)), 0.05 * (1 - 0.1 * j), 0.3 if c % 2 else -0.3, 0.7)
    call.echo(1.5, 0.55, 6, 1200)
    p = times(2.4)
    ping = np.sin(TAU * hz(86) * (1 - 0.004 * p) * p) * np.exp(-p * 2.6) * adsr(len(p), 0.02, 0.5)
    for c, beat in ((3, 5), (10, 1)):
        call.add(c * 8 + beat, ping, 0.016, -0.35 if c % 2 else 0.35, 0.9)
    x = bed.out(4.5, 41, 2600) + db(4) * tune_.out(5.0, 42, 2600) + db(7) * call.out(5.0, 43, 2200)
    return ring_filter(x, None, 7000, 1)


# ------------------------------------------------------------------ ambience

AMB = 24.0


def hiss(seed, lo, hi, slope=2, tilt=0.0):
    """A loop of noise between two pitches, different on each side."""
    n = int(AMB * SR)
    x = np.random.default_rng(seed).standard_normal((n, 2))
    x[:, 1] = 0.45 * x[:, 0] + 0.9 * x[:, 1]
    x = ring_filter(x, lo, hi, slope)
    if tilt:
        f = np.maximum(np.fft.rfftfreq(n, 1 / SR), 20.0)
        x = np.fft.irfft(np.fft.rfft(x, axis=0) * ((f / 200.0) ** tilt)[:, None], n, axis=0)
    return x / np.sqrt((x ** 2).mean())


def drift(turns, phase=0.0, depth=0.5):
    """A slow swell that comes round a whole number of times a loop."""
    t = np.arange(int(AMB * SR)) / (AMB * SR)
    out = np.zeros(len(t))
    for k, turn in enumerate(turns):
        out += np.sin(TAU * turn * t + phase + k * 1.9) / len(turns)
    return (1 + depth * out)[:, None]


def scatter(count, seed, make, gain, send=0.4, room=2.4, lean=0.45):
    """Small sounds strewn over the loop, never far to one side."""
    r = Ring(AMB, 60)
    rng = np.random.default_rng(seed)
    for k in range(count):
        when = (k + rng.uniform(0.1, 0.9)) * AMB / count
        r.add(when, make(rng), gain * rng.uniform(0.35, 1), rng.uniform(-lean, lean), send)
    return r.out(room, seed)


def drip(rng):
    f = rng.uniform(700, 1500)
    ph = sweep(f, f * rng.uniform(1.5, 2.1), 0.07, 0.6)
    return np.sin(ph) * np.exp(-np.arange(len(ph)) / SR * 55)


def blub(rng):
    f = rng.uniform(90, 240)
    dur = rng.uniform(0.08, 0.2)
    ph = sweep(f, f * rng.uniform(1.8, 2.8), dur, 1.6)
    return (np.sin(ph) + 0.4 * np.sin(2 * ph)) * np.sin(np.pi * np.linspace(0, 1, len(ph))) ** 0.7


def crackle(rng):
    n = int(rng.uniform(0.004, 0.02) * SR)
    return band(rng.standard_normal(n + 200), 1200, 7000) * np.exp(-np.arange(n + 200) / SR * 260)


def glint(rng):
    return bell(int(rng.choice([86, 88, 91, 93, 98])), 2.4, 0.4)


def chitter(rng):
    ticks = rng.integers(4, 11)
    out = np.zeros(int(0.5 * SR))
    at = 0.0
    for _ in range(ticks):
        c = band(rng.standard_normal(700), 1500 * rng.uniform(0.8, 1.3), 4200) * np.exp(-np.arange(700) / SR * 330)
        i = int(at * SR)
        out[i : i + 700] += c[: max(0, len(out) - i)]
        at += rng.uniform(0.022, 0.05)
    return out


def amb_iron():
    x = hiss(51, 45, 210, 2) * 0.9 * drift([1, 3], 0, 0.4)
    for i, f in enumerate((196, 311, 466, 622)):
        x += hiss(52 + i, f * 0.985, f * 1.015, 4) * 0.16 / (1 + i * 0.5) * drift([2 + i, 5], i, 0.95)
    return x + hiss(57, 600, 2200, 1) * 0.06


def amb_ice():
    x = hiss(61, 700, 3200, 1) * 0.4 * drift([1, 2, 5], 1, 0.8)
    x += hiss(62, 1400, 1460, 5) * 0.12 * drift([3, 4], 2, 0.95) + hiss(63, 2080, 2140, 5) * 0.07 * drift([2, 7], 0, 0.95)
    return x + hiss(64, 60, 180, 2) * 0.35 + scatter(9, 65, glint, 0.5, 0.9, 3.5) + scatter(40, 66, crackle, 1.2, 0.6)


def amb_lava():
    x = hiss(71, 38, 170, 2) * 1.2 * drift([2, 3, 7], 0, 0.5) + hiss(72, 250, 900, 1) * 0.12 * drift([4, 5], 1, 0.8)
    return x + scatter(64, 73, blub, 1.1, 0.25, 1.2) + scatter(150, 74, crackle, 1.0, 0.15, 1.0)


def amb_hollow():
    x = np.zeros((int(AMB * SR), 2))
    for i, f in enumerate((230, 320, 430, 560)):
        x += hiss(81 + i, f * 0.9, f * 1.12, 3) * 0.32 * drift([1 + i, 4 - i, 5], i * 1.6, 1.0)
    return x + hiss(86, 45, 150, 2) * 0.5 + scatter(13, 87, drip, 1.2, 1.2, 3.8)


def amb_tide():
    lap = np.maximum(drift([5, 6], 0, 1.0), 0) ** 1.6
    x = hiss(91, 220, 1500, 1) * 0.45 * lap + hiss(92, 1800, 6000, 1) * 0.08 * np.roll(lap, int(0.5 * SR), 0)
    return x + hiss(93, 50, 170, 2) * 0.7 * drift([2, 3], 1, 0.5) + scatter(34, 94, blub, 0.45, 0.6) + scatter(12, 95, drip, 0.6, 1.0, 3.0)


def amb_hive():
    n = int(AMB * SR)
    t = np.arange(n) / SR
    rng = np.random.default_rng(101)
    x = np.zeros((n, 2))
    for k in range(9):
        # Whole turns a loop, so the hum has no seam.
        f = round(rng.uniform(88, 128) * AMB) / AMB
        wob = 1 + 0.6 * np.sin(TAU * round(rng.uniform(4, 40)) * t / AMB + k)
        tone = sum(np.sin(TAU * f * h * t + k * h) / h ** 1.1 for h in range(1, 9)) * wob
        side = rng.uniform(0.3, 0.7)
        x += np.stack([tone * side, tone * (1 - side)], 1)
    x = ring_filter(x, 120, 900) * 0.3
    return x * drift([1, 3, 4], 0, 0.6) + hiss(102, 45, 160, 2) * 0.4 + scatter(26, 103, chitter, 2.0, 0.7, 1.8)


def amb_space():
    """The home screen: ship hum and a little starlight."""
    x = hiss(111, 60, 190, 2) * 0.7 * drift([1, 2], 0, 0.35) + hiss(112, 500, 1800, 1) * 0.1 * drift([2, 3], 2, 0.8)
    return x + scatter(6, 113, glint, 0.32, 1.0, 4.0)


# ------------------------------------------------------------------- effects


def fit(*parts):
    """Lays sounds over each other: (sound, gain, delay)."""
    n = max(len(p[0]) + int(p[2] * SR) for p in parts)
    out = np.zeros(n)
    for x, gain, late in parts:
        i = int(late * SR)
        out[i : i + len(x)] += x * gain
    return out


def tail(x, seconds=0.35, wet=0.18, seed=5):
    """A small stone room round a sound."""
    ir = room_ir(seconds, seed, 3500).mean(1)
    out = sig.fftconvolve(x, ir) * wet * 3
    out[: len(x)] += x
    return out


def burst(seed, dur, lo, hi, fall):
    n = int(dur * SR)
    return band(np.random.default_rng(seed).standard_normal(n), lo, hi) * np.exp(-np.arange(n) / SR * fall) * adsr(n, 0.001, 0.02)


def tone(f0, f1, dur, fall, shape="sine", curve=1.0, attack=0.002):
    ph = sweep(f0, f1, dur, curve)
    n = len(ph)
    x = {"sine": lambda: np.sin(ph), "round": lambda: np.sin(ph) + 0.3 * np.sin(2 * ph) + 0.12 * np.sin(3 * ph),
        "buzz": lambda: sum(np.sin(k * ph) / k * (max(f0, f1) * k < 9000) for k in range(1, 18)),
        "hollow": lambda: sum(np.sin(k * ph) / k * (max(f0, f1) * k < 9000) for k in range(1, 18, 2))}[shape]()
    return x * np.exp(-np.arange(n) / SR * fall) * adsr(n, attack, 0.03)


def chirp(note, dur):
    """A soft, plucky synth note."""
    f = hz(note)
    return band(tone(f * 0.985, f, dur, 7, "hollow", 0.3, 0.004), None, 3200)


def crunch(seed, base, grit, dur=0.13):
    """Rock giving way: a knock, a crack and crumbs falling after."""
    rng = np.random.default_rng(seed)
    parts = [(tone(base * rng.uniform(0.92, 1.08), base * 0.55, dur, 30, "round"), 0.8, 0),
        (burst(seed, dur, grit * 0.5, grit * 2.6, 42), 0.9, 0)]
    for k in range(rng.integers(3, 6)):
        parts.append((burst(seed * 31 + k, 0.03, grit, grit * 3.4, 170), rng.uniform(0.15, 0.4), 0.035 + k * rng.uniform(0.018, 0.034)))
    return tail(fit(*parts), 0.25, 0.12)


def drill_loop():
    """The drill at work: 1.6 seconds that repeat, dry and in the middle."""
    n = int(1.6 * SR)
    t = np.arange(n) / SR
    rng = np.random.default_rng(7)
    spin = 0.62 + 0.38 * np.sin(TAU * 25 * t)
    x = sum(np.sin(TAU * 80 * k * t + 0.7 * k) / k ** 0.9 for k in range(1, 14)) * 0.4
    x = x + 0.25 * sum(np.sin(TAU * 162.5 * k * t) / k for k in range(1, 9))
    grit = ring_filter(rng.standard_normal(n), 700, 2600, 2)
    chew = 0.5 + 0.5 * np.sin(TAU * 12.5 * t) ** 2
    return ring_filter(x * spin + grit * 1.5 * spin * chew, 110, 3800, 1)


SFX = {}


def sfx(level, name=None):
    """An effect and how loud its loudest point is, in decibels."""
    def keep(fn):
        SFX[name or fn.__name__] = (level, fn)
        return fn
    return keep


for v in range(4):
    sfx(-17, "dig_rock_%d" % v)(lambda v=v: crunch(200 + v, 150, 900))
    sfx(-18, "dig_soft_%d" % v)(lambda v=v: crunch(210 + v, 210, 480, 0.11))
    sfx(-15, "dig_hard_%d" % v)(lambda v=v: fit((crunch(220 + v, 105, 1700, 0.15), 1, 0), (clank(80 + v, 0.16, 2.2), 0.45, 0)))
sfx(-19, "drill")(drill_loop)


@sfx(-21)
def ore():
    """A quick two-note synth chirp."""
    return tail(fit((chirp(79, 0.05), 0.8, 0), (chirp(86, 0.1), 1, 0.05)), 0.12, 0.08)


@sfx(-18)
def amber():
    """The ore chirp's richer cousin: four notes up, just as quick."""
    return tail(fit(*[(chirp(n, 0.05 if i < 3 else 0.16), 0.8 + 0.07 * i, i * 0.045) for i, n in enumerate((79, 83, 86, 91))]), 0.2, 0.12)


@sfx(-6)
def wake():
    """A nest stirring: a groan in the rock, then the brood's shriek."""
    groan = tone(150, 46, 0.95, 2.6, "buzz", 0.8, 0.02)
    t = np.arange(len(groan)) / SR
    shriek = tone(620, 1250, 0.34, 5, "buzz", 0.5, 0.02) * (0.6 + 0.4 * np.sin(TAU * 34 * np.arange(int(0.34 * SR)) / SR))
    return tail(fit((band(groan * (0.75 + 0.25 * np.sin(TAU * 17 * t)), None, 1500), 1, 0), (tom(38, 0.6), 0.9, 0),
        (band(shriek, 500, 4500), 0.3, 0.14), (burst(301, 0.6, 200, 1200, 7), 0.35, 0)), 0.9, 0.22)


@sfx(-13)
def connect():
    return tail(fit((tone(220, 640, 0.32, 5, "buzz", 0.7, 0.03), 0.6, 0), (burst(302, 0.32, 300, 1600, 9), 0.7, 0), (tone(440, 880, 0.12, 14, "round"), 0.5, 0.22)), 0.5)


@sfx(-9)
def cleared():
    parts = [(marimba(n, 0.7), 0.9, i * 0.1) for i, n in enumerate((72, 76, 79, 84))]
    parts += [(bell(n + 12, 1.6, 0.6), 0.35, 0.1 * i) for i, n in enumerate((72, 76, 79, 84))]
    return tail(fit(*parts, (keys(60, 1.4), 0.5, 0.3), (keys(67, 1.4), 0.4, 0.3)), 0.9, 0.22)


@sfx(-17)
def shot():
    return tail(fit((tone(900, 210, 0.09, 26, "hollow", 0.6), 0.6, 0), (burst(303, 0.05, 1800, 7000, 90), 0.8, 0), (tone(210, 80, 0.07, 32), 0.7, 0)), 0.2, 0.1)


@sfx(-17)
def shot_gun():
    return tail(fit((tone(520, 120, 0.11, 24, "hollow", 0.6), 0.7, 0), (burst(304, 0.07, 900, 5000, 60), 0.8, 0), (tone(150, 60, 0.1, 26), 0.8, 0)), 0.25, 0.12)


@sfx(-15)
def zap():
    rng = np.random.default_rng(305)
    n = int(0.2 * SR)
    jag = np.repeat(rng.uniform(500, 2600, 60), n // 60 + 1)[:n]
    arc = np.sign(np.sin(np.cumsum(TAU * jag / SR))) * np.exp(-np.arange(n) / SR * 17)
    return tail(fit((band(arc, 700, 7000), 0.6, 0), (burst(306, 0.2, 2500, 10000, 24), 0.7, 0), (tone(120, 90, 0.18, 14, "buzz"), 0.35, 0)), 0.3, 0.15)


@sfx(-14)
def flame():
    n = int(0.42 * SR)
    t = np.arange(n) / SR
    x = band(np.random.default_rng(307).standard_normal(n), 140, 2400, 1) * np.sin(np.pi * (t / t[-1]) ** 0.55) ** 1.2
    return tail(x * (0.75 + 0.25 * np.sin(TAU * 23 * t)) + 0.5 * burst(308, 0.42, 60, 260, 6), 0.3, 0.1)


@sfx(-14)
def lure():
    chirp = tone(880, 1320, 0.09, 12, "round", 0.6)
    return tail(fit(*[(chirp, 1 - 0.12 * i, i * 0.16) for i in range(3)]), 0.6, 0.25)


@sfx(-23)
def freeze():
    """A gust of frosty wind through the tunnel, and rime creeping after it."""
    n = int(1.7 * SR)
    t = np.arange(n) / SR
    rng = np.random.default_rng(309)
    # The gust: slow in, slower out, its pitch rising and sinking with it.
    gust = np.sin(np.pi * (t / t[-1]) ** 0.7) ** 1.6
    air = rng.standard_normal(n)
    low, high = band(air, 260, 620), band(air, 620, 1500)
    wind = low * (1 - 0.6 * gust) + high * gust * 0.8
    # A faint whistle inside it, wavering, never quite a note.
    slow = band(rng.standard_normal(n), None, 5)
    slow /= np.abs(slow).max()
    drift = 820 * 2 ** (0.35 * gust + 0.12 * slow)
    breath = band(rng.standard_normal(n), None, 40)
    whistle = np.sin(TAU * np.cumsum(drift) / SR) * breath / np.abs(breath).max()
    rime = np.zeros(n)
    for _ in range(26):
        i = int(rng.uniform(0.45, 1.45) * SR)
        c = burst(int(rng.integers(1e6)), 0.02, 1800, 4200, 190) * rng.uniform(0.2, 1)
        rime[i : i + len(c)] += c[: n - i]
    x = wind / wind.std() + 0.5 * whistle / whistle.std() + 0.22 * band(air, 2500, 5000) / 0.3 + 1.3 * rime / np.abs(rime).max()
    return tail(x * gust * adsr(n, 0.05, 0.4), 0.7, 0.2)


@sfx(-17)
def mend():
    return tail(fit((tone(560, 840, 0.16, 7, "round", 1, 0.02), 0.8, 0), (tone(840, 1120, 0.18, 8, "round", 1, 0.02), 0.6, 0.12)), 0.4)


@sfx(-15)
def die():
    """A sleeper popping, with a bit of a squeak."""
    return tail(fit((tone(620, 110, 0.13, 17, "round", 0.7), 0.9, 0), (burst(311, 0.12, 400, 2600, 32), 0.6, 0.01), (tone(1300, 500, 0.06, 30), 0.25, 0)), 0.3, 0.14)


@sfx(-9)
def hull():
    return tail(fit((clank(50, 0.5, 0.7), 1, 0), (tom(34, 0.45), 1, 0), (burst(312, 0.2, 300, 3000, 24), 0.5, 0)), 0.5, 0.2)


@sfx(-14)
def devhit():
    return tail(fit((clank(68, 0.2, 1.6), 0.9, 0), (burst(313, 0.08, 700, 4000, 60), 0.6, 0)), 0.25, 0.1)


@sfx(-5)
def boom():
    return tail(fit((tone(110, 28, 0.8, 5, "round", 0.5), 1.1, 0), (burst(314, 0.9, 50, 900, 6), 0.9, 0), (burst(315, 0.12, 900, 6000, 40), 0.5, 0),
        *[(burst(316 + k, 0.06, 500, 2500, 80), 0.25, 0.25 + 0.09 * k) for k in range(6)]), 1.1, 0.25)


@sfx(-8)
def lava():
    rng = np.random.default_rng(320)
    n = int(1.4 * SR)
    t = np.arange(n) / SR
    roar = band(rng.standard_normal(n), 60, 700, 1) * np.sin(np.pi * (t / t[-1]) ** 0.4) ** 1.1
    parts = [(roar, 1.1, 0), (tone(70, 34, 1.3, 2, "buzz", 1, 0.05), 0.5, 0)]
    parts += [(blub(rng), rng.uniform(0.3, 0.7), rng.uniform(0.1, 1.2)) for _ in range(16)]
    return tail(fit(*parts), 0.8, 0.18)


@sfx(-11)
def lost():
    return tail(fit((tone(392, 370, 0.16, 5, "hollow", 1, 0.01), 0.6, 0), (tone(311, 294, 0.16, 5, "hollow", 1, 0.01), 0.6, 0.16), (tone(233, 90, 0.5, 4, "hollow", 1.4, 0.01), 0.7, 0.32)), 0.5, 0.2)


def water(seed, dur, lo, hi):
    n = int(dur * SR)
    t = np.linspace(0, 1, n)
    x = np.random.default_rng(seed).standard_normal(n)
    return (band(x, lo, hi, 1) * np.sin(np.pi * t ** 0.6) ** 1.3) + 0.3 * band(x, hi, hi * 3, 1) * np.sin(np.pi * t ** 1.4) ** 3


@sfx(-17)
def tide():
    return tail(water(321, 1.2, 140, 900), 0.8, 0.2)


@sfx(-7)
def surge():
    rng = np.random.default_rng(322)
    return tail(fit((water(323, 1.8, 90, 1100), 1, 0), (tone(75, 36, 1.4, 2, "round", 1, 0.1), 0.6, 0),
        *[(blub(rng), 0.35, rng.uniform(0.4, 1.6)) for _ in range(12)]), 1.0, 0.22)


@sfx(-13)
def drown():
    rng = np.random.default_rng(324)
    return tail(fit(*[(blub(rng), 0.9 - 0.12 * k, 0.1 * k) for k in range(6)], (tone(420, 130, 0.5, 5, "round"), 0.4, 0)), 0.5, 0.2)


@sfx(-13)
def scan():
    """A sonar ping and its answer."""
    ping = tone(980, 940, 0.7, 5.5, "sine", 1, 0.004)
    return tail(fit((tone(480, 1500, 0.28, 6, "sine", 0.8, 0.03), 0.6, 0), (ping, 0.8, 0.2), (ping, 0.25, 0.52)), 1.2, 0.3)


@sfx(-10)
def upgrade():
    return tail(fit(*[(keys(n, 1.0, 1.2), 0.5, i * 0.07) for i, n in enumerate((64, 71, 76))], *[(bell(n, 1.4), 0.35, 0.07 * i) for i, n in enumerate((76, 83, 88))]), 0.7, 0.2)


@sfx(-7)
def liftoff():
    n = int(1.9 * SR)
    t = np.arange(n) / SR
    rise = (t / t[-1]) ** 0.8
    whine = tone(70, 330, 1.9, 0.3, "buzz", 1.2, 0.2)
    return tail(fit((band(np.random.default_rng(325).standard_normal(n), 80, 1200, 1) * rise * adsr(n, 0.05, 0.3), 1, 0), (band(whine, None, 1800), 0.35, 0), (clank(45, 0.5, 0.6), 0.5, 0)), 0.6, 0.15)


@sfx(-18)
def beep():
    """A button: a soft wooden tick with a note in it."""
    return fit((marimba(81, 0.12), 0.8, 0), (burst(326, 0.012, 2000, 7000, 300), 0.5, 0))


@sfx(-13)
def built():
    return tail(fit((clank(57, 0.25, 1.4), 0.8, 0), (burst(327, 0.05, 800, 4000, 70), 0.6, 0), (tone(330, 495, 0.12, 12, "round"), 0.5, 0.07)), 0.3, 0.12)


@sfx(-13)
def fill():
    return tail(fit(*[(burst(330 + k, 0.09, 160, 1500, 36), 0.9 - 0.12 * k, 0.045 * k) for k in range(6)]), 0.3, 0.12)


@sfx(-7)
def shock():
    return tail(fit((tone(95, 34, 0.7, 5, "buzz", 0.6), 0.8, 0), (tone(1500, 180, 0.4, 8, "hollow", 0.5), 0.35, 0.01), (burst(340, 0.5, 200, 3000, 10), 0.6, 0)), 0.9, 0.22)


@sfx(-22)
def spark():
    return fit((burst(341, 0.03, 3500, 11000, 150), 1, 0), (tone(2400, 1200, 0.03, 90), 0.4, 0))


@sfx(-13)
def lull():
    return tail(fit(*[(keys(n, 1.3, 0.5), 0.6, 0.28 * i) for i, n in enumerate((67, 64, 60))]), 1.0, 0.25)


@sfx(-13)
def count():
    return tail(fit((tone(660, 655, 0.13, 13, "hollow"), 0.6, 0), (bell(88, 0.4, 0.4), 0.3, 0), (kick(60, 1, 0.16), 0.5, 0)), 0.3, 0.12)


@sfx(-11)
def count_last():
    return tail(fit((tone(990, 985, 0.24, 8, "hollow"), 0.6, 0), (bell(95, 0.7, 0.4), 0.3, 0), (kick(60, 1, 0.16), 0.5, 0)), 0.4, 0.15)


@sfx(-3)
def engine():
    n = int(4.2 * SR)
    t = np.arange(n) / SR
    env = np.minimum(1, (t / 0.7) ** 1.3) * np.minimum(1, ((4.2 - t) / 2.6)) ** 1.6
    rng = np.random.default_rng(342)
    roar = band(rng.standard_normal(n), 45, 420, 1) * 1.4 + band(rng.standard_normal(n), 500, 3200, 1) * 0.45
    flutter = 0.8 + 0.2 * ring_filter(rng.standard_normal(n), 6, 24) * 3
    return tail(fit((roar * env * np.clip(flutter, 0.3, 1.5), 1, 0), (tone(48, 170, 4.2, 0.2, "buzz", 1.3, 0.3) * env, 0.3, 0), (tom(30, 0.9), 0.8, 0)), 1.2, 0.2)


@sfx(-11)
def descend():
    """The rig coming in on its engines: a roar that swells to the pad, 2.4 s."""
    n = int(2.6 * SR)
    t = np.arange(n) / SR
    env = np.minimum(1, t / 0.5) * (0.45 + 0.55 * np.clip(t / 2.2, 0, 1)) * np.clip((2.58 - t) / 0.22, 0, 1)
    rng = np.random.default_rng(351)
    roar = band(rng.standard_normal(n), 50, 420, 1) * 1.3 + band(rng.standard_normal(n), 500, 2600, 1) * 0.4
    return tail(fit((roar * env, 1, 0), (tone(210, 66, 2.6, 0.1, "buzz", 0.7, 0.3) * env, 0.22, 0)), 0.5, 0.15)


@sfx(-9)
def touchdown():
    """Feet on rock: a thud, the legs taking it, and a hiss of steam."""
    return tail(fit((tom(33, 0.6), 1, 0), (burst(352, 0.25, 80, 900, 14), 0.7, 0), (clank(48, 0.35), 0.4, 0.03), (burst(353, 0.5, 2500, 8000, 7), 0.12, 0.16)), 0.6, 0.16)


@sfx(-7)
def pod():
    n = int(1.9 * SR)
    t = np.arange(n) / SR
    env = np.minimum(1, t / 0.06) * np.minimum(1, (1.9 - t) / 1.5) ** 1.5
    x = band(np.random.default_rng(343).standard_normal(n), 200, 2600, 1) * env
    return tail(fit((x, 1, 0), (tone(150, 620, 1.9, 1, "round", 0.8, 0.05) * env, 0.3, 0), (clank(55, 0.4), 0.6, 0)), 0.8, 0.2)


@sfx(-21)
def tick():
    return fit((marimba(91, 0.05), 0.7, 0), (burst(344, 0.008, 3000, 9000, 400), 0.6, 0))


@sfx(-12)
def tally():
    return tail(fit((marimba(79, 0.4), 0.8, 0), (marimba(86, 0.5), 0.8, 0.06), (bell(98, 0.6, 0.4), 0.2, 0.06)), 0.4, 0.15)


@sfx(-9)
def ding():
    return tail(fit(*[(bell(n, 1.8, 0.8), 0.6, 0.09 * i) for i, n in enumerate((83, 88, 95))], (keys(64, 1.4), 0.4, 0), (keys(71, 1.4), 0.35, 0.09)), 0.9, 0.22)


@sfx(-16)
def spit():
    return tail(fit((tone(300, 720, 0.09, 20, "round", 0.5), 0.7, 0), (burst(345, 0.12, 700, 3600, 32), 0.7, 0.02)), 0.25, 0.1)


# Things heard now and then, some way off in the rock.
def far(x, seed, cut=1500):
    x = np.concatenate([x, np.zeros(int(0.1 * SR))])
    ir = room_ir(2.6, seed, 2500)
    wet = np.stack([sig.fftconvolve(band(x, 60, cut), ir[:, c]) for c in range(2)], 1)
    lean = 0.22 * np.sin(seed * 2.4)
    dry = np.concatenate([band(x, None, cut), np.zeros(len(wet) - len(x))])
    return (wet * 1.5 + 0.35 * dry[:, None]) * np.array([1 - lean, 1 + lean])


def creak(seed):
    rng = np.random.default_rng(seed)
    n = int(rng.uniform(0.9, 1.5) * SR)
    t = np.linspace(0, 1, n)
    rate = np.cumsum((24 + 40 * np.sin(np.pi * t) * rng.uniform(0.7, 1.3)) / SR)
    pulse = (np.diff(np.floor(rate), prepend=0) > 0).astype(float)
    x = np.zeros(n)
    for f in rng.uniform(140, 900, 5):
        b, a = sig.iirpeak(f, 28, fs=SR)
        x += sig.lfilter(b, a, pulse)
    return x * np.sin(np.pi * t) ** 0.6


def pebbles(seed):
    rng = np.random.default_rng(seed)
    parts, at, gap = [], 0.0, rng.uniform(0.1, 0.16)
    for k in range(rng.integers(6, 11)):
        parts.append((clank(int(rng.integers(66, 82)), 0.08, 3.5), 0.9 ** k * rng.uniform(0.5, 1), at))
        at += gap
        gap *= rng.uniform(0.7, 0.95)
    return fit(*parts)


def some(seed, make, count, spread):
    rng = np.random.default_rng(seed)
    return fit(*[(make(rng), rng.uniform(0.4, 1), rng.uniform(0, spread)) for _ in range(count)])


for v in range(3):
    sfx(-22, "far_creak_%d" % v)(lambda v=v: far(creak(400 + v), 400 + v))
    sfx(-23, "far_pebbles_%d" % v)(lambda v=v: far(pebbles(410 + v), 410 + v, 3000))
    sfx(-24, "far_drip_%d" % v)(lambda v=v: far(some(420 + v, drip, 2 + v, 0.7), 420 + v, 4000))
    sfx(-23, "far_ice_%d" % v)(lambda v=v: far(fit((creak(430 + v)[::2], 0.6, 0), (some(433 + v, crackle, 9, 0.4), 1.4, 0)), 430 + v, 5000))
    sfx(-21, "far_blub_%d" % v)(lambda v=v: far(some(440 + v, blub, 7, 0.8), 440 + v))
    sfx(-25, "far_chitter_%d" % v)(lambda v=v: far(some(450 + v, chitter, 2, 0.5), 450 + v, 3500))


# ------------------------------------------------------------------- writing

# How loud each loop is on average, in decibels. The dig layers are balanced
# against each other here, so the game plays them all at full.
MUSIC = {"home": (home, -27.5), "dig_base": (dig_base, -27.0), "dig_groove": (dig_groove, -26.0), "dig_danger": (dig_danger, -24.0),
    "dig_boss": (dig_boss, -25.5), "color_iron": (color_iron, -28.0), "color_ice": (color_ice, -29.0), "color_lava": (color_lava, -28.0),
    "color_hollow": (color_hollow, -29.5), "color_tide": (color_tide, -28.0), "color_hive": (color_hive, -28.5)}
AMBIENCE = {"iron": (amb_iron, -37.0), "ice": (amb_ice, -39.0), "lava": (amb_lava, -36.0), "hollow": (amb_hollow, -37.0),
    "tide": (amb_tide, -36.0), "hive": (amb_hive, -38.0), "space": (amb_space, -41.0)}


def even(x):
    """Both sides equally loud, taken over the whole sound."""
    side = np.sqrt((x ** 2).mean(0))
    return x * np.sqrt(side.prod()) / side


def write_ogg(path, x, quality):
    peak = np.abs(x).max()
    if peak > 0.95:
        x = x * 0.95 / peak
    # In pieces: the encoder cannot take a long loop in one go.
    with sf.SoundFile(path, "w", SR, x.shape[1], "VORBIS", format="OGG", compression_level=1.0 - quality) as f:
        for i in range(0, len(x), 4096):
            f.write(x[i : i + 4096])


def render(job):
    kind, name = job
    if kind == "music":
        make, level = MUSIC[name]
        x = make()
        x = even(ring_filter(x, 32))
        x *= db(level) / np.sqrt((x ** 2).mean())
        write_ogg(os.path.join(OUT, "music", name + ".ogg"), x, 0.35)
    elif kind == "ambience":
        make, level = AMBIENCE[name]
        x = even(make())
        x *= db(level) / np.sqrt((x ** 2).mean())
        write_ogg(os.path.join(OUT, "ambience", name + ".ogg"), x, 0.2)
    else:
        level, make = SFX[name]
        x = make()
        if name != "drill":
            loud = np.nonzero(np.abs(x).reshape(len(x), -1).max(1) > np.abs(x).max() * 0.0012)[0]
            x = x[: loud[-1] + 1].copy()
            end = min(len(x), int(0.02 * SR))
            x[-end:] *= np.linspace(1, 0, end).reshape([-1] + [1] * (x.ndim - 1))
        x = x * db(level) / np.abs(x).max()
        if x.ndim == 2:
            write_ogg(os.path.join(OUT, "sfx", name + ".ogg"), even(x), 0.2)
        else:
            sf.write(os.path.join(OUT, "sfx", name + ".wav"), x, SR, subtype="PCM_16")
    return "%s/%s  %.1f s" % (kind, name, len(x) / SR)


def main():
    want = set(sys.argv[1:])
    jobs = [("music", n) for n in MUSIC] + [("ambience", n) for n in AMBIENCE] + [("sfx", n) for n in SFX]
    if want:
        jobs = [j for j in jobs if j[0] in want or j[1] in want]
    for kind in ("music", "ambience", "sfx"):
        os.makedirs(os.path.join(OUT, kind), exist_ok=True)
    with multiprocessing.Pool() as pool:
        for line in pool.imap_unordered(render, jobs):
            print(line, flush=True)


if __name__ == "__main__":
    main()
