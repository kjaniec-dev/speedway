-- "music_attract": a harder variation of the title theme for demo races and the records pages. Same key, tempo,
-- chords and hook (so it is recognisably the same song) but more drive: the hook opens on a synth, the guitar
-- joins in the second four bars, 16th-note palm-muted chugs, busier kick, 16th hats, tom fills, risers.
local Title = require("tools.audio.music.title")

local M = {}
local lead = Title.spec.parts.lead.pat

M.spec = {
  id = "music_attract", bpm = 130, bars = 16, kind = "loop", seed = 1302, peak = -12, tail = 3.0,
  chords = Title.spec.chords,
  duck = { depth = 0.4, tau = 0.11 },
  delay = { fb = 0.42 },
  saturation = 2.1,
  risers = { { bar = 8, bars = 1, gain = 0.5 }, { bar = 16, bars = 1, gain = 0.55 } },
  mix = { gtr = 0.85, bass = 0.55, drums = 0.7, synth = 0.65, lead = 0.8 },
  parts = {
    lead = { -- guitar enters at bar 5
      voice = "guitar", gain = 1.0, drive = 8, cut = 3500,
      order = "....efghijklmnop", pat = lead,
    },
    lead2 = { -- the hook on a plucked synth in the first four bars, brass doubling the chorus
      voice = "pluck", gain = 0.55, shift = 12, bus = "synth",
      order = "abcd............", pat = lead,
    },
    chug = {
      gain = 1.0, drive = 10,
      order = "aaab aaab eeee eeed",
      pat = { a = "X-xxxxxxX-xxxxxx", b = "X-xxxxxxxxxxxxxx", e = "X--X--X-X--X--X-", d = "X--X--X-xxxxxxxx" },
    },
    bass = {
      gain = 1.0, order = "aaab aaab cdcd cdcb",
      pat = { a = "1-8-1-8-1-8-1-5-", b = "1-8-1-8-1-8-5-8-", c = "1-1-1-1-1-1-5-7-", d = "1-8-1-8-1-8-1-5-" },
    },
    pad = { gain = 0.5, order = "pppp pppp pppp pppp", pat = { p = "c---------------" } },
    arp = {
      gain = 0.6, order = "aaaa aaaa bbbb bbbb",
      pat = { a = "1358a8531358a853", b = "135a8a5313b9a531" },
    },
    drums = {
      kick = { gain = 1.0, order = "aaab aaab cccb cccb",
        pat = { a = "x..xx...x..xx...", b = "x..xx...x.x.x.xx", c = "x.x.x...x.x.x..." } },
      snare = { gain = 1.0, order = "aaaf aaaf cccf cccf",
        pat = { a = "....x.......x...", f = "....x...x.x.xxxx", c = "....x.......x..x" } },
      clap = { gain = 0.55, order = "........cccccccc", pat = { c = "....x.......x..." } },
      hat = { gain = 0.6, order = "aaaa aaaa aaaa aaaa", pat = { a = "XgxgXgxgXgxgXgxg" } },
      ohat = { gain = 0.5, order = "........cccccccc", pat = { c = ".......X.......X" } },
      crash = { gain = 0.7, order = "a...a...a...a...", pat = { a = "X..............." } },
      tom = { gain = 0.85, order = "...f...f...f...f", pat = { f = "............hmll" } },
    },
  },
}

return M
