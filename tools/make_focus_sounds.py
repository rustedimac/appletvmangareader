#!/usr/bin/env python3
"""Writes the two focus tick sounds the Apple TV page picker uses.

App/Resources/Sounds/focus-left.wav and focus-right.wav: short, soft ticks
made here from sine waves (our own, nothing recorded or borrowed), one a
little lower for moving left and one a little higher for moving right, so a
move always sounds the same (John, 2026-12-08: the system focus sound
alternated between two sounds at random). See `FocusSounds` in
App/Sources/Shared/FocusSounds.swift.

Run: python3 tools/make_focus_sounds.py
"""
import math
import pathlib
import struct
import wave

RATE = 44100
OUT = pathlib.Path(__file__).resolve().parent.parent / "App" / "Resources" / "Sounds"


def tick(freq: float, seconds: float = 0.05, gain: float = 0.32) -> bytes:
    frames = []
    for i in range(int(RATE * seconds)):
        t = i / RATE
        attack = min(1.0, t / 0.0012)        # 1.2 ms rise: no click
        decay = math.exp(-t / 0.009)         # quick, soft fall
        body = math.sin(2 * math.pi * freq * t) + 0.25 * math.sin(2 * math.pi * freq * 2 * t)
        frames.append(int(max(-1, min(1, gain * attack * decay * body / 1.25)) * 32767))
    return struct.pack(f"<{len(frames)}h", *frames)


def write(name: str, freq: float) -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    with wave.open(str(OUT / name), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(tick(freq))


if __name__ == "__main__":
    write("focus-left.wav", 1480.0)   # F#6
    write("focus-right.wav", 1760.0)  # A6
    print("wrote", OUT / "focus-left.wav", OUT / "focus-right.wav")
