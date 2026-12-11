#!/usr/bin/env python3
"""Analyse a WAV file (PCM 8/16/24/32 or IEEE float, any channel count, WAVE_FORMAT_EXTENSIBLE ok): standard library only.

  python3 tools/spikes/analyse_wav.py out.wav [--window 0.5] [--clip 0.999] [--silence-db -60] [--lr]

Prints format, duration, peak (per channel, dBFS), overall RMS, a table of RMS/peak per window, the number of clipped
samples (|x| >= --clip), silent windows and the longest silent run. Works on WAVs written by OpenAL Soft's `wave` driver
(which may leave the RIFF/data sizes at 0 or 0xFFFFFFFF while writing: the data chunk is then read to end of file).
"""
import math
import struct
import sys


def parse(path):
    with open(path, "rb") as f:
        raw = f.read()
    if raw[:4] not in (b"RIFF", b"RIFX") or raw[8:12] != b"WAVE":
        raise SystemExit("not a RIFF/WAVE file: " + path)
    end = "<" if raw[:4] == b"RIFF" else ">"
    pos, fmt, data = 12, None, None
    while pos + 8 <= len(raw):
        cid = raw[pos:pos + 4]
        size = struct.unpack(end + "I", raw[pos + 4:pos + 8])[0]
        body = pos + 8
        if cid == b"fmt ":
            tag, ch, rate, _, _, bits = struct.unpack(end + "HHIIHH", raw[body:body + 16])
            if tag == 0xFFFE and size >= 40:  # extensible: the real format is the first two bytes of the sub-format GUID
                tag = struct.unpack(end + "H", raw[body + 24:body + 26])[0]
            fmt = (tag, ch, rate, bits)
        elif cid == b"data":
            if size in (0, 0xFFFFFFFF) or body + size > len(raw):
                size = len(raw) - body
            data = raw[body:body + size]
            break
        pos = body + size + (size & 1)
    if fmt is None or data is None:
        raise SystemExit("missing fmt or data chunk")
    return fmt, data, end


def samples(fmt, data, end):
    tag, ch, _, bits = fmt
    n = len(data) // (bits // 8)
    if tag == 3 and bits == 32:
        vals = struct.unpack(end + "%df" % n, data[:n * 4])
    elif tag == 3 and bits == 64:
        vals = struct.unpack(end + "%dd" % n, data[:n * 8])
    elif tag == 1 and bits == 16:
        vals = [v / 32768.0 for v in struct.unpack(end + "%dh" % n, data[:n * 2])]
    elif tag == 1 and bits == 32:
        vals = [v / 2147483648.0 for v in struct.unpack(end + "%di" % n, data[:n * 4])]
    elif tag == 1 and bits == 24:
        vals = []
        for i in range(n):
            b = data[i * 3:i * 3 + 3]
            v = int.from_bytes(b, "little" if end == "<" else "big", signed=True)
            vals.append(v / 8388608.0)
    elif tag == 1 and bits == 8:
        vals = [(v - 128) / 128.0 for v in data[:n]]
    else:
        raise SystemExit("unsupported format tag=%d bits=%d" % (tag, bits))
    return vals


def db(x):
    return 20 * math.log10(x) if x > 0 else float("-inf")


def main(argv):
    if not argv or argv[0] in ("-h", "--help"):
        print(__doc__)
        return 2
    path = argv[0]
    opts = {"--window": 0.5, "--clip": 0.999, "--silence-db": -60.0}
    flags = {"--lr": False}
    i = 1
    while i < len(argv):
        if argv[i] in flags:
            flags[argv[i]] = True
            i += 1
        elif argv[i] in opts and i + 1 < len(argv):
            opts[argv[i]] = float(argv[i + 1])
            i += 2
        else:
            raise SystemExit("unknown argument " + argv[i])
    fmt, data, end = parse(path)
    tag, ch, rate, bits = fmt
    vals = samples(fmt, data, end)
    frames = len(vals) // ch
    print("file %s: %s %d-bit, %d ch, %d Hz, %d frames, %.3f s" % (
        path, "float" if tag == 3 else "PCM", bits, ch, rate, frames, frames / rate))
    if frames == 0:
        print("EMPTY")
        return 1
    peaks = [0.0] * ch
    clips = 0
    win = max(1, int(opts["--window"] * rate))
    rows = []
    acc, accn, wpeak = 0.0, 0, 0.0
    chacc = [0.0] * ch
    total_sq = 0.0
    silent_thr = 10 ** (opts["--silence-db"] / 20.0)
    run = longest = 0
    longest_at = 0
    nan = 0
    for f in range(frames):
        mono_sq = 0.0
        for c in range(ch):
            v = vals[f * ch + c]
            if v != v:
                nan += 1
                v = 0.0
            a = abs(v)
            if a > peaks[c]:
                peaks[c] = a
            if a >= opts["--clip"]:
                clips += 1
            if a > wpeak:
                wpeak = a
            mono_sq += v * v
            chacc[c] += v * v
        acc += mono_sq / ch
        total_sq += mono_sq / ch
        accn += 1
        if mono_sq / ch <= silent_thr * silent_thr:
            run += 1
            if run > longest:
                longest, longest_at = run, f - run + 1
        else:
            run = 0
        if accn == win:
            rows.append((acc / accn, wpeak, [x / accn for x in chacc]))
            acc, accn, wpeak = 0.0, 0, 0.0
            chacc = [0.0] * ch
    chacc = [0.0] * ch
    if accn:
        rows.append((acc / accn, wpeak, [x / accn for x in chacc]))
    print("peak per channel (dBFS): " + ", ".join("%.2f" % db(p) for p in peaks) + "   (linear " + ", ".join("%.4f" % p for p in peaks) + ")")
    print("overall RMS: %.2f dBFS" % db(math.sqrt(total_sq / frames)))
    print("clipped samples (|x| >= %.3f): %d   NaN: %d" % (opts["--clip"], clips, nan))
    silent_windows = sum(1 for r in rows if math.sqrt(r[0]) <= silent_thr)
    print("windows of %.2f s: %d, silent (<= %.0f dB): %d; longest silent run %.3f s at %.3f s" % (
        opts["--window"], len(rows), opts["--silence-db"], silent_windows, longest / rate, longest_at / rate))
    print("  t(s)    RMS(dBFS)  peak(dBFS)" + ("   per-channel RMS (dBFS)" if flags["--lr"] else ""))
    for k, (ms, pk, per) in enumerate(rows):
        extra = ("   " + "  ".join("%8.2f" % db(math.sqrt(x)) for x in per)) if flags["--lr"] else ""
        print("  %5.2f   %8.2f   %8.2f%s" % (k * opts["--window"], db(math.sqrt(ms)), db(pk), extra))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
