-- Fallen rider (render only, pure Lua: no LÖVE). When a rider falls he leaves the bike: a figure is
-- thrown off with the bike's velocity plus a sideways kick, tumbles, slides on the front or back,
-- lies, and once the simulation stands the bike up again (fall.up) kneels, stands and runs back to
-- it. The figure never touches the simulation: it has its own tiny integrator and the caller's random
-- generator (the effects one, never the simulation's). Positions are kept on the racing surface
-- (kerb to fence) using the track geometry.
local Track = require("src.sim.track")

local Fallen = {}

local floor, sqrt, max, min, cos, sin = math.floor, math.sqrt, math.max, math.min, math.cos, math.sin
local ATAN2 = math.atan2 or math.atan
local TAU = math.pi * 2

local BODY_DECEL = 8.5
local WRECKS = { 0, 1, 3 } -- lying on the left / on the right / skidding; 2 = upside down (serious falls)

-- rnd: object with :random(); world: simulation world; i: rider slot; ev: the fall event
function Fallen.spawn(rnd, world, i, ev)
  local b = world.riders[i].bike
  local h = b.heading
  local side = (rnd:random() < 0.5) and 1 or -1
  local kick = (1.2 + rnd:random() * 2.2) * side
  local vx = b.vx * 0.92 - sin(h) * kick
  local vy = b.vy * 0.92 + cos(h) * kick
  local sp = sqrt(vx * vx + vy * vy)
  local hd = (sp > 1) and ATAN2(vy, vx) or h
  return {
    x = b.x, y = b.y, px = b.x, py = b.y, hd = hd, phd = hd, vx = vx, vy = vy,
    t = 0, phase = "air", fig = "tumble_a",
    spin = (rnd:random() < 0.5 and -1 or 1) * (6 + rnd:random() * 5),
    onBack = rnd:random() < 0.45, curl = rnd:random() < 0.5,
    airT = 0.22 + rnd:random() * 0.22 + (ev.serious and 0.15 or 0),
    variant = ev.serious and 2 or WRECKS[1 + floor(rnd:random() * 3)], -- wreck variant (atlas index)
  }
end

-- A fall that began before anyone was listening (dev fast-forward): a resting figure beside the bike.
function Fallen.fallback(i, rider)
  local b = rider.bike
  local h = b.heading
  local up = rider.fall.up
  local x, y = b.x + cos(h + 2.0) * 0.9, b.y + sin(h + 2.0) * 0.9
  return {
    x = x, y = y, px = x, py = y, hd = h + 0.7, phd = h + 0.7, vx = 0, vy = 0, t = 0,
    phase = up and "stand" or "lie", fig = up and "stand" or "sprawl", spin = 0, onBack = false, curl = false,
    airT = 0, variant = (i - 1) % 4,
  }
end

local function turnTowards(from, to, rate)
  local dd = (to - from + math.pi) % TAU - math.pi
  return from + dd * min(1, rate)
end

-- Advance one fixed step (dt seconds). bd: the body from spawn/fallback; rider: the world rider.
function Fallen.step(bd, world, rider, dt)
  if not bd then return end
  local b = rider.bike
  bd.px, bd.py, bd.phd = bd.x, bd.y, bd.hd
  bd.t = bd.t + dt
  local f = rider.fall
  if f and f.up and bd.phase ~= "kneel" and bd.phase ~= "stand" and bd.phase ~= "run" then
    bd.phase, bd.t = "kneel", 0
    bd.vx, bd.vy = 0, 0
  end
  local ph = bd.phase
  if ph == "air" then
    bd.fig = (floor(bd.t * 9) % 2 == 0) and "tumble_a" or "tumble_b"
    bd.hd = bd.hd + bd.spin * dt
    local k = 1 - 0.8 * dt
    bd.vx, bd.vy = bd.vx * k, bd.vy * k
    if bd.t >= bd.airT then bd.phase, bd.t = "slide", 0 end
  elseif ph == "slide" then
    local sp = sqrt(bd.vx * bd.vx + bd.vy * bd.vy)
    if sp > 0.5 then
      local ns = max(0, sp - BODY_DECEL * dt)
      bd.vx, bd.vy = bd.vx * ns / sp, bd.vy * ns / sp
      -- the figure turns towards the travel direction while it scrubs speed off
      bd.hd = turnTowards(bd.hd, ATAN2(bd.vy, bd.vx), 7 * dt)
      bd.fig = bd.onBack and "slide_back" or "slide_front"
      if sp > 3.5 and bd.t < 0.5 and bd.curl then bd.fig = "curl" end
    else
      bd.phase, bd.t, bd.vx, bd.vy = "lie", 0, 0, 0
      bd.fig = bd.curl and "curl" or "sprawl"
    end
  elseif ph == "lie" then
    bd.vx, bd.vy = 0, 0
  elseif ph == "kneel" then
    bd.fig = "kneel"
    bd.vx, bd.vy = 0, 0
    bd.hd = turnTowards(bd.hd, ATAN2(b.y - bd.y, b.x - bd.x), 6 * dt)
    if bd.t > 0.55 then bd.phase, bd.t = "stand", 0 end
  elseif ph == "stand" then
    bd.fig = "stand"
    if bd.t > 0.3 then bd.phase, bd.t = "run", 0 end
  elseif ph == "run" then
    local dx, dy = b.x - bd.x, b.y - bd.y
    local d = sqrt(dx * dx + dy * dy)
    bd.hd = ATAN2(dy, dx)
    if d > 1.1 then
      bd.fig = "run"
      bd.vx, bd.vy = dx / d * 2.4, dy / d * 2.4
    else
      bd.fig = "stand"
      bd.vx, bd.vy = 0, 0
    end
  end
  bd.x, bd.y = bd.x + bd.vx * dt, bd.y + bd.vy * dt
  -- stay on the racing surface: between the kerb and the air fence
  local tr = world.track
  if tr then
    local s, d, idx, w = Track.project(tr, bd.x, bd.y, bd.idx)
    bd.idx = idx
    local lo, hi = 0.35, w - 0.25
    if d < lo or d > hi then
      bd.x, bd.y = Track.pointAt(tr, s, (d < lo) and lo or hi)
      bd.vx, bd.vy = bd.vx * 0.5, bd.vy * 0.5
    end
  end
end

return Fallen
