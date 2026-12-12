#!/usr/bin/env python3
"""Cuts a section out of a real-game capture (OpenAL wave driver output: any PCM / float WAV) into a small mono 16-bit WAV.
   python3 tools/audio/capture/extract.py in.wav out.wav START END [RATE_DIV=2]      (seconds; the rate is divided by RATE_DIV)
   python3 tools/audio/capture/extract.py in.wav --levels                            (RMS per second, to find sections)
Averages RATE_DIV input samples per output sample (a crude low-pass, enough for review copies). Standard library only."""
import struct
import sys
import wave
import array
import math


def read_wav(path):
    with open(path, "rb") as f:
        data = f.read()
    pos, fmt, pcm = 12, None, None
    while pos + 8 <= len(data):
        cid, size = data[pos:pos + 4], struct.unpack_from("<I", data, pos + 4)[0]
        body = data[pos + 8:pos + 8 + size]
        if cid == b"fmt ":
            tag, ch, rate, _, _, bits = struct.unpack_from("<HHIIHH", body, 0)
            if tag == 0xFFFE:
                tag = struct.unpack_from("<H", body, 24)[0]
            fmt = (tag, ch, rate, bits)
        elif cid == b"data":
            pcm = body
        pos += 8 + size + (size & 1)
    tag, ch, rate, bits = fmt
    if tag == 3 and bits == 32:
        samples = array.array("f"); samples.frombytes(pcm[:len(pcm) // 4 * 4])
    elif tag == 1 and bits == 16:
        samples = array.array("h"); samples.frombytes(pcm[:len(pcm) // 2 * 2]); samples = [s / 32768 for s in samples]
    else:
        raise SystemExit("unsupported format %r" % (fmt,))
    mono = [sum(samples[i:i + ch]) / ch for i in range(0, len(samples) - ch + 1, ch)]
    return mono, rate


def main():
    mono, rate = read_wav(sys.argv[1])
    if sys.argv[2] == "--levels":
        for s in range(int(len(mono) / rate)):
            seg = mono[s * rate:(s + 1) * rate]
            r = math.sqrt(sum(x * x for x in seg) / len(seg))
            print("%3d s  %6.1f dBFS" % (s, 20 * math.log10(r) if r > 1e-9 else -180))
        return
    start, end = float(sys.argv[3]), float(sys.argv[4])
    div = int(sys.argv[5]) if len(sys.argv) > 5 else 2
    seg = mono[int(start * rate):int(end * rate)]
    out = [sum(seg[i:i + div]) / div for i in range(0, len(seg) - div + 1, div)]
    peak = max(abs(x) for x in out) or 1.0
    gain = min(1.0, 0.9 / peak) if peak > 0.9 else 1.0   # never boost: the level is part of the evidence
    pcm = array.array("h", [int(max(-1, min(1, x * gain)) * 32767) for x in out])
    with wave.open(sys.argv[2], "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(rate // div)
        w.writeframes(pcm.tobytes())
    print("wrote %s: %.1f s at %d Hz" % (sys.argv[2], len(out) / (rate // div), rate // div))


main()
