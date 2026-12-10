-- G0 placeholder motorcycle drawing (vector shapes on the pixel canvas).
-- Shows heading vs. motion clearly: frame and rear wheel along the heading, front
-- wheel at its real steering angle (opposite lock is visible), rider body and helmet
-- shifted by lean, left foot out in slides, soft shadow.
-- Riders are drawn DRAW_SCALE times larger than physical size (arcade readability).
local Layout = require("src.render.layout")

local Bikes = {}

Bikes.DRAW_SCALE = 1.8

Bikes.HELMETS = {
  red = { 0.92, 0.16, 0.14 },
  blue = { 0.18, 0.42, 0.95 },
  white = { 0.96, 0.96, 0.96 },
  yellow = { 1.0, 0.86, 0.12 },
}

local function lerpAngle(a, b, t)
  local d = (b - a + math.pi) % (2 * math.pi) - math.pi
  return a + d * t
end

-- Interpolated render pose of a bike between the previous and the current tick.
function Bikes.pose(b, alpha)
  return b.px + (b.x - b.px) * alpha, b.py + (b.y - b.py) * alpha, lerpAngle(b.pheading, b.heading, alpha)
end

local function rect(x, y, w, h) love.graphics.rectangle("fill", x, y, w, h) end

-- love.graphics.setColor that multiplies in the current bike opacity (ghost bikes)
local opacity = 1
local function setColor(r, g, b, a)
  if type(r) == "table" then r, g, b, a = r[1], r[2], r[3], r[4] end
  love.graphics.setColor(r, g, b, (a or 1) * opacity)
end

function Bikes.draw(L, rider, alpha, params)
  local b = rider.bike
  local x, y, h = Bikes.pose(b, alpha)
  local sx, sy = Layout.toScreen(L, x, y)
  local k = L.ppm * Bikes.DRAW_SCALE
  local a, rr = params.cg_front, params.cg_rear
  local lean = b.lean or 0
  local helmet = Bikes.HELMETS[rider.color] or Bikes.HELMETS.red
  local fallen = rider.fall ~= nil
  opacity = (rider.ghost and not fallen) and 0.5 or 1
  if fallen and rider.fall.up then opacity = 0.6 end

  -- shadow (sun from upper left)
  love.graphics.push()
  love.graphics.translate(sx + 2, sy + 2)
  love.graphics.rotate(-h)
  love.graphics.scale(k, k)
  setColor(0, 0, 0, 0.32)
  love.graphics.ellipse("fill", -0.05, 0, 0.95, 0.32)
  love.graphics.pop()

  love.graphics.push()
  love.graphics.translate(sx, sy)
  love.graphics.rotate(-h) -- world counterclockwise -> screen rotation (y is flipped)
  love.graphics.scale(k, k)
  -- local frame: +x forward, +y = rider's RIGHT on screen (world left is -y here)

  -- rear tyre
  setColor(0.08, 0.08, 0.09)
  rect(-rr - 0.32, -0.09, 0.62, 0.18)
  -- frame & engine
  setColor(0.55, 0.57, 0.6)
  rect(-rr, -0.06, a + rr - 0.1, 0.12)
  setColor(0.75, 0.2, 0.1)
  rect(-0.15, -0.09, 0.3, 0.18) -- engine/tank block
  -- front wheel at its steering angle
  love.graphics.push()
  love.graphics.translate(a, 0)
  love.graphics.rotate(-(b.steerAngle or 0))
  setColor(0.1, 0.1, 0.11)
  rect(-0.26, -0.06, 0.52, 0.12)
  setColor(0.8, 0.8, 0.82)
  rect(-0.05, -0.3, 0.07, 0.6) -- handlebar
  love.graphics.pop()

  -- rider: body shifted towards the inside of the turn (world left = local -y); a fallen
  -- rider lies beside the bike
  local off = -lean * 0.45
  if fallen then off = 0.55 end
  setColor(0.12, 0.12, 0.14)
  love.graphics.ellipse("fill", -0.12, off * 0.6, 0.3, 0.26) -- torso/kevlars
  setColor(helmet[1] * 0.55, helmet[2] * 0.55, helmet[3] * 0.55)
  love.graphics.ellipse("fill", -0.12, off * 0.6, 0.22, 0.2) -- race bib in team colour
  -- left foot out while sliding
  if b.sliding then
    setColor(0.65, 0.65, 0.7)
    love.graphics.ellipse("fill", 0.35, -0.42, 0.14, 0.07)
  end
  -- helmet with dark outline for contrast
  local hx, hy = 0.18, off
  setColor(0.05, 0.05, 0.05)
  love.graphics.circle("fill", hx, hy, 0.21)
  setColor(helmet)
  love.graphics.circle("fill", hx, hy, 0.17)
  setColor(1, 1, 1, 0.5)
  love.graphics.circle("fill", hx - 0.04, hy - 0.05, 0.05)
  love.graphics.pop()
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
    local vl = math.min(30, 4 + b.speed * 1.2)
    love.graphics.setColor(1, 0.9, 0.2, 0.9)
    love.graphics.line(sx, sy, sx + math.cos(va) * vl, sy - math.sin(va) * vl)
  end
  local fa = h + (b.steerAngle or 0)
  love.graphics.setColor(0.3, 0.9, 1, 0.9)
  local fx, fy = sx + math.cos(h) * 6, sy - math.sin(h) * 6
  love.graphics.line(fx, fy, fx + math.cos(fa) * 6, fy - math.sin(fa) * 6)
end

return Bikes
