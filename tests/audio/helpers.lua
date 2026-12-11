-- Shared test helpers of the audio tests: a recording backend over the real manifest, hand-made fake sessions with
-- exactly the fields the audio layer reads, and the engine group manifest check.
local Null = require("src.audio.backend_null")
local Audio = require("src.audio")

local H = {}

local function readManifest()
  local chunk = loadfile("assets/audio/manifest.lua")
  if not chunk and love and love.filesystem then chunk = love.filesystem.load("assets/audio/manifest.lua") end
  return chunk and chunk() or { entries = {} }
end
H.manifest = readManifest()

-- A full manifest for the catalogue: the real engine entries plus short fake entries for every other catalogue file
-- (the other streams' groups may not be baked yet), so cue and layer logic is exercised either way.
function H.fullManifest()
  local Catalog = require("src.audio.catalog")
  local m = { version = 1, entries = {} }
  for id, e in pairs(H.manifest.entries) do m.entries[id] = e end
  for _, f in ipairs(Catalog.allFiles()) do
    if not m.entries[f.id] then
      local cue = Catalog.byId[f.cue]
      local frames = (cue and cue.loop) and 44100 or 8000
      m.entries[f.id] = { file = f.group .. "/" .. f.id .. ".wav", group = f.group, rate = 22050, frames = frames, bytes = frames * 2 + 44 }
    end
  end
  return m
end

function H.newAudio(opts)
  opts = opts or {}
  local manifest = opts.manifest or H.fullManifest()
  local backend = Null.new{ manifest = manifest, maxPlaying = opts.maxPlaying or 64, seekWorks = opts.seekWorks, record = opts.record }
  local audio = Audio.new{ backend = backend, manifest = manifest, config = opts.config or { max_sources = 32 }, seed = opts.seed or 7,
    settings = opts.settings }
  return audio, backend
end

-- Fake sessions ------------------------------------------------------------------------------------------------
local function bike(i)
  return {
    x = -20 + i * 8, y = 0, speed = 0, throttle = 0, revs = 0, clutch = true, launchT = nil, spin = false, gripUse = 0,
    alphaR = 0, sliding = false, impact = 0, beta = 0, onGrass = false, s = 10 * i, u = 0.5, d = 3,
  }
end

function H.session(opts)
  opts = opts or {}
  local n = opts.riders or 4
  local heat = {
    phase = "grid", flag = "red", tape = { state = "down", t = 0 }, restarts = 0, startNo = 1, decisions = {}, laps = 4,
    riders = {}, track = { length = 200, bounds = { minX = -34, maxX = 34, minY = -16, maxY = 16 } },
    world = { tick = 0, riders = {} }, phaseTick = 0,
  }
  for i = 1, n do
    heat.riders[i] = { slot = i, finished = false, excluded = false, finishTick = nil, finishTime = nil }
    heat.world.riders[i] = { bike = bike(i), fall = nil, out = false, dist = 0 }
  end
  local human = { false, false, false, false }
  for _, slot in ipairs(opts.humans or {}) do human[slot] = true end
  return { state = "heat", heat = heat, human = human }
end

-- Advance the fake session clock by dt seconds (120 Hz ticks).
function H.tick(session, dt)
  session.heat.world.tick = session.heat.world.tick + math.floor(dt * 120 + 0.5)
end

function H.bike(session, i) return session.heat.world.riders[i].bike end

-- Run Audio frames at 60 Hz on a session; `each(frameIndex)` may mutate the session and returns the frame's events.
function H.run(audio, backend, session, frames, ctxExtra, each)
  for f = 1, frames do
    local events = (each and each(f)) or {}
    H.tick(session, 1 / 60)
    local ctx = { mode = "race", session = session, events = events, humans = {} }
    if ctxExtra then for k, v in pairs(ctxExtra) do ctx[k] = v end end
    audio:update(1 / 60, ctx)
    backend.advance(1 / 60)
  end
end

return H
