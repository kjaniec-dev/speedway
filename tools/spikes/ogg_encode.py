#!/usr/bin/env python3
"""Ogg Vorbis encoder for 16-bit PCM WAV files using the SYSTEM libvorbis/libvorbisenc/libogg through ctypes
(standard library only; no binaries, no pip). S0 spike: proves an encoder is available for the music files of G3.

  python3 tools/spikes/ogg_encode.py in.wav out.ogg [quality=0.3]      quality -0.1 .. 1.0 (VBR)

Needs the shared libraries (they ship with LÖVE's dependencies on most Linux systems): libogg.so.0, libvorbis.so.0,
libvorbisenc.so.2. Mono or stereo 16-bit PCM input. The output is a normal Ogg Vorbis I file that LÖVE decodes.
Opaque library structs are allocated as zeroed byte buffers larger than any known layout.
"""
import ctypes
import struct
import sys
import wave
import array


def load(names):
    for n in names:
        try:
            return ctypes.CDLL(n)
        except OSError:
            pass
    raise SystemExit("cannot load any of %s: no system Vorbis libraries" % (names,))


ogg = load(["libogg.so.0", "libogg.so", "libogg.0.dylib", "libogg.dylib"])
vorbis = load(["libvorbis.so.0", "libvorbis.so", "libvorbis.0.dylib", "libvorbis.dylib"])
venc = load(["libvorbisenc.so.2", "libvorbisenc.so", "libvorbisenc.2.dylib", "libvorbisenc.dylib"])

c_void_p, c_int, c_long, c_float = ctypes.c_void_p, ctypes.c_int, ctypes.c_long, ctypes.c_float
OPAQUE = 8192


class OggPacket(ctypes.Structure):
    _fields_ = [("packet", c_void_p), ("bytes", c_long), ("b_o_s", c_long), ("e_o_s", c_long),
                ("granulepos", ctypes.c_int64), ("packetno", ctypes.c_int64)]


class OggPage(ctypes.Structure):
    _fields_ = [("header", c_void_p), ("header_len", c_long), ("body", c_void_p), ("body_len", c_long)]


def opaque():
    return ctypes.create_string_buffer(OPAQUE)


def encode(wav_path, out_path, quality):
    with wave.open(wav_path, "rb") as w:
        ch, width, rate, n = w.getnchannels(), w.getsampwidth(), w.getframerate(), w.getnframes()
        if width != 2:
            raise SystemExit("only 16-bit PCM input is supported")
        pcm = array.array("h")
        pcm.frombytes(w.readframes(n))
        if sys.byteorder == "big":
            pcm.byteswap()
    vi, vc, vd, vb, os_ = opaque(), opaque(), opaque(), opaque(), opaque()
    vorbis.vorbis_info_init(vi)
    if venc.vorbis_encode_init_vbr(vi, c_long(ch), c_long(rate), c_float(quality)) != 0:
        raise SystemExit("vorbis_encode_init_vbr failed")
    vorbis.vorbis_comment_init(vc)
    vorbis.vorbis_comment_add_tag(vc, b"ENCODER", b"speedway tools/spikes/ogg_encode.py (libvorbis via ctypes)")
    vorbis.vorbis_analysis_init(vd, vi)
    vorbis.vorbis_block_init(vd, vb)
    ogg.ogg_stream_init(os_, c_int(0x5eed))
    h1, h2, h3 = OggPacket(), OggPacket(), OggPacket()
    vorbis.vorbis_analysis_headerout(vd, vc, ctypes.byref(h1), ctypes.byref(h2), ctypes.byref(h3))
    for h in (h1, h2, h3):
        ogg.ogg_stream_packetin(os_, ctypes.byref(h))
    out = open(out_path, "wb")
    page = OggPage()

    def write_page():
        out.write(ctypes.string_at(page.header, page.header_len))
        out.write(ctypes.string_at(page.body, page.body_len))

    while ogg.ogg_stream_flush(os_, ctypes.byref(page)) != 0:
        write_page()
    vorbis.vorbis_analysis_buffer.restype = ctypes.POINTER(ctypes.POINTER(c_float))
    op = OggPacket()

    def drain():
        while vorbis.vorbis_analysis_blockout(vd, vb) == 1:
            vorbis.vorbis_analysis(vb, None)
            vorbis.vorbis_bitrate_addblock(vb)
            while vorbis.vorbis_bitrate_flushpacket(vd, ctypes.byref(op)) != 0:
                ogg.ogg_stream_packetin(os_, ctypes.byref(op))
                while ogg.ogg_stream_pageout(os_, ctypes.byref(page)) != 0:
                    write_page()

    pos, block = 0, 4096
    while pos < n:
        m = min(block, n - pos)
        buf = vorbis.vorbis_analysis_buffer(vd, c_int(m))
        for c in range(ch):
            chan = buf[c]
            for i in range(m):
                chan[i] = pcm[(pos + i) * ch + c] / 32768.0
        vorbis.vorbis_analysis_wrote(vd, c_int(m))
        drain()
        pos += m
    vorbis.vorbis_analysis_wrote(vd, c_int(0))
    drain()
    while ogg.ogg_stream_flush(os_, ctypes.byref(page)) != 0:
        write_page()
    out.close()
    ogg.ogg_stream_clear(os_)
    vorbis.vorbis_block_clear(vb)
    vorbis.vorbis_dsp_clear(vd)
    vorbis.vorbis_comment_clear(vc)
    vorbis.vorbis_info_clear(vi)
    return n, rate, ch


if __name__ == "__main__":
    if len(sys.argv) < 3:
        print(__doc__)
        sys.exit(2)
    q = float(sys.argv[3]) if len(sys.argv) > 3 else 0.3
    frames, rate, ch = encode(sys.argv[1], sys.argv[2], q)
    import os
    print("encoded %d frames (%.2f s, %d Hz, %d ch) quality %.2f -> %d bytes" % (
        frames, frames / rate, rate, ch, q, os.path.getsize(sys.argv[2])))
