-- Render-only effects (G2): bounded particle pool (dust, flung gravel, sparks, clods), tyre marks
-- and a persistent wear layer, plus a restrained crash shake. Everything is driven by the actual
-- simulation state (slip angle, wheelspin, sliding, falls, contacts, fence impacts); the module
-- only reads the world. Uses its own random generator, never the simulation RNG.
--
-- Particles live in preallocated structure-of-arrays; nothing is allocated per frame or per tick.
-- Particle heights use the same oblique shear as the sprites (screen-up per metre of height).
local Layout = require("src.render.layout")
local Track = require("src.sim.track")

local Effects = {}
Effects.__index = Effects

local MAXP = 900
local KIND_DUST, KIND_GRAVEL, KIND_SPARK, KIND_CLOD = 1, 2, 3, 4
local GRAVITY = 11
local floor, min, max, abs, cos, sin, sqrt = math.floor, math.min, math.max, math.abs, math.cos, math.sin, math.sqrt

local function lerpc(a, b, t) return a + (b - a) * t end

-- opts: dirt = {r,g,b} surface colour, vscale = on-screen enlargement of the bike sprites over their
-- physical size (sprite pixels per metre / layout pixels per metre), shake = true
function Effects.new(L, opts)
  opts = opts or {}
  local self = setmetatable({}, Effects)
  self.L = L
  self.vscale = opts.vscale or 1
  self.shakeOn = opts.shake ~= false
  self.dirt = opts.dirt or { 0.62, 0.44, 0.29 }
  self.zpx = (opts.zpx or 5.8) -- screen pixels per metre of height
  self.marks = love.graphics.newCanvas(L.w, L.h)
  self.marks:setFilter("nearest", "nearest")
  self.wear = love.graphics.newCanvas(L.w, L.h)
  self.wear:setFilter("nearest", "nearest")
  self.n = 0
  self.x, self.y, self.z, self.vx, self.vy, self.vz = {}, {}, {}, {}, {}, {}
  self.age, self.max, self.size, self.kind, self.shade = {}, {}, {}, {}, {}
  for i = 1, MAXP do
    self.x[i], self.y[i], self.z[i], self.vx[i], self.vy[i], self.vz[i] = 0, 0, 0, 0, 0, 0
    self.age[i], self.max[i], self.size[i], self.kind[i], self.shade[i] = 0, 1, 1, 1, 1
  end
  self.puffs = Effects.makePuffs()
  self.stampN = 0
  self.stampX, self.stampY, self.stampL = {}, {}, {}
  self.fadeTimer = 0
  self.last = { {}, {}, {}, {} }
  self.carry = { 0, 0, 0, 0 } -- fractional particle emission remainders per rider
  self.fallen = { false, false, false, false }
  self.bodies = {} -- fallen riders (render-only figures), by slot
  self.shake = 0
  self.rnd = love.math.newRandomGenerator(1234)
  -- dust is lighter and warmer than the ground it is thrown from
  local d = self.dirt
  self.dustColour = { lerpc(d[1], 1.0, 0.42), lerpc(d[2], 0.93, 0.42), lerpc(d[3], 0.84, 0.42) }
  return self
end

-- Soft pixel-art dust puffs: white discs of several sizes, shaded from the light (upper left) to the
-- lower right, with a dithered rim so the edge is never a hard square. Tinted at draw time.
local PUFF_SIZES = { 2, 3, 4, 5, 6, 8, 10, 12 }
function Effects.makePuffs()
  local out = {}
  local bayer = { { 0, 2 }, { 3, 1 } }
  for k, size in ipairs(PUFF_SIZES) do
    local img = love.image.newImageData(size, size)
    local c, r = (size - 1) / 2, size / 2
    for y = 0, size - 1 do
      for x = 0, size - 1 do
        local dx, dy = (x - c) / r, (y - c) / r
        local d = sqrt(dx * dx + dy * dy)
        local a = 0
        if d <= 0.78 then a = 1
        elseif d <= 1.08 then
          local t = (1.08 - d) / 0.3 -- 1 inside .. 0 outside
          a = (t * 4 > bayer[y % 2 + 1][x % 2 + 1] + 0.5) and 1 or 0
        end
        local lit = 1 - 0.2 * (dx * 0.6 + dy * 0.8 + 1) / 2 -- brighter towards the upper left
        local v = floor(lit * 4 + 0.5) / 4
        img:setPixel(x, y, v, v, v, a)
      end
    end
    local tex = love.graphics.newImage(img)
    tex:setFilter("nearest", "nearest")
    out[k] = { tex = tex, size = size }
  end
  return out
end

-- Wipe the fast-fading layer and all particles; `wearToo` also clears the persistent wear layer
-- (new competition). Wear intentionally survives heats of one competition.
function Effects:clear(wearToo)
  love.graphics.push("all")
  love.graphics.setCanvas(self.marks)
  love.graphics.clear(0, 0, 0, 0)
  if wearToo then
    love.graphics.setCanvas(self.wear)
    love.graphics.clear(0, 0, 0, 0)
  end
  love.graphics.pop()
  self.n = 0
  self.last = { {}, {}, {}, {} }
  self.carry = { 0, 0, 0, 0 }
  self.fallen = { false, false, false, false }
  self.bodies = {}
  self.shake = 0
end

-- Fallen riders ----------------------------------------------------------------------------------
-- When a rider falls he leaves the bike: a render-only figure is thrown off with the bike's velocity
-- plus a sideways kick, tumbles, slides on the front or back, lies, and after the simulation stands
-- the bike up again (fall.up) kneels, stands and runs back to it. The figure never touches the
-- simulation: it has its own tiny integrator and the effects random generator. Positions are kept
-- inside the track surface (kerb to fence) using the track geometry.
local BODY_DECEL = 8.5
local WRECKS = { 0, 1, 3 } -- lying on the left / on the right / skidding; 2 = upside down (serious falls)
local ATAN2 = math.atan2 or math.atan

local function spawnBody(self, world, i, ev)
  local b = world.riders[i].bike
  local rnd = self.rnd
  local h = b.heading
  local side = (rnd:random() < 0.5) and 1 or -1
  local kick = (1.2 + rnd:random() * 2.2) * side
  local vx = b.vx * 0.92 - math.sin(h) * kick
  local vy = b.vy * 0.92 + math.cos(h) * kick
  local sp = sqrt(vx * vx + vy * vy)
  local hd = (sp > 1) and ATAN2(vy, vx) or h
  self.bodies[i] = {
    x = b.x, y = b.y, px = b.x, py = b.y, hd = hd, phd = hd, vx = vx, vy = vy,
    t = 0, phase = "air", fig = "tumble_a",
    spin = (rnd:random() < 0.5 and -1 or 1) * (6 + rnd:random() * 5),
    onBack = rnd:random() < 0.45, curl = rnd:random() < 0.5,
    airT = 0.22 + rnd:random() * 0.22 + (ev.serious and 0.15 or 0),
    variant = ev.serious and 2 or WRECKS[1 + floor(rnd:random() * 3)], -- wreck variant (atlas index)
  }
end

local function stepBody(self, world, i, rider, dt)
  local bd = self.bodies[i]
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
      local target = ATAN2(bd.vy, bd.vx)
      -- the figure turns towards the travel direction while it scrubs speed off
      local dd = (target - bd.hd + math.pi) % (2 * math.pi) - math.pi
      bd.hd = bd.hd + dd * min(1, 7 * dt)
      bd.fig = bd.onBack and "slide_back" or "slide_front"
      if sp > 3.5 and bd.t < 0.5 then bd.fig = bd.curl and "curl" or bd.fig end
    else
      bd.phase, bd.t, bd.vx, bd.vy = "lie", 0, 0, 0
      bd.fig = bd.curl and "curl" or "sprawl"
    end
  elseif ph == "lie" then
    bd.vx, bd.vy = 0, 0
  elseif ph == "kneel" then
    bd.fig = "kneel"
    bd.vx, bd.vy = 0, 0
    local dx, dy = b.x - bd.x, b.y - bd.y
    local want = ATAN2(dy, dx)
    local dd = (want - bd.hd + math.pi) % (2 * math.pi) - math.pi
    bd.hd = bd.hd + dd * min(1, 6 * dt)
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
      local dc = (d < lo) and lo or hi
      bd.x, bd.y = Track.pointAt(tr, s, dc)
      bd.vx, bd.vy = bd.vx * 0.5, bd.vy * 0.5
    end
  end
end

-- The figure to draw for a fallen rider. A fall that began before the effects started to listen
-- (dev fast-forward) gets a plausible resting figure beside the bike.
function Effects:body(i, rider)
  local bd = self.bodies[i]
  if bd or not rider.fall then return bd end
  local b = rider.bike
  local h = b.heading
  local up = rider.fall.up
  local x, y = b.x + cos(h + 2.0) * 0.9, b.y + sin(h + 2.0) * 0.9
  bd = {
    x = x, y = y, px = x, py = y, hd = h + 0.7, phd = h + 0.7, vx = 0, vy = 0, t = 0,
    phase = up and "stand" or "lie", fig = up and "stand" or "sprawl", spin = 0, onBack = false, curl = false,
    airT = 0, variant = (i - 1) % 4,
  }
  self.bodies[i] = bd
  return bd
end

local function spawn(self, kind, x, y, z, vx, vy, vz, life, size, shade)
  local n = self.n
  if n >= MAXP then return end
  n = n + 1
  self.n = n
  self.kind[n], self.x[n], self.y[n], self.z[n] = kind, x, y, z
  self.vx[n], self.vy[n], self.vz[n] = vx, vy, vz
  self.age[n], self.max[n], self.size[n], self.shade[n] = 0, life, size, shade
end

-- The drawn bike is enlarged around its centre, so effects use the drawn wheel positions.
local function rearWheel(self, b, params)
  local c, s = cos(b.heading), sin(b.heading)
  local k = params.cg_rear * self.vscale
  return b.x - c * k, b.y - s * k
end

local function burst(self, x, y, vx, vy, dust, gravel, sparks, power)
  local rnd = self.rnd
  for _ = 1, dust do
    local a = rnd:random() * 6.2832
    local sp = (0.6 + rnd:random() * 2.2) * power
    spawn(self, KIND_DUST, x, y, 0.1, vx * 0.3 + cos(a) * sp, vy * 0.3 + sin(a) * sp, 0,
      0.3 + rnd:random() * 0.8, 0.5 + rnd:random() * 0.5, 0.85 + rnd:random() * 0.15)
  end
  for _ = 1, gravel do
    local a = rnd:random() * 6.2832
    local sp = (1.5 + rnd:random() * 4.5) * power
    spawn(self, KIND_GRAVEL, x, y, 0.15, vx * 0.4 + cos(a) * sp, vy * 0.4 + sin(a) * sp, 2 + rnd:random() * 3.5,
      2.5, 2 + rnd:random() * 3, 0.5 + rnd:random() * 0.5)
  end
  for _ = 1, sparks do
    local a = rnd:random() * 6.2832
    local sp = (2 + rnd:random() * 5) * power
    spawn(self, KIND_SPARK, x, y, 0.1, vx * 0.5 + cos(a) * sp, vy * 0.5 + sin(a) * sp, 1.5 + rnd:random() * 2.5,
      0.18 + rnd:random() * 0.15, 1, 1)
  end
end

local function eventEffects(self, world, events)
  for _, ev in ipairs(events) do
    local t = ev.type
    if t == "fall" then
      local b = world.riders[ev.rider].bike
      local p = ev.serious and 1.3 or 1.0
      burst(self, b.x, b.y, b.vx, b.vy, 16, 18, 10, p)
      self.fallen[ev.rider] = true
      spawnBody(self, world, ev.rider, ev)
      if self.shakeOn then self.shake = max(self.shake, ev.serious and 2.2 or 1.3) end
    elseif t == "contact" and ev.closing and ev.closing > 1.2 then
      local c = min(1, ev.closing / 8)
      local sparks = ev.closing > 4 and floor(2 + 4 * c) or 0
      burst(self, ev.x, ev.y, 0, 0, floor(2 + 6 * c), floor(2 + 6 * c), sparks, 0.5 + c * 0.6)
      if self.shakeOn and ev.closing > 5 then self.shake = max(self.shake, 0.9) end
    elseif t == "recover" then
      self.fallen[ev.rider] = false
      self.bodies[ev.rider] = nil
    end
  end
end

-- Called once per simulation tick (before drawing) with the world state and that tick's events.
function Effects:tick(world, dt, events)
  local L = self.L
  local params = world.params
  local rnd = self.rnd
  if events and #events > 0 then eventEffects(self, world, events) end
  for i, rider in ipairs(world.riders) do
    if rider.fall then stepBody(self, world, i, rider, dt) elseif self.bodies[i] then self.bodies[i] = nil end
  end

  love.graphics.push("all")
  love.graphics.setCanvas(self.marks)
  love.graphics.setLineStyle("rough")
  -- gravel that has landed since the last tick stays on the surface as loose pebbles (wear layer)
  if self.stampN > 0 then
    love.graphics.setCanvas(self.wear)
    for k = 1, self.stampN do
      if self.stampL[k] then
        love.graphics.setColor(0.93, 0.74, 0.5, 0.30)
      else
        love.graphics.setColor(0.2, 0.11, 0.06, 0.34)
      end
      love.graphics.rectangle("fill", self.stampX[k], self.stampY[k], 1, 1)
    end
    self.stampN = 0
    love.graphics.setCanvas(self.marks)
  end
  for i, rider in ipairs(world.riders) do
    local b = rider.bike
    local rx, ry = rearWheel(self, b, params)
    local last = self.last[i]
    local slip = abs(b.alphaR or 0)
    local speedF = min(1, b.speed / 5)
    local fallen = rider.fall ~= nil
    local intensity = min(1, slip * 2.4 + (b.spin and 0.45 or 0) + (b.sliding and 0.2 or 0)) * speedF
    if fallen then intensity = min(1, b.speed / 8) end
    local onGrass = b.onGrass

    -- tyre marks (fast layer + persistent wear layer)
    if last.x and intensity > 0.14 and not onGrass and not rider.out then
      local x1, y1 = Layout.toScreen(L, last.x, last.y)
      local x2, y2 = Layout.toScreen(L, rx, ry)
      local dx, dy = x2 - x1, y2 - y1
      if dx * dx + dy * dy < 400 then -- never connect teleports (restarts, repositioning)
        local len = sqrt(dx * dx + dy * dy) + 1e-6
        local nx, ny = -dy / len, dx / len
        love.graphics.setLineWidth(1)
        for side = -1, 1, 2 do
          local ox, oy = nx * 0.6 * side, ny * 0.6 * side
          love.graphics.setColor(0.13, 0.07, 0.04, 0.30 * intensity)
          love.graphics.line(x1 + ox, y1 + oy, x2 + ox, y2 + oy)
        end
        love.graphics.setCanvas(self.wear)
        love.graphics.setColor(0.2, 0.11, 0.06, 0.05 * intensity)
        love.graphics.line(x1, y1, x2, y2)
        love.graphics.setCanvas(self.marks)
      end
    end
    last.x, last.y = rx, ry

    -- particles --------------------------------------------------------------------------------
    local c, s = cos(b.heading), sin(b.heading)
    if not rider.out then
      local rate = intensity * 1.1 + (b.speed > 12 and 0.06 or 0)
      if onGrass then rate = rate * 0.5 end
      if fallen then rate = intensity * 1.6 end
      self.carry[i] = self.carry[i] + rate
      local side = ((b.alphaR or 0) >= 0) and 1 or -1
      while self.carry[i] >= 1 do
        self.carry[i] = self.carry[i] - 1
        local back = 2.5 + b.speed * 0.10
        local spread = rnd:random() * 2 - 1
        -- dust thrown out behind and away from the slide direction
        spawn(self, KIND_DUST, rx + (rnd:random() - 0.5) * 0.3, ry + (rnd:random() - 0.5) * 0.3, 0.12,
          b.vx * 0.3 - c * back * 0.5 - s * side * 1.4 + spread * 0.6,
          b.vy * 0.3 - s * back * 0.5 + c * side * 1.4 + spread * 0.6, 0,
          0.3 + rnd:random() * 0.7, 0.45 + rnd:random() * 0.4, 0.85 + rnd:random() * 0.15)
        if intensity > 0.3 and rnd:random() < intensity * 0.9 then
          -- flung gravel: ballistic, with real height
          local kind = onGrass and KIND_CLOD or KIND_GRAVEL
          spawn(self, kind, rx, ry, 0.2,
            b.vx * 0.5 - c * (3 + rnd:random() * 5) - s * side * (1 + rnd:random() * 3) * (0.5 + spread * 0.4),
            b.vy * 0.5 - s * (3 + rnd:random() * 5) + c * side * (1 + rnd:random() * 3) * (0.5 + spread * 0.4),
            2 + rnd:random() * 3.2, 2.5, 2 + rnd:random() * 3, 0.5 + rnd:random() * 0.5)
        end
        if fallen and b.speed > 3 and rnd:random() < 0.5 then
          spawn(self, KIND_SPARK, b.x + c * 0.3, b.y + s * 0.3, 0.1,
            b.vx * 0.3 - c * (2 + rnd:random() * 3) + (rnd:random() - 0.5) * 3,
            b.vy * 0.3 - s * (2 + rnd:random() * 3) + (rnd:random() - 0.5) * 3,
            1.5 + rnd:random() * 2.5, 0.12 + rnd:random() * 0.15, 1, 1)
        end
      end
      -- fence impacts throw dust and the occasional spark
      if (b.impact or 0) > 0.6 then
        burst(self, b.x, b.y, b.vx * 0.2, b.vy * 0.2, 5, 4, b.impact > 2.5 and 4 or 1, 0.5 + min(1, b.impact / 6))
      end
    end
  end
  -- the marks layer fades slowly; the wear layer stays
  self.fadeTimer = self.fadeTimer + dt
  if self.fadeTimer > 0.5 then
    self.fadeTimer = 0
    love.graphics.setBlendMode("multiply", "premultiplied")
    love.graphics.setColor(0.965, 0.965, 0.965, 0.965)
    love.graphics.rectangle("fill", 0, 0, L.w, L.h)
  end
  love.graphics.pop()

  -- advance particles (swap-remove keeps the pool dense)
  local i = 1
  while i <= self.n do
    local a = self.age[i] + dt
    if a >= self.max[i] then
      local n = self.n
      self.kind[i], self.x[i], self.y[i], self.z[i] = self.kind[n], self.x[n], self.y[n], self.z[n]
      self.vx[i], self.vy[i], self.vz[i] = self.vx[n], self.vy[n], self.vz[n]
      self.age[i], self.max[i], self.size[i], self.shade[i] = self.age[n], self.max[n], self.size[n], self.shade[n]
      self.n = n - 1
    else
      self.age[i] = a
      local k = self.kind[i]
      if k == KIND_DUST then
        local drag = 1 - 2.6 * dt
        self.vx[i], self.vy[i] = self.vx[i] * drag, self.vy[i] * drag
        self.z[i] = self.z[i] + 0.25 * dt
      else
        self.vz[i] = self.vz[i] - GRAVITY * dt
        self.z[i] = self.z[i] + self.vz[i] * dt
        if self.z[i] < 0 then
          if k == KIND_SPARK then
            self.age[i] = self.max[i] -- sparks die on the ground
          else
            if k == KIND_GRAVEL and self.stampN < 24 and self.rnd:random() < 0.10 then
              local n = self.stampN + 1
              self.stampN = n
              self.stampX[n], self.stampY[n] = floor(L.ox + self.x[i] * L.ppm), floor(L.oy - self.y[i] * L.ppm)
              self.stampL[n] = self.shade[i] > 0.78
            end
            self.z[i] = 0
            self.vz[i] = -self.vz[i] * 0.25
            self.vx[i], self.vy[i] = self.vx[i] * 0.4, self.vy[i] * 0.4
            if abs(self.vz[i]) < 0.6 then self.vz[i] = 0; self.age[i] = max(self.age[i], self.max[i] - 0.35) end
          end
        end
      end
      self.x[i], self.y[i] = self.x[i] + self.vx[i] * dt, self.y[i] + self.vy[i] * dt
      i = i + 1
    end
  end
  if self.shake > 0 then self.shake = self.shake * (1 - 5 * dt) if self.shake < 0.05 then self.shake = 0 end end
end

-- Whole-pixel screen shake offsets for this frame (0, 0 when calm).
function Effects:shakeOffset()
  if self.shake <= 0 then return 0, 0 end
  local r = self.rnd
  return floor((r:random() * 2 - 1) * self.shake + 0.5), floor((r:random() * 2 - 1) * self.shake + 0.5)
end

function Effects:drawMarks()
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.setBlendMode("alpha", "premultiplied")
  love.graphics.draw(self.wear, 0, 0)
  love.graphics.draw(self.marks, 0, 0)
  love.graphics.setBlendMode("alpha")
end

-- Ground-level dust (drawn under the bikes so riders stay readable).
function Effects:drawDust()
  local L, dc = self.L, self.dustColour
  local zpx = self.zpx
  local puffs = self.puffs
  local np = #puffs
  for i = 1, self.n do
    if self.kind[i] == KIND_DUST then
      local t = self.age[i] / self.max[i]
      local sx, sy = L.ox + self.x[i] * L.ppm, L.oy - self.y[i] * L.ppm - self.z[i] * zpx
      local px = (self.size[i] + t * 1.2) * L.ppm * 1.1
      local a = 0.30 * (1 - t) ^ 1.4
      local sh = self.shade[i]
      -- pick the nearest puff size
      local best, bd = 1, 1e9
      for k = 1, np do
        local d = abs(puffs[k].size - px)
        if d < bd then best, bd = k, d end
      end
      if px >= 1.6 and a > 0.01 then
        local pf = puffs[best]
        local c1, c2, c3 = min(1, dc[1] * sh * 1.04), min(1, dc[2] * sh * 1.04), min(1, dc[3] * sh * 1.04)
        love.graphics.setColor(c1, c2, c3, a)
        love.graphics.draw(pf.tex, floor(sx - pf.size / 2), floor(sy - pf.size / 2))
      end
    end
  end
end

-- Flying gravel, clods and sparks (drawn over the bikes; tiny, never hides a rider).
function Effects:drawAir()
  local L = self.L
  local zpx = self.zpx
  local d = self.dirt
  for i = 1, self.n do
    local k = self.kind[i]
    if k ~= KIND_DUST then
      local sx, sy = L.ox + self.x[i] * L.ppm, L.oy - self.y[i] * L.ppm
      local z = self.z[i]
      local t = self.age[i] / self.max[i]
      if k == KIND_SPARK then
        local a = 1 - t
        love.graphics.setColor(1, 0.85, 0.35, a)
        love.graphics.rectangle("fill", floor(sx), floor(sy - z * zpx), 1, 1)
        love.graphics.setColor(1, 0.5, 0.15, a * 0.6)
        local tx = floor(sx - self.vx[i] * 0.02 * L.ppm)
        local ty = floor(sy + self.vy[i] * 0.02 * L.ppm - z * zpx)
        love.graphics.rectangle("fill", tx, ty, 1, 1)
      else
        local sh = self.shade[i]
        local a = min(1, (1 - t) * 4)
        if z > 0.05 then
          love.graphics.setColor(0, 0, 0, 0.30 * a) -- shadow dot on the ground
          love.graphics.rectangle("fill", floor(sx + z * 3), floor(sy), 1, 1)
        end
        if k == KIND_CLOD then
          love.graphics.setColor(0.2 * sh, 0.34 * sh, 0.14 * sh, a)
        elseif sh > 0.78 then
          love.graphics.setColor(min(1, d[1] * 1.45), min(1, d[2] * 1.4), min(1, d[3] * 1.35), a)
        else
          love.graphics.setColor(d[1] * 0.55, d[2] * 0.5, d[3] * 0.45, a)
        end
        local gx, gy = floor(sx), floor(sy - z * zpx)
        if self.size[i] > 3.4 then
          love.graphics.rectangle("fill", gx, gy, 2, 2)
          if k ~= KIND_CLOD then
            love.graphics.setColor(min(1, d[1] * 1.7), min(1, d[2] * 1.6), min(1, d[3] * 1.5), a)
            love.graphics.rectangle("fill", gx, gy, 1, 1)
          end
        else
          love.graphics.rectangle("fill", gx, gy, 1, 1)
        end
      end
    end
  end
end

return Effects
