-- Group "music": three loops (title, attract, race) and four jingles (result, podium, record, rematch), rendered from
-- the composition data in tools/audio/music/*.lua by the subtractive synth voices of tools/audio/music/voices.lua.
-- Original material, no samples. Loops are a whole number of bars at 130 BPM and carry loop = { first = 1, last = frames }.
-- Use as a baker group (`luajit tools/audio/bake.lua music`) or build one item with `require(...).build("jingle_record")`.
local Render = require("tools.audio.music.render")
local Title = require("tools.audio.music.title")
local Attract = require("tools.audio.music.attract")
local Race = require("tools.audio.music.race")
local Jingles = require("tools.audio.music.jingles")
local Catalog = require("src.audio.catalog")

local SPECS = {
  music_title = Title.spec,
  music_attract = Attract.spec,
  music_race = Race.spec,
}
for id, spec in pairs(Jingles.specs) do SPECS[id] = spec end

local M = {}

function M.ids()
  local out = {}
  for _, f in ipairs(Catalog.allFiles()) do
    if f.group == "music" then out[#out + 1] = f.id end
  end
  return out
end

function M.build(id)
  local spec = assert(SPECS[id], "no music spec for " .. id)
  local samples, info = Render.render(spec)
  local item = {
    id = id, samples = samples, rate = 22050,
    meta = {
      generator = "music.render", seed = spec.seed, bpm = info.bpm, bars = info.bars, beats = info.beats, kind = spec.kind,
      peakTarget = spec.peak,
    },
  }
  if spec.kind == "loop" then item.loop = { first = 1, last = #samples } end
  return item
end

M.specs = SPECS

return setmetatable(M, { __call = function()
  local items = {}
  for _, id in ipairs(M.ids()) do items[#items + 1] = M.build(id) end
  return items
end })
