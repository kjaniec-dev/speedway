-- Builds the audition set for the owner (docs/g3/audio_samples/*.wav) from the baked sfx / crowd / music files:
-- short mixes laid out like the game would play them (menu sounds, a start sequence, crashes, crowd reactions, the
-- podium) plus plain copies of the two long music loops. Run from the repo root after baking:
--   luajit tools/audio/make_samples.lua
package.path = "./?.lua;" .. package.path
local DSP = require("tools.audio.lib.dsp")
local Wav = require("tools.audio.lib.wav")

local OUT = "docs/g3/audio_samples"
local RATE = 22050

local function load(group, id)
  local s, rate = Wav.read("assets/audio/" .. group .. "/" .. id .. ".wav")
  assert(rate == RATE)
  return s
end

-- place sounds on a timeline: list of { group, id, t = seconds, g = gain, loopTo = seconds (repeat a loop until) }
local function mix(seq, peakDb)
  local out = {}
  for _, e in ipairs(seq) do
    local s = load(e[1], e[2])
    local at = math.floor(e.t * RATE + 0.5)
    local g = e.g or 1
    if e.fadeIn or e.fadeOut or e.to then
      local n = e.to and math.floor((e.to - e.t) * RATE) or #s
      local src = {}
      for i = 1, n do src[i] = s[(i - 1) % #s + 1] end
      local fi, fo = math.floor((e.fadeIn or 0) * RATE), math.floor((e.fadeOut or 0) * RATE)
      for i = 1, math.min(fi, n) do src[i] = src[i] * (i - 1) / fi end
      for i = 1, math.min(fo, n) do src[n - i + 1] = src[n - i + 1] * (i - 1) / fo end
      s = src
    end
    DSP.add(out, s, at, g, true)
  end
  DSP.normalize(out, peakDb or -3)
  return out
end

local function write(name, samples)
  os.execute("mkdir -p " .. OUT)
  Wav.write(OUT .. "/" .. name .. ".wav", samples, RATE)
  print(string.format("%-18s %6.1f s  %.2f MB", name, #samples / RATE, (#samples * 2 + 44) / 1048576))
end

local function copy(group, id, name) write(name, load(group, id)) end

write("ui", mix({
  { "sfx", "ui_move", t = 0.2 }, { "sfx", "ui_move", t = 0.5 }, { "sfx", "ui_move", t = 0.8 },
  { "sfx", "ui_confirm", t = 1.3 }, { "sfx", "ui_back", t = 2.1 }, { "sfx", "ui_join", t = 2.9 },
  { "sfx", "ui_leave", t = 3.9 }, { "sfx", "ui_error", t = 4.8 }, { "sfx", "ui_tick", t = 5.6 },
  { "sfx", "ui_tick", t = 6.6 }, { "sfx", "ui_tick", t = 7.6 }, { "sfx", "ui_warn", t = 8.4 },
  { "sfx", "ui_start", t = 9.6 },
}))

write("start", mix({
  { "crowd", "crowd_bed_a", t = 0, to = 11, g = 0.9, fadeIn = 1.0, fadeOut = 1.5 },
  { "crowd", "crowd_bed_b", t = 0, to = 11, g = 0.9, fadeIn = 1.0, fadeOut = 1.5 },
  { "crowd", "crowd_tension", t = 1.0, to = 6.0, g = 0.9, fadeIn = 3.5, fadeOut = 0.35 },
  { "sfx", "start_lamp", t = 1.5, g = 0.9 },
  { "sfx", "start_tape_release", t = 5.4 }, { "sfx", "start_horn", t = 5.45, g = 0.7 },
  { "crowd", "crowd_roar_1", t = 5.5, g = 0.8 },
}))

write("crash", mix({
  { "sfx", "impact_light_1", t = 0.3 }, { "sfx", "impact_heavy_1", t = 1.4 }, { "sfx", "fence_hit_1", t = 2.6 },
  { "sfx", "crash_light_1", t = 4.0 }, { "crowd", "crowd_gasp_1", t = 4.1, g = 0.8 },
  { "sfx", "recover", t = 5.6 },
  { "sfx", "crash_heavy_1", t = 7.0 }, { "crowd", "crowd_gasp_2", t = 7.1, g = 0.9 },
  { "sfx", "slide_loop", t = 7.2, to = 8.6, g = 0.35, fadeIn = 0.1, fadeOut = 0.6 },
  { "sfx", "scrape_loop", t = 7.3, to = 8.8, g = 0.3, fadeIn = 0.1, fadeOut = 0.6 },
  { "sfx", "red_flag", t = 9.2 }, { "sfx", "restart_horn", t = 11.0 },
}))

write("crowd", mix({
  { "crowd", "crowd_bed_a", t = 0, to = 18, g = 0.9, fadeIn = 1.0, fadeOut = 2.0 },
  { "crowd", "crowd_bed_b", t = 0, to = 18, g = 0.9, fadeIn = 1.0, fadeOut = 2.0 },
  { "crowd", "crowd_gasp_1", t = 3.0 }, { "crowd", "crowd_cheer_1", t = 6.0 }, { "crowd", "crowd_cheer_2", t = 8.5 },
  { "crowd", "crowd_swell", t = 11.0 }, { "sfx", "bell_lastlap", t = 12.2, g = 0.7 },
  { "crowd", "crowd_roar_2", t = 14.0 }, { "sfx", "chequered", t = 14.2, g = 0.7 },
  { "crowd", "crowd_applause", t = 16.5, to = 22, g = 1.0, fadeIn = 0.8, fadeOut = 1.5 },
}))

copy("music", "music_title", "music_title")
copy("music", "music_attract", "music_attract")

write("podium", mix({
  { "music", "jingle_result", t = 0.2, g = 1.0 },
  { "music", "jingle_podium", t = 4.8, g = 1.0 }, { "crowd", "crowd_roar_3", t = 4.9, g = 0.7 },
  { "crowd", "crowd_applause", t = 5.5, to = 18, g = 0.9, fadeIn = 1.5, fadeOut = 2.5 },
  { "music", "jingle_record", t = 12.0, g = 1.0 },
  { "music", "jingle_rematch", t = 15.0, g = 1.0 },
}))
