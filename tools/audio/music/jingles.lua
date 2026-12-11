-- The four jingles (results, podium, record, rematch). E major for the "win" stings, E minor for the rematch tag; all at
-- 130 BPM like the loops so they can be laid over them. Lengths are whole bars: 2, 5, 1 and 2 bars.
local M = {}

M.specs = {}

-- results: a quick two-bar "ta-ta-da-DAAA" brass hit with a crash landing on bar two
M.specs.jingle_result = {
  id = "jingle_result", bpm = 130, bars = 2, kind = "jingle", seed = 1311, peak = -9, tail = 2.5, fade = 0.3, reverb = 0.22,
  chords = { "E", "E" },
  saturation = 1.9,
  mix = { gtr = 0.8, bass = 0.55, drums = 0.7, synth = 0.5, lead = 0.8 },
  parts = {
    lead = { voice = "brass", gain = 1.0, release = 0.2, order = "ab",
      pat = { a = "E5:2 E5:2 G#5:2 B5:4 r:2 G#5:2 B5:2", b = "E6:10 r:6" } },
    stab = { gain = 0.9, release = 0.25, order = "ab", pat = { a = "x.....x.x.x.....", b = "X---------------" } },
    chug = { gain = 0.8, drive = 9, order = ".b", pat = { b = "X---------------" } },
    bass = { gain = 1.0, order = "ab", pat = { a = "1-1-1-1-1-1-1-5-", b = "1---------------" } },
    drums = {
      kick = { gain = 1.0, order = "ab", pat = { a = "x.......x.x.x...", b = "x..............." } },
      snare = { gain = 1.0, order = "a.", pat = { a = "........x.x.xxxX" } },
      crash = { gain = 0.8, order = ".a", pat = { a = "X..............." } },
    },
  },
}

-- podium: a five-bar fanfare, E - A - B - E - E, ending on a long held chord and a crash
M.specs.jingle_podium = {
  id = "jingle_podium", bpm = 130, bars = 5, kind = "jingle", seed = 1312, peak = -9, tail = 3.0, fade = 0.5, reverb = 0.25,
  chords = { "E", "A", "B", "E", "E" },
  saturation = 1.9,
  duck = { depth = 0.25, tau = 0.1 },
  mix = { gtr = 0.8, bass = 0.55, drums = 0.7, synth = 0.55, lead = 0.8 },
  parts = {
    lead = { voice = "brass", gain = 1.0, release = 0.2, order = "abcde",
      pat = {
        a = "B4:2 E5:2 G#5:2 B5:2 E6:4 D#6:2 E6:2",
        b = "A5:2 C#6:2 E6:2 C#6:2 B5:4 C#6:2 E6:2",
        c = "B5:2 D#6:2 F#6:2 D#6:2 E6:4 D#6:2 B5:2",
        d = "G#5:2 B5:2 E6:2 G#6:2 F#6:4 E6:2 B5:2",
        e = "E6:12 r:4",
      } },
    lead2 = { voice = "guitar", gain = 0.7, shift = -12, drive = 7, order = "abcde",
      pat = {
        a = "B4:2 E5:2 G#5:2 B5:2 E6:4 D#6:2 E6:2",
        b = "A5:2 C#6:2 E6:2 C#6:2 B5:4 C#6:2 E6:2",
        c = "B5:2 D#6:2 F#6:2 D#6:2 E6:4 D#6:2 B5:2",
        d = "G#5:2 B5:2 E6:2 G#6:2 F#6:4 E6:2 B5:2",
        e = "E6:12 r:4",
      } },
    stab = { gain = 0.8, release = 0.2, order = ".bbbe", pat = { b = "x...x...x...x...", e = "X---------------" } },
    chug = { gain = 0.7, drive = 9, order = ".bbbe", pat = { b = "X-------X-------", e = "X---------------" } },
    pad = { gain = 0.7, order = "ppppp", pat = { p = "c---------------" } },
    bass = { gain = 1.0, order = "abbce",
      pat = { a = "1---------------", b = "1-1-1-1-1-1-1-1-", c = "1-1-1-1-1-1-5-8-", e = "1---------------" } },
    drums = {
      kick = { gain = 1.0, order = ".bbbe", pat = { b = "x...x...x...x...", e = "x..............." } },
      snare = { gain = 1.0, order = "abbbe", pat = { a = "x.x.x.x.xxxxxxxx", b = "....x.......x...", e = "X..............." } },
      crash = { gain = 0.8, order = ".b..e", pat = { b = "X...............", e = "X..............." } },
      tom = { gain = 0.8, order = "...f.", pat = { f = "............hmll" } },
    },
    -- the opening roll builds on a riser
  },
  risers = { { bar = 1, bars = 1, gain = 0.4 } },
}

-- record: a one-bar sparkle, rising E major arpeggio into a chord stab with a bell on top
M.specs.jingle_record = {
  id = "jingle_record", bpm = 130, bars = 1, kind = "jingle", seed = 1313, peak = -9, tail = 2.0, fade = 0.3, reverb = 0.28,
  chords = { "E" },
  saturation = 1.8,
  mix = { gtr = 0.8, bass = 0.5, drums = 0.65, synth = 0.9, lead = 0.8 },
  parts = {
    lead = { voice = "pluck", gain = 1.0, bus = "synth", order = "a", pat = { a = "E5:1 G#5:1 B5:1 E6:1 G#6:1 B6:1 r:10" } },
    lead2 = { voice = "bell", gain = 0.55, bus = "synth", order = "a", pat = { a = "r:6 E6:10" } },
    stab = { gain = 0.9, release = 0.25, order = "a", pat = { a = "......X---------" } },
    bass = { gain = 1.0, order = "a", pat = { a = "......1---------" } },
    drums = {
      kick = { gain = 1.0, order = "a", pat = { a = "......x........." } },
      crash = { gain = 0.8, order = "a", pat = { a = "......X........." } },
    },
  },
}

-- rematch: a two-bar "go again" tag on the minor riff
M.specs.jingle_rematch = {
  id = "jingle_rematch", bpm = 130, bars = 2, kind = "jingle", seed = 1314, peak = -9, tail = 2.5, fade = 0.3, reverb = 0.2,
  chords = { "Em", "Em" },
  saturation = 1.9,
  mix = { gtr = 0.8, bass = 0.55, drums = 0.7, synth = 0.5, lead = 0.75 },
  parts = {
    lead = { voice = "guitar", gain = 1.0, drive = 7.5, order = "ab",
      pat = { a = "r:8 E5:2 G5:2 B5:4", b = "E6:12 r:4" } },
    chug = { gain = 1.0, drive = 9, order = "ab", pat = { a = "xxx.xxx.xxx.xxxx", b = "X---------------" } },
    bass = { gain = 1.0, order = "ab", pat = { a = "1-1-1-1-1-1-1-5-", b = "1---------------" } },
    drums = {
      kick = { gain = 1.0, order = "ab", pat = { a = "x.x.x.x.x.x.x.x.", b = "x..............." } },
      snare = { gain = 1.0, order = "a.", pat = { a = "....x.......x.xx" } },
      crash = { gain = 0.8, order = ".a", pat = { a = "X..............." } },
    },
  },
}

return M
