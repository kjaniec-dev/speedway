-- "music_title": the menu / title theme. E minor, 130 BPM, 16 bars (29.5 s) looping. Original composition, written as data.
--
-- Form:  A  (bars 1-8)   the hook on lead guitar over a chugging rhythm guitar, bass and a straight rock beat
--        B  (bars 9-16)  the "chorus": long soaring notes, open power chords, four-on-the-floor kick, open hats
--        bar 16 runs a fill that lands on the downbeat of bar 1 (crash), so the loop reads as a repeat.
-- Notation (see tools/audio/music/theory.lua): step strings have 16 sixteenths per bar, "x" hit, "X" accent, "g" ghost,
-- "-" sustains the previous note, "." rests; melody bars are "Note:steps" tokens summing to 16; the order string has one
-- character per bar naming the pattern to play there.
local M = {}

M.spec = {
  id = "music_title", bpm = 130, bars = 16, kind = "loop", seed = 1301, peak = -12, tail = 3.0,
  --         A: Em  Em  C   D   Em  Em  C   B          B: C   D   Em  G   C   D   B   B
  chords = { "Em", "Em", "C", "D", "Em", "Em", "C", "B", "C", "D", "Em", "G", "C", "D", "B", "B" },
  duck = { depth = 0.35, tau = 0.12 },
  delay = { fb = 0.38 },
  saturation = 2.1,
  mix = { gtr = 0.85, bass = 0.55, drums = 0.7, synth = 0.6, lead = 0.8 },
  parts = {
    lead = {
      voice = "guitar", gain = 1.0, drive = 6.5, cut = 3300,
      order = "abcdefghijklmnop",
      pat = {
        -- the hook: a rising minor arpeggio with a syncopated answer
        a = "E5:2 G5:2 B5:2 r:1 D6:2 B5:2 r:1 A5:2 G5:2",
        b = "B5:4 E5:2 G5:2 F#5:2 E5:2 r:1 B4:1 E5:2",
        c = "C6:2 B5:2 G5:2 r:1 E5:2 G5:2 r:1 C6:2 B5:2",
        d = "A5:2 F#5:2 D5:2 r:1 F#5:2 A5:2 r:1 D6:4",
        -- second pass, pushed higher
        e = "E5:2 G5:2 B5:2 r:1 E6:2 D6:2 r:1 B5:2 A5:2",
        f = "G5:4 B5:2 A5:2 G5:2 F#5:2 E5:4",
        g = "E6:2 D6:2 C6:2 r:1 B5:2 C6:2 r:1 E6:4",
        h = "F#5:2 B5:2 D#6:2 r:1 F#6:2 D#6:2 r:1 B5:4",
        -- chorus: long notes
        i = "G5:6 E5:2 G5:4 C6:4",
        j = "A5:6 F#5:2 A5:4 D6:4",
        k = "B5:6 G5:2 B5:4 E6:4",
        l = "D6:6 B5:2 G5:4 B5:4",
        m = "E6:6 C6:2 G5:4 E5:4",
        n = "F#6:6 D6:2 A5:4 F#5:4",
        o = "D#6:6 B5:2 F#5:4 B5:4",
        p = "B5:2 C6:1 B5:1 A5:1 G5:1 F#5:1 E5:1 D#5:1 E5:1 F#5:1 G5:1 A5:1 B5:1 D#6:1 F#6:1",
      },
    },
    chug = {
      gain = 1.0, drive = 9,
      order = "aaab aaab cccc cccd",
      pat = {
        a = "X-x.x.x.X-x.x.x.",
        b = "X-x.x.x.x.x.xxxx",
        c = "X--.X--.X--.X-x.",
        d = "X--.X--.X--.xxxx",
      },
    },
    bass = {
      gain = 1.0,
      order = "aaab aaab cdcd cdcb",
      pat = { a = "1-1-1-1-1-1-1-5-", b = "1-1-1-1-1-1-5-8-", c = "1-1-1---1-1-5-7-", d = "1---1---1---1-5-" },
    },
    pad = { gain = 0.55, order = "pppp pppp pppp pppp", pat = { p = "c---------------" } },
    arp = {
      gain = 0.55,
      order = "aaaa aaaa bbbb bbbb",
      pat = { a = "1.3.5.8.5.3.1.3.", b = "1358a8531358a853" },
    },
    lead2 = { -- synth brass doubling the chorus melody an octave up
      voice = "brass", gain = 0.28, shift = 12, release = 0.1,
      order = "........ijklmnop",
      pat = nil, -- filled below from lead.pat
    },
    drums = {
      kick = { gain = 1.0, order = "aaab aaab cccb cccb",
        pat = { a = "x.....x.x.x.....", b = "x.....x.x.x.x.x.", c = "x...x...x...x..." } },
      snare = { gain = 1.0, order = "aaab aaab cccb cccb",
        pat = { a = "....x.......x...", b = "....x.......xxxX", c = "....x.......x..." } },
      clap = { gain = 0.6, order = "........cccccccc", pat = { c = "....x.......x..." } },
      hat = { gain = 0.65, order = "aaaa bbbb cccc cccc",
        pat = { a = "X.x.x.x.X.x.x.x.", b = "X.xgx.xgX.xgx.xg", c = "x.x.x.x.x.x.x.x." } },
      ohat = { gain = 0.5, order = "........cccccccc", pat = { c = ".......X.......X" } },
      crash = { gain = 0.7, order = "a...a...a...a...", pat = { a = "X..............." } },
      tom = { gain = 0.8, order = "...f...f...f....", pat = { f = "............hmll" } },
    },
  },
}
M.spec.parts.lead2.pat = M.spec.parts.lead.pat

return M
