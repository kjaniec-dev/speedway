-- Simulation world: track, surface, riders, timing. Advanced only through
-- World.step(world, inputs) at a fixed tick rate. Inputs are normalized actions
-- (see src/input/actions.lua), one per rider, regardless of source (keyboard,
-- gamepad, AI, replay, network). Pure Lua 5.1.
local Track = require("src.sim.track")
local Surface = require("src.sim.surface")
local Bike = require("src.sim.bike")
local Laps = require("src.sim.laps")
local rng = require("src.core.rng")

local World = {}

World.HZ = 120
World.DT = 1 / World.HZ

local NEUTRAL = { steer = 0, throttle = false, slide = false }

-- opts = { trackDef = table | track = built track, params = table, seed = number,
--          riders = { { id = "p1", color = "red", u = 0.3 }, ... } }
function World.new(opts)
  local track = opts.track or Track.build(opts.trackDef)
  local w = {
    tick = 0,
    track = track,
    surface = opts.surface or Surface.new(track),
    params = opts.params,
    rng = rng.new(opts.seed or 1),
    riders = {},
  }
  for i, r in ipairs(opts.riders or { { id = "p1", color = "red" } }) do
    local rider = { id = r.id or ("r" .. i), color = r.color or "red", startU = r.u or 0.35 }
    rider.bike = Bike.new(0, 0, 0)
    rider.laps = Laps.new()
    w.riders[i] = rider
    World.resetRider(w, i)
  end
  return w
end

-- Put a rider at rest just behind the start line.
function World.resetRider(w, i)
  local rider = w.riders[i]
  local track = w.track
  local s = track.length - 2.5
  Bike.place(rider.bike, track, s, rider.startU * Track.widthAt(track, s))
  rider.laps = Laps.new()
  rider.laps.lastS = rider.bike.s
end

function World.step(w, inputs)
  w.tick = w.tick + 1
  local dt = World.DT
  for i, rider in ipairs(w.riders) do
    local input = inputs and inputs[i] or NEUTRAL
    Bike.step(rider.bike, input, w.params, dt, w.track, w.surface)
    rider.lastEvent = Laps.update(rider.laps, w.track, rider.bike.s, w.tick)
  end
end

function World.seconds(ticks)
  return ticks / World.HZ
end

-- Serializable snapshot of the dynamic state (for hashing / replays).
function World.snapshot(w)
  local out = { tick = w.tick, rng = w.rng.state, riders = {} }
  for i, r in ipairs(w.riders) do
    local b = r.bike
    out.riders[i] = {
      x = b.x, y = b.y, vx = b.vx, vy = b.vy, h = b.heading, yaw = b.yawRate,
      steer = b.steer, thr = b.throttle, lap = r.laps.lap, best = r.laps.bestLap,
    }
  end
  return out
end

return World
