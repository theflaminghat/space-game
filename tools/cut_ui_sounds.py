#!/usr/bin/env python3
"""Cut, clean and vary the menu sounds in sounds/ from the take in models/, for 'Kardashev'.

The .wav files ARE committed — nobody needs ffmpeg or scipy to run or build the game. This only
has to run if the source take is replaced or the treatment changes, and it prints what it found
and what it wrote, so the claims the game is built on can be checked rather than believed:

    tools/cut_ui_sounds.py

── What is in the take ──

freesound_community-menu-select-sound-100466.mp3 is 3.768 s of somebody using a menu. There are
seven hits in it and two sounds. Six of the hits are the same 523 Hz waveform and the seventh,
at 1.624 s, is another an octave below at 262 Hz.

The table below is what says so. It reports each run of sound with its four strongest partials
and its best-lag correlation against the first one: the repeats come back at 0.99 or better, the
same waveform arriving at a different moment, and the low one at well under half that. (It prints
six runs rather than seven because the fourth and fifth overlap — the envelope dips but does not
reach silence between them — which the 180 ms length of that run gives away against ~100 ms for
every other.) The right channel carries the same hits a shade quieter, with nothing hidden in it,
so everything here is cut from the left.

── Variations ──

Every press used to play one file at one pitch, and a sound heard identically a thousand times
is the one that wears first. So each role has four, and ui_sound.gd plays them in a random order
that never repeats one twice running, each at the pitch the UI's harmony gives it (ui_harmony.gd:
a just-tuned chord progression, its dissonances always resolved). They are the take's two
sounds varied, not new sounds:

    sounds/ui_move_1..4.wav    523 Hz — four separate hits of the repeated blip, which is to say
                               four real takes of it, each also given one of the treatments below
    sounds/ui_select_1..4.wav  262 Hz — the one low hit, four ways

The treatments are small on purpose — the same blip on a different day, not a different blip:

    1  as it is
    2  tighter: the decay a fifth shorter
    3  softer: a 3 ms rounded attack instead of a click, and the decay 15 % longer
    4  brighter: a faint second harmonic, 16 dB under the fundamental and dying away faster

Envelope and overtone, not EQ, because there is nothing for EQ to work on: both blips are close
to pure sine tones, the second harmonic 30 dB down and nothing measurable above it. Filtering was
tried first, and the "darker" and "brighter" copies came out with the same spectral centroid as
the plain one, to the hertz. The brighter one makes its harmonic by waveshaping (x + a·x²), which
on a decaying sine gives a second harmonic whose envelope is the square of the blip's — so it
dies twice as fast, as a struck thing's overtones do.

── What is cleaned ──

Measured on the files this replaced, which were cut and normalised and nothing else:

    the start   ui_move began 16 ms early, on a smear at -50 dBFS ahead of the attack. The take's
                silence is digital zero, so that was not hiss in the room: it was mp3 pre-echo,
                the coder's quantisation noise smeared back in front of a sharp transient, and
                it made the click late as well as dirty. Each cut now starts half a millisecond
                before the attack.
    the tail    both were cut at 122 ms while still ringing at -46 dBFS and faded over 8 ms, so
                every one stopped rather than decayed. Each now runs on until its decay is 54 dB
                down and fades over the last 15 ms of it.
    the bottom  a DC offset (+0.0015 in ui_move) and anything under 40 Hz, removed with a
                zero-phase high-pass.
    the top     a gentle 14 kHz low-pass for the coder's sizzle.

Then normalised to -3 dBFS peak and written as 16-bit with a whisper of TPDF dither, so the
quiet end of the tail is not truncation steps. The .import files keep them uncompressed: the
importer's default is QOA, which is lossy, and grain in a decaying tail is exactly the thing
this is cleaning up. They are 10 KB each.
"""
import os
import subprocess
import sys
import wave

import numpy as np
from scipy import signal

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "models", "freesound_community-menu-select-sound-100466.mp3")
OUT_DIR = os.path.join(ROOT, "sounds")
SR = 48000

## The 523 Hz hits used for MOVE: the first four, which stand clear of each other. (The fifth
## and sixth overlap, so neither has a tail of its own.) Approximate onsets in seconds; the
## attack is found exactly within a few ms of each.
MOVE_HITS = [0.035, 0.907, 1.071, 1.225]
## The 262 Hz hit, the only one, used for SELECT (and BACK, which is SELECT pitched down).
SELECT_HIT = 1.624
## Each hit is cut no further than this, or the next hit's onset, whichever is first.
MAX_LEN_S = 0.30

## The four treatments, in variant order (see the module docstring).
TREATMENTS = [
    {},
    {"decay": 0.8},
    {"decay": 1.15, "attack_ms": 3.0},
    {"harmonic_db": -16.0},
]

PEAK_DBFS = -3.0
ATTACK_DB = -30.0         # the attack is the first sample within this of the cut's peak
PREROLL_MS = 0.5          # kept ahead of the attack, faded in
TAIL_DB = -54.0           # the decay is followed until its envelope is this far below the peak
TAIL_FADE_MS = 15.0
HIGHPASS_HZ = 40.0
LOWPASS_HZ = 14000.0
DECAY_DB_PER_MS = 0.44    # the blips' own decay rate, read off their envelopes

## A hit is any run of 1 ms blocks above this, and runs closer together than the gap are one hit.
ONSET_DBFS = -70.0
GAP_MS = 8


def decode(path):
    """The take as (left channel, sample rate), via ffmpeg."""
    tmp = os.path.join(OUT_DIR, ".decoded.wav")
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", path, "-ar", str(SR),
                    "-c:a", "pcm_s16le", tmp], check=True)
    with wave.open(tmp) as w:
        sr = w.getframerate()
        a = np.frombuffer(w.readframes(w.getnframes()), dtype="<i2").astype(np.float64) / 32768.0
    os.remove(tmp)
    return a[0::2], sr


def alike(ref, x):
    """Best-lag normalised correlation: 1.0 is the same waveform, whenever it starts.

    A plain dot product is no use here. These are ~500 Hz tones, so two copies of one that are
    half a period out of step correlate at -1 and a quarter period out at 0 — which says
    everything about where the window landed and nothing about what is in it.
    """
    a = ref / (np.linalg.norm(ref) + 1e-12)
    b = x / (np.linalg.norm(x) + 1e-12)
    return float(np.abs(np.correlate(a, b, "full")).max())


def partials(x, sr, n=4):
    """The n strongest, at least 40 Hz apart — enough to tell one blip from another."""
    sp = np.abs(np.fft.rfft(x * np.hanning(len(x))))
    f = np.fft.rfftfreq(len(x), 1.0 / sr)
    out = []
    for i in np.argsort(sp)[::-1]:
        if all(abs(f[i] - u) > 40 for u in out):
            out.append(f[i])
        if len(out) == n:
            break
    return out


def hits_in(ch, sr):
    """Every run of sound in the take, as (start, end) in 1 ms blocks."""
    blk = sr // 1000
    loud = np.abs(ch[:len(ch) // blk * blk]).reshape(-1, blk).max(axis=1) > 10 ** (ONSET_DBFS / 20)
    hits, i = [], 0
    while i < len(loud):
        if loud[i]:
            j = i
            while j < len(loud) and loud[j]:
                j += 1
            if j - i > 5:
                if hits and i - hits[-1][1] < GAP_MS:
                    hits[-1] = (hits[-1][0], j)
                else:
                    hits.append((i, j))
            i = j
        else:
            i += 1
    return hits


def report(ch, sr):
    """Print every hit in the take, and how alike it is to the first one."""
    blk = sr // 1000
    hits = hits_in(ch, sr)
    print("%d hits in %s" % (len(hits), os.path.basename(SRC)))
    ref = None
    for i, j in hits:
        x = ch[i * blk:j * blk]
        if ref is None:
            ref = x
        print("  %.3f - %.3f s  %3d ms  partials %s  alike as first %.2f" % (
            i / 1000.0, j / 1000.0, j - i,
            " ".join("%5.0f" % p for p in partials(x, sr)), alike(ref, x)))
    return [i / 1000.0 for i, _ in hits]


def envelope_db(x, sr, ms=2.0):
    """RMS envelope in dB, one value per sample (a moving window of `ms`)."""
    n = max(1, int(sr * ms / 1000.0))
    p = np.convolve(x * x, np.ones(n) / n, mode="same")
    return 10.0 * np.log10(p + 1e-20)


def treat(x, sr, t):
    """Apply one treatment (see TREATMENTS) to a cut that starts at its attack."""
    y = x.copy()
    ms = np.arange(len(y)) * 1000.0 / sr
    if "decay" in t:
        # The blip already falls DECAY_DB_PER_MS; this changes the rate so it takes `decay` of the
        # time.  Slowing it raises a tail that is clean down to the take's digital silence.
        extra = DECAY_DB_PER_MS * (1.0 / t["decay"] - 1.0)
        y *= 10.0 ** (-extra * ms / 20.0)
    if "attack_ms" in t:
        n = max(1, int(sr * t["attack_ms"] / 1000.0))
        y[:n] *= np.sin(np.linspace(0.0, np.pi / 2.0, n)) ** 2
    if "harmonic_db" in t:
        # x + a·x²: a second harmonic, enveloped by the square of the blip's, so it fades first.
        # x² also carries a DC term, which the high-pass takes out.
        peak = max(np.abs(y).max(), 1e-9)
        a = 2.0 * (10.0 ** (t["harmonic_db"] / 20.0)) / peak
        y = y + a * y * y
        y = signal.sosfiltfilt(signal.butter(2, HIGHPASS_HZ, "highpass", fs=sr, output="sos"), y)
    return y


def clean(ch, sr, t_guess, t_next, treatment):
    """Cut the hit near `t_guess` (ending before `t_next`), clean it, and apply `treatment`."""
    a = max(0, int((t_guess - 0.02) * sr))
    b = min(len(ch), int(min(t_next - 0.002, t_guess + MAX_LEN_S) * sr))
    x = ch[a:b].copy()
    # The bottom: DC and rumble, zero-phase so the attack is not smeared.
    x -= x.mean()
    x = signal.sosfiltfilt(signal.butter(2, HIGHPASS_HZ, "highpass", fs=sr, output="sos"), x)
    # The start: from just before the attack, which drops the pre-echo ahead of it.
    peak = np.abs(x).max()
    attack = int(np.argmax(np.abs(x) > peak * 10 ** (ATTACK_DB / 20.0)))
    start = max(0, attack - int(sr * PREROLL_MS / 1000.0))
    x = x[start:]
    x = treat(x, sr, treatment)
    # The top.
    x = signal.sosfiltfilt(signal.butter(2, LOWPASS_HZ, "lowpass", fs=sr, output="sos"), x)
    # The tail: on until the decay is TAIL_DB down, then faded, rather than cut while ringing.
    env = envelope_db(x, sr)
    top = env.max()
    loud = np.nonzero(env > top + TAIL_DB)[0]
    end = min(len(x), int(loud[-1]) + 1) if len(loud) else len(x)
    x = x[:end]
    fi = max(1, int(sr * PREROLL_MS / 1000.0))
    fo = min(len(x) // 2, int(sr * TAIL_FADE_MS / 1000.0))
    x[:fi] *= 0.5 - 0.5 * np.cos(np.linspace(0.0, np.pi, fi))
    x[-fo:] *= 0.5 + 0.5 * np.cos(np.linspace(0.0, np.pi, fo))
    x *= (10 ** (PEAK_DBFS / 20.0)) / max(np.abs(x).max(), 1e-9)
    return x


def write(name, x, sr, rng):
    """16-bit mono, with one LSB of TPDF dither."""
    lsb = 1.0 / 32768.0
    d = (rng.random(len(x)) - rng.random(len(x))) * lsb
    q = np.clip(np.round((x + d) * 32767.0), -32768, 32767).astype("<i2")
    path = os.path.join(OUT_DIR, name)
    with wave.open(path, "w") as o:
        o.setnchannels(1)
        o.setsampwidth(2)
        o.setframerate(sr)
        o.writeframes(q.tobytes())


def centroid(x, sr):
    """Spectral centroid in Hz: where a sound's brightness sits. Correlation cannot see a change
    of tone — a darker copy of a blip is still the same waveform — and this can."""
    sp = np.abs(np.fft.rfft(x * np.hanning(len(x)))) ** 2
    f = np.fft.rfftfreq(len(x), 1.0 / sr)
    return float((sp * f).sum() / max(sp.sum(), 1e-20))


def describe(name, x, sr, ref):
    env = envelope_db(x, sr, 5.0)
    print("  wrote %-15s %5.1f ms  partials %s  centroid %4.0f Hz  alike as variant 1 %.2f  end %4.0f dB" % (
        name, len(x) * 1000.0 / sr, " ".join("%4.0f" % p for p in partials(x, sr, 3)),
        centroid(x, sr), alike(ref, x), env[-int(sr * 0.002)] - env.max()))


def main():
    if not os.path.exists(SRC):
        sys.exit("no source take at %s" % SRC)
    os.makedirs(OUT_DIR, exist_ok=True)
    ch, sr = decode(SRC)
    onsets = report(ch, sr)
    rng = np.random.default_rng(20261201)   # the dither, so a rerun writes the same bytes

    def next_after(t):
        later = [o for o in onsets if o > t + 0.01]
        return later[0] if later else len(ch) / sr

    print("move, from four takes of the 523 Hz blip:")
    ref = None
    for i, t in enumerate(MOVE_HITS):
        x = clean(ch, sr, t, next_after(t), TREATMENTS[i])
        ref = x if ref is None else ref
        write("ui_move_%d.wav" % (i + 1), x, sr, rng)
        describe("ui_move_%d.wav" % (i + 1), x, sr, ref)
    print("select, from the one 262 Hz hit, four ways:")
    ref = None
    for i, tr in enumerate(TREATMENTS):
        x = clean(ch, sr, SELECT_HIT, next_after(SELECT_HIT), tr)
        ref = x if ref is None else ref
        write("ui_select_%d.wav" % (i + 1), x, sr, rng)
        describe("ui_select_%d.wav" % (i + 1), x, sr, ref)


if __name__ == "__main__":
    main()
