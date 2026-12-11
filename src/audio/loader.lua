-- Loader: turns the catalogue + the baked manifest into pre-allocated source pools. Every source of the game is
-- created HERE, once, at Audio.new time (a loaded source plus clones); nothing is created while playing, and
-- `bank.created` never grows afterwards (a test asserts it, against the backend's own counter too).
-- Pure Lua 5.1; the backend is injected.
local Catalog = require("src.audio.catalog")

local Loader = {}

local ceil, min, max, floor = math.ceil, math.min, math.max, math.floor

-- Number of sources for one file of a cue.
local function poolSize(cue, config)
  if cue == "engine_loop" then return config.engine_clones or 3 end
  if cue.loop then return max(1, cue.voices) end
  return max(1, min(cue.voices, ceil(cue.voices / cue.variants) + 1))
end

function Loader.load(opts)
  local backend, manifest = opts.backend, opts.manifest
  local root = opts.root or "assets/audio/"
  local config = opts.config or {}
  local bank = { files = {}, cues = {}, engine = {}, missing = {}, created = 0, loadFailures = 0 }
  local entries = (manifest and manifest.entries) or {}

  for _, f in ipairs(Catalog.allFiles()) do
    local e = entries[f.id]
    if not e then
      bank.missing[#bank.missing + 1] = f.id
    else
      local cue = Catalog.byId[f.cue] or "engine_loop"
      local dur = e.frames / e.rate
      local kind = "static"
      local streamAbove = config.stream_seconds or 12
      if cue ~= "engine_loop" and cue.group == "music" and config.stream_music ~= false and dur > streamAbove then
        kind = "stream"
      end
      local n = kind == "stream" and 1 or poolSize(cue, config)
      local first = backend.load(root .. e.file, kind)
      if not first then
        bank.loadFailures = bank.loadFailures + 1
        bank.missing[#bank.missing + 1] = f.id
      else
        local sources = { first }
        bank.created = bank.created + 1
        for i = 2, n do
          local ok, c = pcall(first.clone, first)
          if ok and c then
            sources[i] = c
            bank.created = bank.created + 1
          end
        end
        local rec = {
          id = f.id, group = f.group, cueId = f.cue, cue = cue ~= "engine_loop" and cue or nil,
          sources = sources, duration = dur, frames = e.frames, rate = e.rate,
          loop = e.loop, meta = e.meta, kind = kind,
          bus = cue ~= "engine_loop" and cue.bus or "engines",
          isLoop = cue == "engine_loop" or cue.loop or false,
        }
        bank.files[f.id] = rec
        if cue ~= "engine_loop" then
          local c = bank.cues[cue.id]
          if not c then
            c = { cue = cue, files = {} }
            bank.cues[cue.id] = c
          end
          c.files[#c.files + 1] = rec
        end
      end
    end
  end

  -- the engine loop family, indexed by character and anchor
  local E = Catalog.ENGINE
  for _, ch in ipairs(E.characters) do
    local list = {}
    for _, anchor in ipairs(E.anchors) do
      local on, off = bank.files[Catalog.engineId(ch, anchor, "on")], bank.files[Catalog.engineId(ch, anchor, "off")]
      if on and off then
        local pulses = on.meta and on.meta.pulses or floor(on.duration * anchor / 120 + 0.5)
        list[#list + 1] = {
          anchor = anchor, on = on, off = off, pulses = pulses, duration = on.duration,
          period = on.duration / pulses, -- seconds of source time per firing pulse
          rpm = 120 * pulses / on.duration, -- the rpm this loop really represents
        }
      end
    end
    if #list > 0 then bank.engine[ch] = list end
  end
  bank.hasEngine = next(bank.engine) ~= nil
  return bank
end

return Loader
