"""Synthesize short, original, mono menu foley. No external packages."""
import math
import random
import struct
import wave
from pathlib import Path

OUT = Path(__file__).resolve().parents[1] / "assets/ui/menu_prototype"
RATE = 22050


def make(name, duration, sample):
    rng = random.Random(31)
    data = bytearray()
    state = [0.0]
    for i in range(int(duration * RATE)):
        t = i / RATE
        value = sample(t, rng, state)
        fade = min(1.0, t * 180, (duration - t) * 45)
        data.extend(struct.pack("<h", round(max(-1, min(1, value * fade)) * 30000)))
    with wave.open(str(OUT / (name + ".wav")), "wb") as f:
        f.setparams((1, 2, RATE, 0, "NONE", "not compressed"))
        f.writeframes(data)


def noise(t, rng, state):
    state[0] = 0.72 * state[0] + 0.28 * rng.uniform(-1, 1)
    return state[0]


def paper(t, rng, state):
    return noise(t, rng, state) * (0.35 + 0.65 * abs(math.sin(t * 43))) * 0.65


def switch(t, rng, state):
    return (noise(t, rng, state) * math.exp(-t * 48) +
            0.35 * math.sin(2 * math.pi * 950 * t) * math.exp(-t * 75))


def stamp(t, rng, state):
    return (0.7 * math.sin(2 * math.pi * (135 * t - 85 * t * t)) * math.exp(-t * 24) +
            noise(t, rng, state) * math.exp(-t * 42))


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    make("paper_move", 0.30, paper)
    make("mechanical_switch", 0.13, switch)
    make("stamp_impact", 0.28, stamp)
