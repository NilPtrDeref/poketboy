#!/usr/bin/env python3
"""Regenerates every WAV in src/assets/sounds. Usage: python3 tools/generate_sounds.py

Everything is built from three pieces: pitched tones, filtered noise, and `mix`, which layers clips at given times.
"""
import math
import random
import struct
import wave
from pathlib import Path

OUT = Path(__file__).resolve().parent.parent / "src" / "assets" / "sounds"
RATE = 22050
rng = random.Random(11)

SHAPES = {
    "sine": lambda p: math.sin(math.tau * p),
    "triangle": lambda p: 4 * abs(p % 1 - 0.5) - 1,
    "square": lambda p: 0.6 if p % 1 < 0.5 else -0.6,
    "bell": lambda p: 0.7 * math.sin(math.tau * p) + 0.25 * math.sin(math.tau * p * 2.76) + 0.12 * math.sin(math.tau * p * 5.4),
    "organ": lambda p: 0.6 * math.sin(math.tau * p) + 0.25 * math.sin(math.tau * p * 2) + 0.15 * math.sin(math.tau * p * 3),
    "brass": lambda p: sum(math.sin(math.tau * p * k) / k for k in range(1, 7)) * 0.5,
}


def tone(freq, seconds, shape="sine", volume=1.0, attack=0.004, decay=4.0, end=None, vibrato=0.0):
    """`decay` is how sharply it dies away, and `end` is a pitch to slide to."""
    count, out, phase, draw = int(seconds * RATE), [], 0.0, SHAPES[shape]
    for i in range(count):
        t = i / count
        pitch = freq * ((end or freq) / freq) ** t * (1 + vibrato * math.sin(math.tau * 6 * i / RATE))
        phase += pitch / RATE
        level = min(1, i / (attack * RATE + 1)) * math.exp(-decay * t) * min(1, (count - i) / (0.004 * RATE))
        out.append(draw(phase) * level * volume)
    return out


def noise(seconds, low, high=None, volume=1.0, attack=0.004, decay=4.0):
    """Hiss around a pitch that slides from `low` to `high`."""
    count, out, band, slow = int(seconds * RATE), [], 0.0, 0.0
    for i in range(count):
        t = i / count
        cutoff = 2 * math.sin(math.pi * min(0.24, low * ((high or low) / low) ** t / RATE))
        slow += cutoff * band
        band += cutoff * (rng.uniform(-1, 1) - slow - 0.7 * band)
        level = min(1, i / (attack * RATE + 1)) * math.exp(-decay * t) * min(1, (count - i) / (0.004 * RATE))
        out.append(band * level * volume)
    return out


def mix(*layers, length=None, loop=False):
    size = int(length * RATE) if length else max(int(at * RATE) + len(clip) for at, clip in layers)
    out = [0.0] * size
    for at, clip in layers:
        start = int(at * RATE)
        for i, value in enumerate(clip):
            if loop or start + i < size:
                out[(start + i) % size] += value
    return out


def note(name):
    """Turns a name such as C#4 into a frequency."""
    step = {"C": -9, "D": -7, "E": -5, "F": -4, "G": -2, "A": 0, "B": 2}[name[0]] + name.count("#") - name.count("b")
    return 440 * 2 ** ((step + 12 * (int(name[-1]) - 4)) / 12)


def save(name, clip, peak=0.8):
    top = max(map(abs, clip)) or 1
    OUT.mkdir(parents=True, exist_ok=True)
    with wave.open(str(OUT / f"{name}.wav"), "wb") as f:
        f.setparams((1, 2, RATE, 0, "NONE", ""))
        f.writeframes(b"".join(struct.pack("<h", int(v / top * peak * 32767)) for v in clip))


def song():
    """Sixteen bars of late-night lounge: walking bass, off-beat keys, brushes and a sleepy vibraphone."""
    beat = 60 / 92
    bars = [
        ("A2 C3 E3 G3", "G3 C4 E4"), ("D3 F#2 A2 C3", "F#3 C4 E4"), ("G2 B2 D3 F#3", "F#3 B3 D4"), ("C3 E3 G2 B2", "E3 B3 D4"),
        ("F#2 A2 C3 E3", "E3 A3 C4"), ("B2 D#3 F#2 A2", "D#3 A3 C4"), ("E2 G2 B2 D3", "D3 G3 B3"), ("E2 G#2 B2 D3", "D3 G#3 B3"),
    ] * 2
    tune = {
        0: "E5:0 D5:1.5 C5:2", 1: "A4:0.5 C5:1.5 D5:3", 2: "B4:0", 3: "G4:1.5 B4:2 D5:3.5", 4: "C5:0 A4:2", 5: "B4:0.5 A4:1.5 F#4:2.5",
        6: "G4:0 E4:1.5", 8: "A5:0 G5:1.5 E5:2", 9: "F#5:0.5 E5:1.5 D5:2 C5:3.5", 10: "D5:0 B4:2.5", 11: "E5:0.5 G5:1.5", 12: "E5:0 C5:1.5 A4:2.5",
        13: "D#5:0 B4:1.5 A4:2.5", 14: "G4:0 B4:1.5 E5:2.5",
    }
    layers = []
    for bar, (bass, chord) in enumerate(bars):
        start = bar * 4 * beat
        for i, name in enumerate(bass.split()):
            layers.append((start + i * beat, tone(note(name), beat * 0.92, "triangle", 0.42, 0.01, 2.2)))
            layers.append((start + i * beat, noise(0.05, 7000, None, 0.05 if i % 2 == 0 else 0.13, 0.002, 5)))
            layers.append((start + (i + 0.66) * beat, noise(0.035, 8000, None, 0.05, 0.002, 6)))
        for at in ((0.66, 2.66) if bar % 2 else (0, 1.66, 3)):
            for name in chord.split():
                layers.append((start + at * beat, tone(note(name), beat * 0.9, "organ", 0.085, 0.008, 3.2)))
        for entry in tune.get(bar, "").split():
            name, at = entry.split(":")
            whole, part = divmod(float(at), 1)
            layers.append((start + (whole + (0.66 if part else 0)) * beat, tone(note(name), 1.3, "bell", 0.13, 0.004, 4.5, vibrato=0.002)))
    return mix(*layers, length=len(bars) * 4 * beat, loop=True)


def build():
    ping = lambda f, v=1.0, s=0.16: tone(f, s, "bell", v, 0.001, 7)
    chips = mix((0, ping(3100, 0.7)), (0.018, ping(4150, 0.6)), (0.05, ping(3600, 0.5)), (0, noise(0.03, 5000, None, 0.3)))
    chord = lambda names, s, shape, v, d=3.0, a=0.005: [(0, tone(note(n), s, shape, v, a, d)) for n in names.split()]
    run = lambda names, gap, s, shape, v: [(i * gap, tone(note(n), s, shape, v, 0.003, 4)) for i, n in enumerate(names.split())]
    quack = mix((0, tone(520, 0.13, "brass", 0.8, 0.01, 1.5, 330)), (0, tone(1040, 0.13, "square", 0.25, 0.01, 1.5, 640)))
    return {
        "hover": (tone(880, 0.03, "sine", 1, 0.003, 4), 0.16),
        "click": (mix((0, tone(620, 0.05, "triangle", 1, 0.001, 5, 380)), (0, noise(0.015, 3000, None, 0.4))), 0.45),
        "card": (noise(0.11, 1700, 4200, 1, 0.02, 3), 0.34),
        "chips": (chips, 0.4),
        "knock": (mix(*[(at, mix((0, tone(170, 0.09, "sine", 1, 0.001, 5, 90)), (0, noise(0.02, 1400, None, 0.5)))) for at in (0, 0.13)]), 0.6),
        "fold": (noise(0.28, 2400, 500, 1, 0.03, 3), 0.4),
        "raise": (mix((0, chips), *run("G4 C5 E5", 0.06, 0.2, "triangle", 0.7)), 0.5),
        "all_in": (mix((0, tone(110, 0.9, "sine", 1, 0.002, 4, 38)), (0, noise(0.5, 900, 200, 0.6)), *run("C4 E4 G4 C5", 0.07, 0.6, "brass", 0.35), (0.3, chips)), 0.8),
        "whoosh": (noise(0.34, 500, 3600, 1, 0.14, 2.5), 0.45),
        "magic": (mix(*run("C5 E5 G5 A5 C6 E6", 0.05, 0.5, "bell", 0.5)), 0.5),
        "zap": (mix((0, tone(1700, 0.3, "square", 0.8, 0.001, 3, 160)), (0, noise(0.22, 4000, 700, 0.6))), 0.45),
        "coin": (mix((0, tone(2350, 0.9, "bell", 0.6, 0.001, 4)), (0.07, tone(3100, 0.8, "sine", 0.5, 0.001, 4))), 0.45),
        "dice": (mix(*[(at, mix((0, tone(f, 0.05, "triangle", 1, 0.001, 6)), (0, noise(0.02, 2600, None, 0.5))))
                       for at, f in ((0, 900), (0.09, 1150), (0.17, 820), (0.3, 1050), (0.41, 760), (0.58, 960), (0.72, 700))]), 0.55),
        "tick": (tone(1450, 0.05, "triangle", 1, 0.001, 6, 1100), 0.4),
        "boom": (mix((0, tone(120, 1.2, "sine", 1.2, 0.001, 4, 26)), (0, noise(1.2, 1500, 90, 1.3, 0.001, 4)), (0.05, noise(0.6, 4500, 600, 0.4))), 0.95),
        "win": (mix(*[(at, tone(note(n), s, "brass", 0.45, 0.01, d)) for at, n, s, d in (
            (0, "G4", 0.13, 2), (0.13, "C5", 0.13, 2), (0.26, "E5", 0.13, 2), (0.39, "G5", 0.3, 2), (0.66, "E5", 0.13, 2), (0.79, "G5", 0.9, 3),
            (0.39, "C5", 0.3, 2), (0.79, "C5", 0.9, 3), (0.79, "E5", 0.9, 3))], (0.79, noise(0.7, 7000, None, 0.25))), 0.7),
        "lose": (mix(*[(i * 0.27, tone(note(n), s, "brass", 0.6, 0.03, 1.6, note(n) * 0.95, v)) for i, (n, s, v) in enumerate(
            (("D4", 0.25, 0), ("C#4", 0.25, 0), ("C4", 0.25, 0), ("B3", 0.9, 0.02)))]), 0.5),
        "register": (mix((0, noise(0.05, 2200, None, 0.7)), (0.09, tone(2093, 0.6, "bell", 0.6, 0.001, 5)), (0.09, tone(2637, 0.6, "bell", 0.5, 0.001, 5)), (0.16, chips)), 0.5),
        "turn": (mix((0, tone(note("E5"), 0.4, "bell", 0.7)), (0.11, tone(note("B5"), 0.6, "bell", 0.7))), 0.5),
        "alert": (mix(*run("A4 A4 E5", 0.09, 0.14, "triangle", 0.8)), 0.55),
        "drum": (mix(*[(i / 24, noise(0.07, 1100, 800, 0.25 + 0.75 * i / 30, 0.001, 4)) for i in range(30)]), 0.5),
        "reveal": (mix(*chord("C4 G4 C5 E5", 0.5, "brass", 0.3), (0, noise(0.45, 6500, None, 0.5)), (0, tone(130, 0.25, "sine", 0.8, 0.001, 5, 60))), 0.55),
        "quack": (mix((0, quack), (0.17, quack)), 0.55),
        "music": (song(), 0.6),
    }


if __name__ == "__main__":
    sounds = build()
    for sound, (samples, loudness) in sounds.items():
        save(sound, samples, loudness)
    print(f"wrote {len(sounds)} sounds to {OUT}")
