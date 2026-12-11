-- "music_race": the heat loop. Sparse on purpose: it plays behind the engines (and only when the owner switches it on),
-- so there is no lead line, the rhythm section is reduced to a steady pulse, and the 200 to 500 Hz region where
-- the engines live is carved out. 130 BPM, E minor, 12 bars (22.2 s).
local M = {}

M.spec = {
  id = "music_race", bpm = 130, bars = 12, kind = "loop", seed = 1303, peak = -12, tail = 3.0,
  chords = { "Em", "Em", "C", "D", "Em", "Em", "C", "D", "Em", "C", "D", "B" },
  duck = { depth = 0.25, tau = 0.12 },
  delay = { fb = 0.35 },
  saturation = 1.8,
  carve = { f = 320, q = 0.7, gainDb = -5 },
  mix = { gtr = 0.7, bass = 0.45, drums = 0.6, synth = 1.0, lead = 0.6 },
  parts = {
    lead = { -- a few sparse answers to the hook, far above the engine band
      voice = "pluck", gain = 0.7, shift = 12, bus = "synth",
      order = "...b ...b ...c",
      pat = {
        b = "r:8 A5:2 F#5:2 D5:2 F#5:2",
        c = "r:8 B5:2 A5:2 F#5:2 D#5:2",
      },
    },
    chug = {
      gain = 0.6, drive = 7, order = "....aaaaaaaa",
      pat = { a = "X-x.x.x.x.x.x.x." },
    },
    bass = { gain = 0.9, order = "aaaa aaaa aaab", pat = { a = "1-1-1-1-1-1-1-1-", b = "1-1-1-1-1-1-5-8-" } },
    pad = { gain = 0.8, order = "pppp pppp pppp", pat = { p = "c---------------" } },
    arp = {
      gain = 0.5, shift = 12, order = "aaaa bbbb aaab",
      pat = { a = "1.3.5.8.5.3.1.3.", b = "1.35.8a.8.53.135" },
    },
    drums = {
      kick = { gain = 0.9, order = "aaaa aaaa aaaa", pat = { a = "x...x...x...x..." } },
      snare = { gain = 0.7, order = "aaaa aaaa aaaa", pat = { a = "....x.......x..." } },
      hat = { gain = 0.55, order = "aaaa aaaa aaaa", pat = { a = "..x...x...x...x." } },
      crash = { gain = 0.45, order = "a...a...a...", pat = { a = "X..............." } },
    },
  },
}

return M
