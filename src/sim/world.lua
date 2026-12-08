-- Simulation world: track, surface, riders, timing, contact and crashes. Advanced only
-- through World.step(world, inputs) at a fixed tick rate. Inputs are normalized actions
-- (see src/input/actions.lua), one per rider, regardless of source (keyboard,
-- gamepad, AI, replay, network). Pure Lua 5.1.
local Track = require("src.sim.track")
local Surface = require("src.sim.surface")
local Bike = require("src.sim.bike")
local Laps = require("src.sim.laps")
local Contact = require("src.sim.contact")
local Crash = require("src.sim.crash")
local Rules = require("src.sim.rules")
local rng = require("src.core.rng")

local World = {}

World.HZ = 120
World.DT = 1 / World.HZ

local NEUTRAL = { steer = 0, throttle = false, slide = false }

-- opts = { trackDef = table | track = built track, params = table, rules = table, seed = number,
--          riders = { { id = "p1", color = "red", u = 0.3 }, ... } }
function World.new(opts)
  local track = opts.track or Track.build(opts.trackDef)
  local w = {
    tick = 0,
    track = track,
    surface = opts.surface or Surface.new(track),
    params = opts.params,
    rules = opts.rules or Rules.build(nil),
    rng = rng.new(opts.seed or 1),
    riders = {},
    events = {}, pending = {}, inStep = false,
  }
  for i, r in ipairs(opts.riders or { { id = "p1", color = "red" } }) do
    local rider = {
      id = r.id or ("r" .. i), color = r.color or "red", slot = r.slot or i,
      startU = r.u or 0.35,
      bike = Bike.new(0, 0, 0), laps = Laps.new(),
      invMass = 1, grace = 0, out = false,
    }
    w.riders[i] = rider
    World.resetRider(w, i)
  end
  return w
end

-- Race progress of a rider: signed distance of the front axle along the track from the
-- start line (negative behind it), accumulated without wrapping.
local function frontPoint(w, b)
  local c, s = math.cos(b.heading), math.sin(b.heading)
  return b.x + c * w.params.cg_front, b.y + s * w.params.cg_front
end

function World.syncProgress(w, rider, relativeToLine)
  local fx, fy = frontPoint(w, rider.bike)
  local s, _, idx = Track.project(w.track, fx, fy, nil)
  rider.fIdx, rider.fS = idx, s
  if relativeToLine then
    -- behind the line counts negative: a front axle in the last half of the lap
    rider.dist = (s > w.track.length / 2) and (s - w.track.length) or s
  end
  rider.prevDist = rider.dist
end

local function updateProgress(w, rider)
  local fx, fy = frontPoint(w, rider.bike)
  local s, _, idx = Track.project(w.track, fx, fy, rider.fIdx)
  local len = w.track.length
  local ds = s - rider.fS
  if ds > len / 2 then ds = ds - len elseif ds < -len / 2 then ds = ds + len end
  rider.fIdx, rider.fS = idx, s
  rider.prevDist = rider.dist
  rider.dist = rider.dist + ds
end

-- Put a rider at rest just behind the start line.
function World.resetRider(w, i)
  local rider = w.riders[i]
  local track = w.track
  local s = track.length - 2.5
  Bike.place(rider.bike, track, s, rider.startU * Track.widthAt(track, s))
  rider.laps = Laps.new()
  rider.laps.lastS = rider.bike.s
  rider.fall, rider.ghost, rider.out, rider.grace, rider.slipT = nil, nil, false, 0, 0
  rider.invMass = 1
  World.syncProgress(w, rider, true)
end

-- Place a rider at track coordinates, at rest, facing along the track.
function World.placeRider(w, i, s, d)
  local rider = w.riders[i]
  Bike.place(rider.bike, w.track, s, d)
  rider.laps = Laps.new()
  rider.laps.lastS = rider.bike.s
  rider.fall, rider.ghost, rider.grace, rider.slipT = nil, nil, 0, 0
  rider.invMass = 1
  World.syncProgress(w, rider, true)
end

function World.step(w, inputs)
  w.tick = w.tick + 1
  w.events, w.pending, w.inStep = w.pending, {}, true
  local dt = World.DT
  local riders = w.riders
  for i, rider in ipairs(riders) do
    if not rider.out then
      local b = rider.bike
      if rider.fall then
        Bike.tumble(b, w.rules.crash.decel, dt, w.track, w.params)
      else
        Bike.step(b, (inputs and inputs[i]) or NEUTRAL, w.params, dt, w.track, w.surface)
      end
      updateProgress(w, rider)
      rider.lastEvent = Laps.update(rider.laps, w.track, b.s, w.tick)
      Crash.checkSolo(w, i)
    end
  end
  local n = #riders
  for i = 1, n - 1 do
    local ri = riders[i]
    if not ri.out and not ri.ghost then
      for j = i + 1, n do
        local rj = riders[j]
        if not rj.out and not rj.ghost then
          local ev = Contact.resolve(w, i, j)
          if ev then
            w.events[#w.events + 1] = ev
            Crash.contact(w, ev)
          end
        end
      end
    end
  end
  for i = 1, n do Crash.update(w, i) end
  w.inStep = false
  return w.events
end

function World.seconds(ticks)
  return ticks / World.HZ
end

-- Live order of riders by race distance (front first). Ties keep the lower index.
function World.order(w)
  local idx = {}
  for i, r in ipairs(w.riders) do if not r.out then idx[#idx + 1] = i end end
  table.sort(idx, function(a, b)
    local da, db = w.riders[a].dist, w.riders[b].dist
    if da ~= db then return da > db end
    return a < b
  end)
  return idx
end

-- Serializable snapshot of the dynamic state (for hashing / replays).
function World.snapshot(w)
  local out = { tick = w.tick, rng = w.rng.state, riders = {} }
  for i, r in ipairs(w.riders) do
    local b = r.bike
    out.riders[i] = {
      x = b.x, y = b.y, vx = b.vx, vy = b.vy, h = b.heading, yaw = b.yawRate,
      steer = b.steer, thr = b.throttle, lap = r.laps.lap, best = r.laps.bestLap,
      dist = r.dist, fall = r.fall and r.fall.t or -1, out = r.out and 1 or 0,
      revs = b.revs, wob = b.wobble,
    }
  end
  return out
end

return World
