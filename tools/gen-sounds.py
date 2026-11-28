#!/usr/bin/env python3
"""Synthesize commit-bgm's two sound effects with the Python standard library only.

No downloads, no samples, no third-party audio: everything here is arithmetic,
so the output is deterministic and the license is ours to give away (CC0 1.0).

    python3 tools/gen-sounds.py            # writes sounds/*.wav next to this repo
    python3 tools/gen-sounds.py --outdir /tmp/snd

sounds/fanfare.wav       1.16 s  8-bit pulse arpeggio C5-E5-G5-C6
sounds/sad-trombone.wav  1.80 s  descending sawtooth wah-wah

Both are mono / 44.1 kHz / 16-bit, normalized to -1 dBFS, so playback gain
(COMMIT_BGM_VOLUME, default 0.3) is the only volume stage.
"""

from __future__ import annotations

import argparse
import math
import struct
import sys
import wave
from pathlib import Path

RATE = 44100
PEAK = 0.9  # -1 dBFS
MAX_SECONDS = 2.0


def pulse(phase: float, duty: float = 0.5) -> float:
    """Square (duty=0.5) or narrower pulse wave, period 1.0 in `phase`."""
    return 1.0 if phase % 1.0 < duty else -1.0


def saw(phase: float) -> float:
    return 2.0 * (phase % 1.0) - 1.0


def chiptune_note(freq: float, dur: float) -> list[float]:
    """One 8-bit pulse note: 25% duty plus a quiet octave, percussive decay."""
    n = int(dur * RATE)
    attack = 0.004 * RATE
    release = 0.035 * RATE
    out: list[float] = []
    phase = 0.0
    step = freq / RATE
    for i in range(n):
        amp = 1.0
        if i < attack:
            amp = i / attack
        elif i > n - release:
            amp = max(0.0, (n - i) / release)
        # snap to a lower sustain as the note rings out
        amp *= 0.62 + 0.38 * math.exp(-4.0 * (i / n))
        phase += step
        out.append(amp * (pulse(phase, 0.25) + 0.22 * pulse(phase * 2.0)) / 1.22)
    return out


def fanfare() -> list[float]:
    """C5-E5-G5-C6, the shortest arpeggio that still reads as 'victory'."""
    out: list[float] = []
    for freq, dur in ((523.25, 0.18), (659.25, 0.18), (783.99, 0.18), (1046.50, 0.62)):
        out.extend(chiptune_note(freq, dur))
    return out


def sad_trombone() -> list[float]:
    """Bb3-Ab3-F3-D3 sawtooth, sagging pitch, last note falls apart (wah-wah)."""
    segments = ((233.08, 0.34), (207.65, 0.34), (174.61, 0.34), (146.83, 0.78))
    total = sum(dur for _, dur in segments)
    out: list[float] = []
    phase = 0.0
    lowpass = 0.0
    elapsed = 0.0
    last_index = len(segments) - 1
    for idx, (freq, dur) in enumerate(segments):
        n = int(dur * RATE)
        last = idx == last_index
        attack = 0.02 * RATE
        for i in range(n):
            t = i / n
            now = elapsed + i / RATE
            # each note sags a little; the final one collapses
            glide = 1.0 - 0.03 * t
            if last:
                glide = 1.0 - 0.28 * t**1.6
            depth = 0.03 if last else 0.008
            vibrato = 1.0 + depth * math.sin(2.0 * math.pi * 5.2 * now)
            phase += freq * glide * vibrato / RATE

            tone = 0.0
            for harmonic, amp in ((1, 1.0), (2, 0.5), (3, 0.3), (4, 0.18), (5, 0.1), (6, 0.06)):
                tone += amp * saw(phase * harmonic)
            tone /= 2.14

            # the mute: a one-pole low-pass whose cutoff wobbles on the last note
            cutoff = 2600.0
            if last:
                cutoff = 700.0 + 500.0 * math.sin(2.0 * math.pi * 3.1 * now)
            alpha = 1.0 - math.exp(-2.0 * math.pi * cutoff / RATE)
            lowpass += alpha * (tone - lowpass)

            amp = 1.0
            if i < attack:
                amp = i / attack
            remaining = total - now
            if remaining < 0.09:
                amp *= max(0.0, remaining / 0.09)
            out.append(amp * lowpass)
        elapsed += dur
    return out


def write_wav(path: Path, samples: list[float]) -> tuple[float, float]:
    """Normalize to PEAK and write 16-bit mono PCM. Returns (seconds, peak)."""
    peak = max(abs(s) for s in samples) or 1.0
    scale = PEAK / peak
    frames = bytearray()
    for sample in samples:
        value = int(round(max(-1.0, min(1.0, sample * scale)) * 32767.0))
        frames += struct.pack("<h", value)
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as handle:
        handle.setnchannels(1)
        handle.setsampwidth(2)
        handle.setframerate(RATE)
        handle.writeframes(bytes(frames))
    return len(samples) / RATE, PEAK


def main() -> int:
    repo = Path(__file__).resolve().parent.parent
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--outdir", type=Path, default=repo / "sounds",
                        help="directory for fanfare.wav and sad-trombone.wav")
    args = parser.parse_args()

    for name, render in (("fanfare", fanfare), ("sad-trombone", sad_trombone)):
        samples = render()
        seconds = len(samples) / RATE
        if seconds > MAX_SECONDS:
            print(f"gen-sounds: {name} is {seconds:.2f}s, over the {MAX_SECONDS}s limit",
                  file=sys.stderr)
            return 1
        path = args.outdir / f"{name}.wav"
        duration, peak = write_wav(path, samples)
        print(f"{path}  {duration:.2f}s  peak {peak:.2f}  {path.stat().st_size} bytes")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
