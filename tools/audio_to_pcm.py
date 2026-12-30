#!/usr/bin/env python3
"""Convert any song (mp3/wav/flac/ogg/...) to raw 48 kHz stereo S16LE PCM
for the 1bitFM EBAZ4205 transmitter (fmstream input format).

Usage:
  python audio_to_pcm.py <song> <out.pcm> [start_sec] [dur_sec]

Uses ffmpeg if available (handles mp3/flac/ogg/m4a...). If ffmpeg is not
installed, falls back to the stdlib for 16-bit PCM WAV files (mono -> dual,
and simple linear resampling to 48 kHz).
"""
import os, subprocess, sys, shutil, wave, struct

RATE = 48000

def via_ffmpeg(src, dst, start=None, dur=None):
    cmd = ["ffmpeg", "-hide_banner", "-loglevel", "error", "-y"]
    if start: cmd += ["-ss", str(start)]
    cmd += ["-i", src]
    if dur: cmd += ["-t", str(dur)]
    cmd += ["-f", "s16le", "-ar", str(RATE), "-ac", "2", dst]
    subprocess.check_call(cmd)

def via_wave(src, dst, start=None, dur=None):
    w = wave.open(src, "rb")
    if w.getsampwidth() != 2:
        sys.exit("wave fallback supports 16-bit PCM only (install ffmpeg for others)")
    ch = w.getnchannels(); sr = w.getframerate()
    n = w.getnframes()
    raw = w.readframes(n)
    w.close()
    if ch == 1:
        samples = struct.unpack("<%dh" % n, raw)
        inter = []
        for s in samples:
            inter += [s, s]
    elif ch == 2:
        inter = list(struct.unpack("<%dh" % (2 * n), raw))
    else:
        sys.exit("wave fallback supports mono/stereo only")
    frames = len(inter) // 2
    i0 = int((start or 0) * sr)
    i1 = frames if not dur else min(frames, i0 + int(dur * sr))
    inter = inter[2 * i0: 2 * i1]
    frames = len(inter) // 2
    # linear resample to 48k
    out = []
    for k in range(int(frames * RATE / sr)):
        pos = k * sr / RATE
        a = int(pos); b = min(a + 1, frames - 1); f = pos - a
        for c in (0, 1):
            va = inter[2 * a + c]; vb = inter[2 * b + c]
            out.append(int(round(va + (vb - va) * f)))
    with open(dst, "wb") as f:
        f.write(struct.pack("<%dh" % len(out), *out))

def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    src, dst = sys.argv[1], sys.argv[2]
    start = float(sys.argv[3]) if len(sys.argv) > 3 else None
    dur = float(sys.argv[4]) if len(sys.argv) > 4 else None
    if shutil.which("ffmpeg"):
        via_ffmpeg(src, dst, start, dur)
    else:
        via_wave(src, dst, start, dur)
    sz = os.path.getsize(dst)
    print("wrote %s: %d bytes, %.2f s @48k stereo s16le" % (dst, sz, sz / 4 / RATE))

if __name__ == "__main__":
    main()
