-- Render-only effects: tyre marks on a persistent fading canvas and dust particles.
-- Uses LÖVE's own RNG (never the simulation RNG), so effects never affect gameplay.
local Layout = require("src.render.layout")

local Effects = {}
Effects.__index = Effects

local MAX_DUST = 700

function Effects.new(L)
  local self = setmetatable({}, Effects)
  self.L = L
  self.marks = love.graphics.newCanvas(L.w, L.h)
  self.marks:setFilter("nearest", "nearest")
  self.dust = {}
  self.fadeTimer = 0
  self.last = {}
  self.rnd = love.math.newRandomGenerator(1234)
  return self
end

function Effects:clear()
  love.graphics.push("all")
  love.graphics.setCanvas(self.marks)
  love.graphics.clear(0, 0, 0, 0)
  love.graphics.pop()
  self.dust = {}
  self.last = {}
end

local function rearWheel(b, params)
  local c, s = math.cos(b.heading), math.sin(b.heading)
  return b.x - c * params.cg_rear, b.y - s * params.cg_rear
end

-- Called once per simulation tick with the world state.
function Effects:tick(world, dt)
  local L = self.L
  local params = world.params
  love.graphics.push("all")
  love.graphics.setCanvas(self.marks)
  love.graphics.setLineStyle("rough")
  for i, rider in ipairs(world.riders) do
    local b = rider.bike
    local rx, ry = rearWheel(b, params)
    local last = self.last[i]
    local slip = math.abs(b.alphaR or 0)
    local intensity = math.min(1, slip * 2.5 + (b.spin and 0.35 or 0)) * math.min(1, b.speed / 4)
    if last and intensity > 0.12 and not b.onGrass then
      local x1, y1 = Layout.toScreen(L, last[1], last[2])
      local x2, y2 = Layout.toScreen(L, rx, ry)
      love.graphics.setColor(0.18, 0.1, 0.05, 0.22 * intensity)
      love.graphics.setLineWidth(math.max(1, L.ppm * 0.25))
      love.graphics.line(x1, y1, x2, y2)
    end
    self.last[i] = { rx, ry }

    -- dust: thrown sideways/backwards from the rear wheel when it slides or spins
    local rate = (slip * 3 + (b.spin and 0.6 or 0)) * math.min(1, b.speed / 6)
    if b.onGrass then rate = rate * 0.2 end
    if rate > 0.15 and #self.dust < MAX_DUST and self.rnd:random() < rate * 0.6 then
      local c, s = math.cos(b.heading), math.sin(b.heading)
      local side = (b.alphaR or 0) > 0 and 1 or -1
      local spread = self.rnd:random() * 2 - 1
      self.dust[#self.dust + 1] = {
        x = rx, y = ry,
        vx = b.vx * 0.25 - c * 3 + (-s) * side * 2.5 + spread,
        vy = b.vy * 0.25 - s * 3 + c * side * 2.5 + spread,
        life = 0, max = 0.6 + self.rnd:random() * 0.7,
        size = 0.25 + self.rnd:random() * 0.25,
        shade = 0.85 + self.rnd:random() * 0.15,
      }
    end
  end
  self.fadeTimer = self.fadeTimer + dt
  if self.fadeTimer > 0.5 then
    self.fadeTimer = 0
    -- fade the marks: multiply every channel (premultiplied) by 0.94
    love.graphics.setBlendMode("multiply", "premultiplied")
    love.graphics.setColor(0.94, 0.94, 0.94, 0.94)
    love.graphics.rectangle("fill", 0, 0, L.w, L.h)
  end
  love.graphics.pop()

  local alive = {}
  for _, p in ipairs(self.dust) do
    p.life = p.life + dt
    if p.life < p.max then
      p.x, p.y = p.x + p.vx * dt, p.y + p.vy * dt
      p.vx, p.vy = p.vx * (1 - 2.5 * dt), p.vy * (1 - 2.5 * dt)
      alive[#alive + 1] = p
    end
  end
  self.dust = alive
end

function Effects:drawMarks()
  love.graphics.setBlendMode("alpha", "premultiplied")
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(self.marks, 0, 0)
  love.graphics.setBlendMode("alpha")
end

function Effects:drawDust(dirt)
  local L = self.L
  for _, p in ipairs(self.dust) do
    local t = p.life / p.max
    local sx, sy = Layout.toScreen(L, p.x, p.y)
    local r = (p.size + t * 0.9) * L.ppm
    love.graphics.setColor(dirt[1] * p.shade, dirt[2] * p.shade, dirt[3] * p.shade, 0.45 * (1 - t))
    love.graphics.circle("fill", sx, sy, r)
  end
end

return Effects
