-- The audio catalogue: every sound the game may play, as data. Pure Lua 5.1 (no LÖVE).
--
-- This file is the CONTRACT between the baker (tools/audio/synth/*, which must produce every id listed here, as
-- assets/audio/<group>/<file id>.wav) and the runtime (src/audio/*, which plays them). A test checks that
-- catalogue and baked manifest agree exactly.
--
--   id        cue name used by the runtime
--   group     baker group = sub-folder of assets/audio ("engine" | "sfx" | "crowd" | "music")
--   bus       "engines" | "effects" | "crowd" | "music"
--   variants  n > 1: files are <id>_1 .. <id>_n (the runtime rotates through them); default 1 = file <id>
--   loop      true: the file loops over the span given in the manifest (loop.first..loop.last) or the whole file
--   voices    polyphony cap for this cue (oldest is stolen); default 1
--   prio      1 (can be dropped) .. 10 (never dropped) when the global source cap is reached
--   duck      music is ducked for this cue (start, crash, finish)
local Catalog = {}

-- Engine loop family (see docs/G3-PLAN.md section 5.2). File id: engine_<character>_<anchor>_<on|off>.
Catalog.ENGINE = {
  characters = { "tight", "deep" },
  anchors = { 2200, 3200, 4600, 6400, 8400, 10400 }, -- rpm of each baked loop; runtime pitch-shifts within about +-20 %
  layers = { "on", "off" },                          -- full pulses / overrun (phase-locked, same length)
}
function Catalog.engineId(character, anchor, layer)
  return ("engine_%s_%d_%s"):format(character, anchor, layer)
end

local list = {
  -- menu and machine events
  { id = "ui_move", group = "sfx", bus = "effects", voices = 2, prio = 3 },
  { id = "ui_confirm", group = "sfx", bus = "effects", voices = 2, prio = 4 },
  { id = "ui_back", group = "sfx", bus = "effects", voices = 2, prio = 4 },
  { id = "ui_join", group = "sfx", bus = "effects", voices = 4, prio = 5 },
  { id = "ui_leave", group = "sfx", bus = "effects", voices = 2, prio = 4 },
  { id = "ui_error", group = "sfx", bus = "effects", voices = 1, prio = 4 },
  { id = "ui_tick", group = "sfx", bus = "effects", voices = 1, prio = 3 }, -- STILL THERE? countdown
  { id = "ui_warn", group = "sfx", bus = "effects", voices = 1, prio = 5 },
  { id = "ui_start", group = "sfx", bus = "effects", voices = 1, prio = 6 }, -- START pressed on OPTIONS
  -- the start procedure (driven by heat.phase / tape / flag)
  { id = "start_lamp", group = "sfx", bus = "effects", voices = 1, prio = 8, duck = true },
  { id = "start_tape_release", group = "sfx", bus = "effects", voices = 1, prio = 9, duck = true },
  { id = "start_horn", group = "sfx", bus = "effects", voices = 1, prio = 8 },
  -- engine one-shots (engines bus)
  { id = "launch_bark", group = "engine", bus = "engines", variants = 2, voices = 4, prio = 7 },
  { id = "stall", group = "engine", bus = "engines", voices = 2, prio = 6 },
  { id = "restart_bark", group = "engine", bus = "engines", voices = 2, prio = 6 },
  { id = "limiter_stutter", group = "engine", bus = "engines", voices = 2, prio = 4 },
  -- riding layers (looped, per rider, gain from state)
  { id = "slide_loop", group = "sfx", bus = "effects", loop = true, voices = 4, prio = 5 },
  { id = "gravel_loop", group = "sfx", bus = "effects", loop = true, voices = 4, prio = 4 },
  { id = "scrape_loop", group = "sfx", bus = "effects", loop = true, voices = 4, prio = 6 },
  { id = "roost", group = "sfx", bus = "effects", variants = 3, voices = 3, prio = 2 },
  -- contact and crashes
  { id = "impact_light", group = "sfx", bus = "effects", variants = 3, voices = 3, prio = 5 },
  { id = "impact_heavy", group = "sfx", bus = "effects", variants = 3, voices = 3, prio = 7, duck = true },
  { id = "fence_hit", group = "sfx", bus = "effects", variants = 3, voices = 3, prio = 7 },
  { id = "crash_light", group = "sfx", bus = "effects", variants = 2, voices = 3, prio = 8, duck = true },
  { id = "crash_heavy", group = "sfx", bus = "effects", variants = 2, voices = 2, prio = 9, duck = true },
  { id = "recover", group = "sfx", bus = "effects", voices = 2, prio = 5 },
  -- referee and race events
  { id = "red_flag", group = "sfx", bus = "effects", voices = 1, prio = 9 },
  { id = "restart_horn", group = "sfx", bus = "effects", voices = 1, prio = 8 },
  { id = "warning", group = "sfx", bus = "effects", voices = 1, prio = 7 },
  { id = "penalty", group = "sfx", bus = "effects", voices = 1, prio = 7 },
  { id = "excluded", group = "sfx", bus = "effects", voices = 1, prio = 8 },
  { id = "bell_lastlap", group = "sfx", bus = "effects", voices = 1, prio = 8 },
  { id = "finish_pass", group = "sfx", bus = "effects", voices = 4, prio = 6 },
  { id = "chequered", group = "sfx", bus = "effects", voices = 1, prio = 9, duck = true },
  -- crowd (bus "crowd")
  { id = "crowd_bed_a", group = "crowd", bus = "crowd", loop = true, voices = 1, prio = 3 },
  { id = "crowd_bed_b", group = "crowd", bus = "crowd", loop = true, voices = 1, prio = 3 },
  { id = "crowd_tension", group = "crowd", bus = "crowd", loop = true, voices = 1, prio = 3 },
  { id = "crowd_gasp", group = "crowd", bus = "crowd", variants = 3, voices = 2, prio = 4 },
  { id = "crowd_cheer", group = "crowd", bus = "crowd", variants = 3, voices = 2, prio = 4 },
  { id = "crowd_roar", group = "crowd", bus = "crowd", variants = 3, voices = 2, prio = 5 },
  { id = "crowd_swell", group = "crowd", bus = "crowd", voices = 1, prio = 4 },
  { id = "crowd_applause", group = "crowd", bus = "crowd", loop = true, voices = 1, prio = 4 },
  -- music (bus "music"); loops carry loop points in the manifest
  { id = "music_title", group = "music", bus = "music", loop = true, voices = 1, prio = 10 },
  { id = "music_attract", group = "music", bus = "music", loop = true, voices = 1, prio = 10 },
  { id = "music_race", group = "music", bus = "music", loop = true, voices = 1, prio = 10 },
  { id = "jingle_result", group = "music", bus = "music", voices = 1, prio = 10 },
  { id = "jingle_podium", group = "music", bus = "music", voices = 1, prio = 10 },
  { id = "jingle_record", group = "music", bus = "music", voices = 1, prio = 10 },
  { id = "jingle_rematch", group = "music", bus = "music", voices = 1, prio = 10 },
}

Catalog.list = list
Catalog.byId = {}
for _, c in ipairs(list) do
  c.variants = c.variants or 1
  c.voices = c.voices or 1
  Catalog.byId[c.id] = c
end

-- File ids the baker must produce for one cue (id, or id_1 .. id_n).
function Catalog.files(cue)
  local c = type(cue) == "string" and Catalog.byId[cue] or cue
  if c.variants <= 1 then return { c.id } end
  local out = {}
  for i = 1, c.variants do out[i] = c.id .. "_" .. i end
  return out
end

-- Every file id of the catalogue, engine loop family included, with its baker group.
function Catalog.allFiles()
  local out = {}
  for _, c in ipairs(list) do
    for _, f in ipairs(Catalog.files(c)) do out[#out + 1] = { id = f, group = c.group, cue = c.id } end
  end
  local E = Catalog.ENGINE
  for _, ch in ipairs(E.characters) do
    for _, a in ipairs(E.anchors) do
      for _, l in ipairs(E.layers) do
        out[#out + 1] = { id = Catalog.engineId(ch, a, l), group = "engine", cue = "engine_loop" }
      end
    end
  end
  return out
end

return Catalog
