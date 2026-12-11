-- Bike + rider drawing (G2): pre-rendered sprite frames (tools/art) selected from the live
-- simulation state. Rendering only reads the simulation; all smoothing/hysteresis state lives in
-- per-slot render objects. Sprites are baked at fixed pixel-per-metre sizes (M for 640x512, S for
-- 512x384), so the on-screen enlargement over the physical size is Sprites px / Layout ppm
-- (about 2.1x); collision geometry is never touched.
--
-- A rider is drawn as: ground shadow, front wheel/fork/bars, body (bike + rider). After a fall the
-- bike is a separate lying wreck and the rider a separate figure (tumbling, sliding, lying, getting
-- up, running back); the figure's motion is simulated by effects.lua (render only).
local Layout = require("src.render.layout")
local Sprites = require("src.render.sprites")

local Bikes = {}

-- Helmet colours: same identity colours as the sprite palette (tools/art/palette.lua), used by
-- the HUD, tags and result screens.
Bikes.HELMETS = {
  red = { 0.93, 0.25, 0.20 },
  blue = { 0.18, 0.45, 0.94 },
  white = { 0.95, 0.96, 0.98 },
  yellow = { 1.0, 0.86, 0.14 },
}

local TAU = math.pi * 2
local floor, abs, min, max = math.floor, math.abs, math.min, math.max

local atlas -- current Sprites atlas
local poseIndex = {} -- name -> 0-based pose number
local riding = {} -- 0-based pose numbers usable for riding by lean, with their lean
local figIndex = {} -- figure name -> 0-based
local steerAngles

-- Pose names that are chosen by state rather than by lean.
local STATE_POSES = { start = true, launch = true, lift = true, remount = true }

function Bikes.setResolution(res)
  atlas = Sprites.load(res == "512x384" and "s" or "m")
  local meta = atlas.meta
  steerAngles = meta.steers
  riding = {}
  poseIndex = {}
  for i, p in ipairs(meta.poses) do
    poseIndex[p.name] = i - 1
    if not STATE_POSES[p.name] then riding[#riding + 1] = { idx = i - 1, lean = p.lean } end
  end
  figIndex = {}
  for i, name in ipairs(meta.figures) do figIndex[name] = i - 1 end
  Bikes.anim = {}
end

function Bikes.pxPerMetre() return atlas and atlas.meta.px or 17 end

local function lerpAngle(a, b, t)
  local d = (b - a + math.pi) % TAU - math.pi
  return a + d * t
end

-- Interpolated render pose of a bike between the previous and the current tick.
function Bikes.pose(b, alpha)
  return b.px + (b.x - b.px) * alpha, b.py + (b.y - b.py) * alpha, lerpAngle(b.pheading, b.heading, alpha)
end

local function animFor(slot)
  local a = Bikes.anim[slot]
  if not a then
    a = { pose = poseIndex.straight, liftUntil = 0 }
    Bikes.anim[slot] = a
  end
  return a
end

-- Riding pose from the simulated lean, with hysteresis so the sprite never flickers between
-- two neighbouring lean levels.
local function pickRidingPose(a, lean)
  local best, bestD = riding[1].idx, 1e9
  local curD = 1e9
  for _, p in ipairs(riding) do
    local d = abs(lean - p.lean)
    if d < bestD then best, bestD = p.idx, d end
    if p.idx == a.pose then curD = d end
  end
  if best ~= a.pose and curD - bestD > 0.035 then return best end
  if curD == 1e9 then return best end -- previous pose was a state pose
  return a.pose
end

local function pickSteer(angle)
  local best, bestD = 1, 1e9
  for i, s in ipairs(steerAngles) do
    local d = abs(angle - s)
    if d < bestD then best, bestD = i, d end
  end
  return best
end

local function heading64(h)
  local n = atlas.n
  return floor(h / TAU * n + 0.5) % n
end

-- Shadows: the baked sun shadow, plus optional extra shadows (floodlights: a list of
-- { dx, dy, alpha } pixel offsets). ctx = { shadowAlpha, extraShadows }.
local function drawShadow(set, idx, sx, sy, opacity, ctx)
  local base = ctx and ctx.shadowAlpha or 0.42
  love.graphics.setColor(0.05, 0.03, 0.04, base * opacity)
  atlas:draw(set, idx, sx, sy)
  local extra = ctx and ctx.extraShadows
  if extra then
    for k = 1, #extra do
      local e = extra[k]
      love.graphics.setColor(0.05, 0.03, 0.04, e.alpha * opacity)
      atlas:draw(set, idx, sx + e.dx, sy + e.dy)
    end
  end
end

-- Riding pose by state: start crouch, launch, front lift, remount, else by lean.
local function chooseRidingPose(a, rider, b, now)
  if b.clutch then return poseIndex.start end
  if rider.ghost and rider.ghost.t < 100 and b.speed < 7 then return poseIndex.remount end
  if b.launchT and b.launchT < 0.8 and b.speed < 16 and abs(b.lean or 0) < 0.3 then return poseIndex.launch end
  if b.speed < 2.0 then return poseIndex.start end
  local lean = b.lean or 0
  if (b.ax or 0) > 8.5 and abs(lean) < 0.25 and b.speed < 26 and not b.sliding then a.liftUntil = now + 0.22 end
  if now < a.liftUntil then return poseIndex.lift end
  if b.sliding then lean = lean + 0.06 end
  return pickRidingPose(a, lean)
end

-- rider = { bike, color, ghost }, slot = 1..4, ctx = { shadowAlpha, extraShadows }
function Bikes.draw(L, rider, slot, alpha, ctx)
  local b = rider.bike
  local x, y, h = Bikes.pose(b, alpha)
  local sx, sy = Layout.toScreen(L, x, y)
  sx, sy = floor(sx + 0.5), floor(sy + 0.5)
  local n = atlas.n
  local hi = heading64(h)
  local a = animFor(slot)
  local opacity = (rider.ghost and 0.5) or 1
  local pose = chooseRidingPose(a, rider, b, love.timer.getTime())
  a.pose = pose
  local si = pickSteer(b.steerAngle or 0)
  drawShadow("shadow", pose * n + hi, sx, sy, opacity, ctx)
  love.graphics.setColor(1, 1, 1, opacity)
  atlas:draw("front", (pose * #steerAngles + (si - 1)) * n + hi, sx, sy)
  atlas:draw("body_" .. (rider.color or "red"), pose * n + hi, sx, sy)
end

-- The fallen machine: the first instants still show the slide pose (the bike topples), then the
-- lying wreck. rider = { bike, color, fall, variant }.
function Bikes.drawWreck(L, rider, alpha, ctx)
  local b = rider.bike
  local x, y, h = Bikes.pose(b, alpha)
  local sx, sy = Layout.toScreen(L, x, y)
  sx, sy = floor(sx + 0.5), floor(sy + 0.5)
  local n = atlas.n
  local hi = heading64(h)
  local opacity = (rider.fall and rider.fall.up) and 0.85 or 1
  local variant = rider.variant or 0
  drawShadow("wreckshadow", variant * n + hi, sx, sy, opacity, ctx)
  love.graphics.setColor(1, 1, 1, opacity)
  atlas:draw("wreck_" .. (rider.color or "red"), variant * n + hi, sx, sy)
end

-- Number of wreck variants in the atlas.
function Bikes.wreckVariants() return #atlas.meta.wrecks end

-- The fallen / getting-up rider. body = { x, y, px, py, hd, phd, fig (figure name) } from effects.lua.
function Bikes.drawBody(L, body, color, alpha, ctx)
  local x = body.px + (body.x - body.px) * alpha
  local y = body.py + (body.y - body.py) * alpha
  local hd = lerpAngle(body.phd, body.hd, alpha)
  local sx, sy = Layout.toScreen(L, x, y)
  sx, sy = floor(sx + 0.5), floor(sy + 0.5)
  local nr = atlas.meta.nr
  local idx = (figIndex[body.fig] or 0) * nr + floor(hd / TAU * nr + 0.5) % nr
  drawShadow("ridershadow", idx, sx, sy, 1, ctx)
  love.graphics.setColor(1, 1, 1, 1)
  atlas:draw("rider_" .. (color or "red"), idx, sx, sy)
end

-- Dev visualization: heading (green), velocity (yellow), front wheel (cyan).
function Bikes.drawVectors(L, rider, alpha)
  local b = rider.bike
  local x, y, h = Bikes.pose(b, alpha)
  local sx, sy = Layout.toScreen(L, x, y)
  local len = 10
  love.graphics.setLineWidth(1)
  love.graphics.setColor(0.2, 1, 0.3, 0.9)
  love.graphics.line(sx, sy, sx + math.cos(h) * len, sy - math.sin(h) * len)
  if b.speed > 0.2 then
    local va = math.atan2(b.vy, b.vx)
    local vl = min(30, 4 + b.speed * 1.2)
    love.graphics.setColor(1, 0.9, 0.2, 0.9)
    love.graphics.line(sx, sy, sx + math.cos(va) * vl, sy - math.sin(va) * vl)
  end
  local fa = h + (b.steerAngle or 0)
  love.graphics.setColor(0.3, 0.9, 1, 0.9)
  local fx, fy = sx + math.cos(h) * 6, sy - math.sin(h) * 6
  love.graphics.line(fx, fy, fx + math.cos(fa) * 6, fy - math.sin(fa) * 6)
  local _ = max
end

return Bikes
