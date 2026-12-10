-- Bike + rider drawing (G2): pre-rendered sprite frames (tools/art) selected from the live
-- simulation state. Rendering only reads the simulation; all smoothing/hysteresis state lives in
-- per-slot render objects. Sprites are baked at fixed pixel-per-metre sizes (M for 640x512, S for
-- 512x384), so the on-screen enlargement over the physical size is Sprites px / Layout ppm
-- (about 2.1x); collision geometry is never touched.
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
local riding = {} -- 0-based pose numbers usable for riding, with their lean
local steerAngles

function Bikes.setResolution(res)
  atlas = Sprites.load(res == "512x384" and "s" or "m")
  local meta = atlas.meta
  steerAngles = meta.steers
  riding = {}
  for i, p in ipairs(meta.poses) do
    poseIndex[p.name] = i - 1
    if p.name ~= "start" and p.name ~= "down" then riding[#riding + 1] = { idx = i - 1, lean = p.lean } end
  end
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
    a = { pose = poseIndex.straight, steer = 4 }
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
  if curD == 1e9 then return best end -- previous pose was start/down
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

-- rider = { bike, color, fall, ghost }, slot = 1..4, ctx = { shadowAlpha }
function Bikes.draw(L, rider, slot, alpha, ctx)
  local b = rider.bike
  local x, y, h = Bikes.pose(b, alpha)
  local sx, sy = Layout.toScreen(L, x, y)
  sx, sy = floor(sx + 0.5), floor(sy + 0.5)
  local n = atlas.n
  local hi = floor(h / TAU * n + 0.5) % n
  local a = animFor(slot)
  local fallen = rider.fall ~= nil
  local ghost = rider.ghost and not fallen

  local pose
  if fallen then
    pose = poseIndex.down
  elseif b.speed < 2.5 then
    pose = poseIndex.start
  else
    local lean = b.lean or 0
    if b.sliding then lean = lean + 0.06 end
    pose = pickRidingPose(a, lean)
  end
  a.pose = pose
  local si = pickSteer(b.steerAngle or 0)
  local opacity = 1
  if ghost then opacity = 0.5 elseif fallen and rider.fall.up then opacity = 0.75 end

  -- shadow first (sun from the upper left is baked into the frame)
  love.graphics.setColor(0.05, 0.03, 0.04, (ctx and ctx.shadowAlpha or 0.42) * opacity)
  atlas:draw("shadow", pose * n + hi, sx, sy)
  love.graphics.setColor(1, 1, 1, opacity)
  if not fallen then
    atlas:draw("front", (pose * #steerAngles + (si - 1)) * n + hi, sx, sy)
  end
  atlas:draw("body_" .. (rider.color or "red"), pose * n + hi, sx, sy)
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
