-- The animated TITLE screen (G3 stream E). Procedural, no art assets: a night stadium in four parallax layers
-- (sky with stars and floodlight masts, stands with a twinkling crowd, advertising boards, a dirt straight with
-- a red-white kerb), floodlight beams sweeping the sky, four helmet-coloured bikes (the baked atlas, through
-- render/bikes.lua) racing past in packs with dust, and the SPEEDWAY lockup in the G2 language (gold italic
-- outlined type, extruded, with a light glint), chequered strips, "1 TO 4 PLAYERS" and a blinking PRESS A.
--
-- Static layers are drawn once into canvases per logical size (built on the first call, normally during the
-- boot screen via `prepare`; never again). Everything that moves is a closed-form function of the clock: no
-- state, no per-frame allocation, no random numbers (Tween.hash is a deterministic decoration hash).
local PixelFont = require("src.render.pixelfont")
local Bigfont = require("src.render.bigfont")
local Ui = require("src.render.ui")
local Tween = require("src.render.tween")
local Bikes = require("src.render.bikes")
local C = require("src.render.arcade.common")

local Title = {}

local floor, min, max, sin, cos = math.floor, math.min, math.max, math.sin, math.cos
local hash = Tween.hash
local rect = Ui.rect

local scenes = {} -- "WxH" -> { geometry + canvases }

-- Palette -----------------------------------------------------------------------------------------
local CROWD = {
  { 0.55, 0.2, 0.2 }, { 0.2, 0.35, 0.7 }, { 0.75, 0.75, 0.8 }, { 0.8, 0.65, 0.2 }, { 0.35, 0.5, 0.4 },
  { 0.6, 0.35, 0.55 }, { 0.3, 0.3, 0.4 }, { 0.7, 0.45, 0.3 },
}
local BOARDS = {
  { "NORDRING", { 0.12, 0.35, 0.8 }, { 1, 1, 1 } }, { "APEX GEARS", { 0.1, 0.55, 0.3 }, { 1, 1, 1 } },
  { "KESTREL TYRES", { 0.95, 0.75, 0.1 }, { 0.1, 0.1, 0.2 } }, { "VELOCITY OIL", { 0.8, 0.15, 0.15 }, { 1, 1, 1 } },
  { "PIXEL CAFE", { 0.95, 0.95, 0.97 }, { 0.1, 0.1, 0.3 } }, { "REDLINE CABLE", { 0.15, 0.2, 0.45 }, { 1, 0.9, 0.3 } },
  { "DUSTBOWL", { 0.85, 0.45, 0.1 }, { 1, 1, 1 } }, { "OAKHILL", { 0.45, 0.2, 0.6 }, { 1, 1, 1 } },
}
local DIRT = { 0.52, 0.34, 0.2 }

-- Geometry ----------------------------------------------------------------------------------------
local function geometry(L)
  local big = L.w >= 640
  local H = L.h
  local s = { w = L.w, h = H, big = big }
  s.standsTop = floor(H * 0.30 + 0.5)
  s.standsH = floor(H * 0.17 + 0.5)
  s.boardsTop = s.standsTop + s.standsH
  s.boardsH = big and 16 or 12
  s.trackTop = s.boardsTop + s.boardsH
  s.trackBot = floor(H * 0.835 + 0.5)
  s.mastTop = floor(H * 0.06)
  s.bikeScale = 2
  s.lanes = big and { 40, 72, 104, 134 } or { 30, 54, 78, 100 }
  s.lockScale = big and 4 or 3
  s.lockY = big and 40 or 28
  return s
end

-- Canvas building ---------------------------------------------------------------------------------
local function newLayer(w, h)
  local cv = love.graphics.newCanvas(w, h)
  cv:setFilter("nearest", "nearest")
  return cv
end

local function withCanvas(cv, fn)
  local prev = love.graphics.getCanvas()
  love.graphics.push("all")
  love.graphics.origin()
  love.graphics.setCanvas(cv)
  love.graphics.setBlendMode("alpha")
  fn()
  love.graphics.pop()
  love.graphics.setCanvas(prev)
end

local function buildSky(s)
  local cv = newLayer(s.w, s.trackBot)
  withCanvas(cv, function()
    love.graphics.clear(0, 0, 0, 1)
    -- night sky: deep navy to a warm floodlit haze at the stands
    local hz = s.standsTop + 8
    for y = 0, hz, 2 do
      local t = y / hz
      love.graphics.setColor(0.02 + 0.16 * t * t, 0.03 + 0.1 * t * t, 0.1 + 0.2 * t, 1)
      love.graphics.rectangle("fill", 0, y, s.w, 2)
    end
    -- warm glow just above the stands
    for i = 0, 18 do
      love.graphics.setColor(0.9, 0.55, 0.25, 0.018)
      love.graphics.rectangle("fill", 0, hz - i * 3, s.w, 3)
    end
    -- stars
    for i = 1, 70 do
      local x, y = floor(hash(i) * s.w), floor(hash(i + 300) * (s.standsTop - 10))
      local a = 0.25 + 0.5 * hash(i + 700)
      love.graphics.setColor(0.8, 0.88, 1, a)
      love.graphics.rectangle("fill", x, y, 1, 1)
    end
  end)
  return cv
end

-- Floodlight masts (tileable over the width): dark lattice with a bank of lamps and a glow.
local function buildMasts(s)
  local cv = newLayer(s.w, s.standsTop + 14)
  withCanvas(cv, function()
    love.graphics.clear(0, 0, 0, 0)
    local n = 4
    local step = s.w / n
    for i = 0, n - 1 do
      local mx = floor(step * (i + 0.5))
      local top = s.mastTop + (i % 2) * 6
      local bot = s.standsTop + 12
      -- glow halo
      for r = 6, 1, -1 do
        love.graphics.setColor(1, 0.92, 0.65, 0.05)
        love.graphics.rectangle("fill", mx - 12 - r * 5, top - 6 - r * 3, 24 + r * 10, 18 + r * 6)
      end
      -- mast
      love.graphics.setColor(0.04, 0.05, 0.1, 1)
      love.graphics.rectangle("fill", mx - 1, top + 10, 3, bot - top - 10)
      love.graphics.rectangle("fill", mx - 4, bot - 8, 9, 8)
      for y = top + 12, bot - 8, 8 do
        love.graphics.rectangle("fill", mx - 3, y, 7, 1)
      end
      -- lamp bank: 2 rows of 4
      love.graphics.setColor(0.04, 0.05, 0.1, 1)
      love.graphics.rectangle("fill", mx - 11, top - 1, 23, 13)
      for r = 0, 1 do
        for c = 0, 3 do
          love.graphics.setColor(1, 0.97, 0.8, 1)
          love.graphics.rectangle("fill", mx - 10 + c * 6, top + r * 6, 5, 5)
          love.graphics.setColor(1, 1, 1, 1)
          love.graphics.rectangle("fill", mx - 9 + c * 6, top + 1 + r * 6, 3, 2)
        end
      end
    end
  end)
  return cv
end

-- Stands: terraces of crowd under a lit canopy (tileable).
local function buildStands(s)
  local cv = newLayer(s.w, s.standsH)
  local big = s.big
  local cell = big and 3 or 2
  local rowH = big and 6 or 5
  withCanvas(cv, function()
    love.graphics.clear(0.03, 0.04, 0.09, 1)
    local rows = floor((s.standsH - 14) / rowH)
    for r = 0, rows - 1 do
      local y = 12 + r * rowH
      local shade = 0.45 + 0.55 * (r / rows)
      -- terrace step
      love.graphics.setColor(0.09 * shade + 0.04, 0.1 * shade + 0.05, 0.2 * shade + 0.08, 1)
      love.graphics.rectangle("fill", 0, y, s.w, rowH)
      love.graphics.setColor(0, 0, 0, 0.35)
      love.graphics.rectangle("fill", 0, y + rowH - 1, s.w, 1)
      for c = 0, floor(s.w / cell) - 1 do
        local hh = hash(c * 7 + r * 131)
        if hh > 0.12 then
          local col = CROWD[floor(hash(c + r * 57 + 11) * #CROWD) + 1]
          local k = shade * (0.55 + 0.45 * hash(c * 3 + r))
          love.graphics.setColor(col[1] * k, col[2] * k, col[3] * k, 1)
          love.graphics.rectangle("fill", c * cell, y + 1, cell - (cell > 2 and 1 or 0), rowH - 2)
          love.graphics.setColor(0.9 * k, 0.75 * k, 0.6 * k, 1) -- face
          love.graphics.rectangle("fill", c * cell, y + 1, cell - (cell > 2 and 1 or 0), 1)
        end
      end
    end
    -- aisles with stair lights
    for a = 0, 5 do
      local ax = floor((a + 0.5) * s.w / 6)
      love.graphics.setColor(0.02, 0.03, 0.07, 1)
      love.graphics.rectangle("fill", ax, 12, 4, s.standsH - 12)
      for y = 14, s.standsH - 4, 8 do
        love.graphics.setColor(0.9, 0.8, 0.4, 0.7)
        love.graphics.rectangle("fill", ax + 1, y, 2, 1)
      end
    end
    -- canopy roof with a lit lip
    love.graphics.setColor(0.02, 0.03, 0.07, 1)
    love.graphics.rectangle("fill", 0, 0, s.w, 10)
    love.graphics.setColor(0.2, 0.26, 0.5, 1)
    love.graphics.rectangle("fill", 0, 9, s.w, 1)
    love.graphics.setColor(1, 0.9, 0.55, 0.85)
    for x = 0, s.w - 1, 8 do love.graphics.rectangle("fill", x + 2, 6, 4, 2) end
    -- shadow under the roof
    for i = 0, 5 do
      love.graphics.setColor(0, 0, 0, 0.3 - i * 0.05)
      love.graphics.rectangle("fill", 0, 10 + i * 2, s.w, 2)
    end
  end)
  return cv
end

-- Advertising boards (tileable): coloured hoardings with sponsor names, a dark lower rail.
local function buildBoards(s)
  local cv = newLayer(s.w, s.boardsH)
  withCanvas(cv, function()
    love.graphics.clear(0.03, 0.04, 0.09, 1)
    -- lay the boards out so that they exactly fill the width
    local n = s.big and #BOARDS or 6
    local ws, total = {}, 0
    for i = 1, n do
      ws[i] = PixelFont.width(BOARDS[i][1]) + 14
      total = total + ws[i]
    end
    local scale = s.w / total
    local x = 0
    for i = 1, n do
      local b = BOARDS[i]
      local w = (i == n) and (s.w - x) or floor(ws[i] * scale)
      love.graphics.setColor(b[2][1], b[2][2], b[2][3], 1)
      love.graphics.rectangle("fill", x, 0, w - 1, s.boardsH - 3)
      love.graphics.setColor(1, 1, 1, 0.3)
      love.graphics.rectangle("fill", x, 0, w - 1, 1)
      love.graphics.setColor(0, 0, 0, 0.35)
      love.graphics.rectangle("fill", x, s.boardsH - 4, w - 1, 1)
      local tw = PixelFont.width(b[1])
      PixelFont.print(b[1], x + floor((w - 1 - tw) / 2), floor((s.boardsH - 3 - 7) / 2), b[3], 1, false)
      x = x + w
    end
    love.graphics.setColor(0.02, 0.03, 0.06, 1)
    love.graphics.rectangle("fill", 0, s.boardsH - 3, s.w, 3)
  end)
  return cv
end

-- Dirt straight: gradient, ruts, speckle, shadow under the boards (tileable over the width).
local function buildGround(s)
  local h = s.trackBot - s.trackTop
  local cv = newLayer(s.w, h)
  withCanvas(cv, function()
    for y = 0, h - 1, 2 do
      local t = y / h
      local k = 0.5 + 0.5 * t
      love.graphics.setColor(DIRT[1] * (0.45 + 0.6 * k), DIRT[2] * (0.45 + 0.6 * k), DIRT[3] * (0.45 + 0.6 * k), 1)
      love.graphics.rectangle("fill", 0, y, s.w, 2)
    end
    -- rut lines along the lanes
    for _, ly in ipairs(s.lanes) do
      love.graphics.setColor(0.28, 0.17, 0.1, 0.35)
      love.graphics.rectangle("fill", 0, ly + 3, s.w, 2)
      love.graphics.setColor(0.8, 0.6, 0.4, 0.18)
      love.graphics.rectangle("fill", 0, ly + 5, s.w, 1)
    end
    -- speckle
    for i = 1, 520 do
      local x, y = floor(hash(i + 900) * s.w), floor(hash(i + 1400) * h)
      local d = hash(i + 2000)
      if d > 0.5 then
        love.graphics.setColor(0.85, 0.65, 0.45, 0.3)
      else
        love.graphics.setColor(0.2, 0.12, 0.07, 0.35)
      end
      love.graphics.rectangle("fill", x, y, d > 0.8 and 2 or 1, 1)
    end
    -- floodlight pools on the dirt (wide soft ellipses) and a worn racing line
    for k = 0, 2 do
      local px = floor((k + 0.5) * s.w / 3)
      for r = 1, 7 do
        love.graphics.setColor(1, 0.9, 0.65, 0.028)
        love.graphics.rectangle("fill", px - r * 22, floor(h * 0.45) - r * 5, r * 44, r * 10)
      end
    end
    -- shade from the boards
    for i = 0, 7 do
      love.graphics.setColor(0, 0, 0, 0.32 - i * 0.04)
      love.graphics.rectangle("fill", 0, i * 2, s.w, 2)
    end
  end)
  return cv
end

local function build(L)
  local s = geometry(L)
  s.sky = buildSky(s)
  s.masts = buildMasts(s)
  s.stands = buildStands(s)
  s.boards = buildBoards(s)
  s.ground = buildGround(s)
  return s
end

local function scene(L)
  local key = L.w .. "x" .. L.h
  local s = scenes[key]
  if not s then
    s = build(L)
    scenes[key] = s
  end
  return s
end

-- Builds the canvases (idempotent): call while a boot screen is showing.
function Title.prepare(L) scene(L) end


-- Drawing helpers ---------------------------------------------------------------------------------

-- A layer canvas scrolled to the left by `off` px (wraps). Opaque layers use plain alpha, the mast layer is
-- premultiplied.
local function scrolled(cv, w, y, off, premult)
  local x0 = -(floor(off) % w)
  if premult then love.graphics.setBlendMode("alpha", "premultiplied") end
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(cv, x0, y)
  love.graphics.draw(cv, x0 + w, y)
  if premult then love.graphics.setBlendMode("alpha") end
end

-- Floodlight beam: additive wedge from a lamp bank to a spot on the ground that sweeps with the clock.
local function beam(s, lx, ly, tx, spread, a)
  love.graphics.setBlendMode("add")
  love.graphics.setColor(1, 0.9, 0.6, a)
  love.graphics.polygon("fill", lx - 3, ly, lx + 3, ly, tx + spread, s.trackBot, tx - spread, s.trackBot)
  love.graphics.setColor(1, 0.95, 0.75, a * 0.7)
  love.graphics.polygon("fill", lx - 1, ly, lx + 1, ly, tx + spread * 0.45, s.trackBot, tx - spread * 0.45, s.trackBot)
  love.graphics.setBlendMode("alpha")
end

-- Bikes -------------------------------------------------------------------------------------------
-- A fake layout so Bikes.draw can place a bike at (0, 0): the sprite is drawn under a translate and scale.
local FL = { ox = 0, oy = 0, ppm = 1 }
local BIKE = { x = 0, y = 0, px = 0, py = 0, heading = 0, pheading = 0, speed = 24, throttle = 1, clutch = false,
  lean = 0, ax = 0, sliding = false, steerAngle = 0 }
local RIDER = { bike = BIKE, color = "red" }
local CTX = { shadowAlpha = 0.5 }
local COLORS = { "red", "blue", "white", "yellow" }

local PASS = 3.5 -- seconds between the heads of two packs
local RUN = 2.5 -- seconds a pack takes to cross the screen
local MARGIN = 90

-- Permutation of the four colours over the lanes for pass number n (deterministic).
local function laneColour(n, lane)
  return COLORS[(lane + n * 2 + floor(hash(n) * 3)) % 4 + 1]
end

-- Head position of a pack at pack time u (0..RUN): quick start, steady, slightly slower out of view.
local function packX(s, u)
  local p = u / RUN
  local e = p * p * (3 - 2 * p) * 0.35 + p * 0.65
  return -MARGIN + e * (s.w + 2 * MARGIN)
end

-- Offset of lane i behind the head, so the pack is a staggered group; bike i of pass n swaps places a little.
local STAG = { 0, 64, 26, 104 }

local function bikeX(s, clock, n, lane)
  local u = clock - n * PASS
  if u < 0 or u > RUN + 0.6 then return nil end
  local sp = (s.w + 2 * MARGIN) / RUN
  local drift = (hash(n * 5 + lane) - 0.5) * 70 * (u / RUN)
  return packX(s, min(u, RUN)) - STAG[lane + 1] * (s.big and 1.2 or 1) + drift + max(0, u - RUN) * sp * 0.65
end

local function drawBike(s, x, y, color, slot, clock, lean, lift, sliding)
  BIKE.lean = lean
  BIKE.ax = lift and 10 or 0
  BIKE.sliding = sliding or false
  BIKE.speed = lift and 14 or 24
  RIDER.color = color
  love.graphics.push()
  love.graphics.translate(floor(x), floor(y))
  love.graphics.scale(s.bikeScale, s.bikeScale)
  Bikes.draw(FL, RIDER, slot, 1, CTX)
  BIKE.sliding = false
  love.graphics.pop()
  local _ = clock
end

-- A bike sprite at screen (x, y) for the other pages (how to play): `k` = integer scale, lean as the sim's lean,
-- sliding for the slide pose. Needs Bikes.setResolution to have been called (nothing is drawn otherwise).
local MINI = { bikeScale = 2 }
function Title.bike(x, y, k, color, lean, sliding, slot)
  if not Bikes.anim then return end
  MINI.bikeScale = k
  local b = BIKE
  b.sliding = sliding or false
  drawBike(MINI, x, y, color, slot or 140, 0, lean or 0, false, sliding)
end

local function drawDust(s, n, lane, y, clock, color)
  local sc = s.bikeScale
  for k = 1, 9 do
    local age = k * 0.07
    local x = bikeX(s, clock - age, n, lane)
    if x then
      local fade = 1 - k / 10
      local size = (2 + k * 0.9) * (s.big and 1.5 or 1)
      love.graphics.setColor(color[1], color[2], color[3], 0.34 * fade)
      love.graphics.rectangle("fill", floor(x - 14 * sc - k * 3), floor(y + 2 - k * 1.2 - size / 2), floor(size),
        floor(size * 0.7))
    end
  end
end

local function drawPacks(s, clock)
  local n0 = max(0, floor((clock - RUN - 0.6) / PASS))
  local n1 = floor(clock / PASS)
  local dirt = { 0.78, 0.58, 0.4 }
  for n = n0, n1 do
    -- draw the lanes top to bottom so that nearer bikes cover farther ones
    for lane = 0, 3 do
      local x = bikeX(s, clock, n, lane)
      if x then
        local y = s.trackTop + s.lanes[lane + 1]
        drawDust(s, n, lane, y, clock, dirt)
      end
    end
    for lane = 0, 3 do
      local x = bikeX(s, clock, n, lane)
      if x then
        local y = s.trackTop + s.lanes[lane + 1]
        local sway = sin(clock * 3.1 + lane * 1.7 + n) * 0.5 + 0.5
        local lean = 0.02 + 0.1 * sway
        local u = clock - n * PASS
        local lift = (lane == 0 and u < 0.55) or (lane == 2 and u > 0.1 and u < 0.45)
        drawBike(s, x, y, laneColour(n, lane), 101 + lane, clock, lean, lift)
      end
    end
  end
end

-- Lockup ------------------------------------------------------------------------------------------
local function restoreScissor(prev)
  if prev[1] then love.graphics.setScissor(prev[1], prev[2], prev[3], prev[4]) else love.graphics.setScissor() end
end

local OFFS = {} -- scale -> per-letter x offsets of SPEEDWAY (ink origin)
local WORD = "SPEEDWAY"

local function letterOffsets(sc)
  local o = OFFS[sc]
  if o then return o end
  o = {}
  local shear = Bigfont.FACES.capsi.shear
  for i = 1, #WORD do
    if i == 1 then o[i] = 0
    else o[i] = Bigfont.width("capsi", WORD:sub(1, i - 1), sc) - shear * sc + sc end
  end
  OFFS[sc] = o
  return o
end

local GOLD_TOP = { 1, 0.93, 0.35, 1 }
local GOLD_BOT = { 1, 0.62, 0.14, 1 }
local EXTR = { 0.62, 0.2, 0.08, 1 }

-- Draws the SPEEDWAY word with the letters flying in (t = seconds since the page began).
function Title.lockup(L, s, t, clock, cx, y, sc)
  sc = sc or s.lockScale
  local off = letterOffsets(sc)
  local total = Bigfont.width("capsi", WORD, sc)
  local x0 = floor(cx - total / 2)
  local h = 14 * sc
  local prevSc = { love.graphics.getScissor() }
  -- extrusion (a darker copy stepped down and right), then the main face in two bands
  for pass = 1, 3 do
    for i = 1, #WORD do
      local e = Tween.outBack(Tween.progress(t, 0.05 + i * 0.05, 0.4))
      if e > 0 then
        local ly = y - floor((1 - e) * 90)
        local lx = x0 + off[i]
        local ch = WORD:sub(i, i)
        if pass == 1 then
          Bigfont.print("capsi", ch, lx + sc * 2, ly + sc * 2, EXTR,
            { outline = { 0.2, 0.05, 0.03, 1 }, shadow = true, scale = sc })
        elseif pass == 2 then
          Bigfont.print("capsi", ch, lx + sc, ly + sc, { 0.85, 0.35, 0.1, 1 },
            { outline = false, shadow = false, scale = sc })
        else
          love.graphics.setScissor(0, ly - 4, L.w, floor(h * 0.5) + 4)
          Bigfont.print("capsi", ch, lx, ly, GOLD_TOP, { scale = sc, shadow = false })
          love.graphics.setScissor(0, ly + floor(h * 0.5), L.w, h)
          Bigfont.print("capsi", ch, lx, ly, GOLD_BOT, { scale = sc, shadow = false })
          restoreScissor(prevSc)
        end
      end
    end
  end
  -- glint: a bright band sweeping across the settled word every few seconds
  if t > 1.0 then
    local period = 3.4
    local u = ((clock + 1.2) % period) / 1.1
    if u < 1 then
      local gx = floor(x0 - 30 + u * (total + 60))
      love.graphics.setScissor(max(0, gx), y - 2, 14, h + 4)
      for i = 1, #WORD do
        Bigfont.print("capsi", WORD:sub(i, i), x0 + off[i], y, { 1, 1, 1, 0.9 },
          { outline = false, shadow = false, scale = sc })
      end
      restoreScissor(prevSc)
    end
  end
  return x0, total
end

-- Main entry --------------------------------------------------------------------------------------

-- t = seconds on the title page, clock = continuous animation time.
function Title.draw(L, g, t, clock)
  local s = scene(L)
  local W = s.w
  -- sky
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(s.sky, 0, 0)
  -- masts (slow parallax) and beams
  scrolled(s.masts, W, 0, clock * 4, true)
  for i = 0, 1 do
    local mx = W / 4 * (i * 2 + 0.5) - (floor(clock * 4) % W)
    mx = mx % W
    local sweep = sin(clock * 0.55 + i * 2.1) * W * 0.28
    beam(s, mx, s.mastTop + 6 + (((i * 2) % 2) * 6), mx + sweep + (i == 0 and 90 or -90), 34 + 8 * i, 0.09)
  end
  scrolled(s.stands, W, s.standsTop, clock * 14, false)
  -- crowd flashes
  local fi = floor(clock * 7)
  for k = 1, 7 do
    local hh = hash(fi * 13 + k)
    local x = floor(hash(fi * 3 + k * 17) * W)
    local y = s.standsTop + 14 + floor(hash(fi + k * 5) * (s.standsH - 20))
    love.graphics.setColor(1, 1, 1, 0.3 + 0.6 * hh)
    love.graphics.rectangle("fill", x, y, 2, 2)
  end
  scrolled(s.boards, W, s.boardsTop, clock * 60, false)
  scrolled(s.ground, W, s.trackTop, clock * 40, false)
  -- kerb: red and white blocks on the near edge of the boards, scrolling fast
  local kerb = floor(clock * 140)
  for k = -1, floor(W / 10) + 1 do
    local red = (k + floor(kerb / 10)) % 2 == 0
    love.graphics.setColor(red and 0.88 or 0.95, red and 0.2 or 0.95, red and 0.2 or 0.97, 1)
    love.graphics.rectangle("fill", k * 10 - kerb % 10, s.trackTop, 10, 3)
  end
  drawPacks(s, clock)
  -- foreground speed streaks across the track
  for k = 1, 9 do
    local sp = 520 + 360 * hash(k)
    local x = (W + 80) - ((clock * sp + hash(k + 40) * 900) % (W + 160))
    local y = s.trackTop + 8 + floor(hash(k + 90) * (s.trackBot - s.trackTop - 14))
    love.graphics.setColor(1, 0.9, 0.7, 0.07 + 0.08 * hash(k + 5))
    love.graphics.rectangle("fill", floor(x), y, 40 + floor(70 * hash(k + 11)), 1)
  end
  -- track-to-footer edge
  love.graphics.setColor(0.02, 0.03, 0.07, 1)
  love.graphics.rectangle("fill", 0, s.trackBot, W, s.h - s.trackBot)
  C.chequer(0, s.trackBot, W, -clock * 12, 1, 3)
  -- top strip
  C.chequer(0, 0, W, clock * 10, 0.95, 2)
  -- vignette: darken the screen edges a little so the lockup pops
  for i = 0, 5 do
    love.graphics.setColor(0, 0, 0, 0.05 * (6 - i))
    love.graphics.rectangle("fill", 0, 0, 2 + i * 3, s.h)
    love.graphics.rectangle("fill", W - 2 - i * 3, 0, 2 + i * 3, s.h)
  end
  -- lockup with a soft dark halo behind it
  local ly = s.lockY
  local lw = Bigfont.width("capsi", WORD, s.lockScale)
  local halo = Tween.progress(t, 0.1, 0.4)
  for i = 0, 5 do
    love.graphics.setColor(0.01, 0.02, 0.06, 0.1 * halo)
    rect(W / 2 - lw / 2 - 30 + i * 4, ly - 12 + i * 2, lw + 60 - i * 8, 14 * s.lockScale + 24 - i * 4)
  end
  Title.lockup(L, s, t, clock, W / 2, ly, s.lockScale)
  -- tagline plate
  local ty = ly + 14 * s.lockScale + (s.big and 18 or 12)
  local e = Tween.outCubic(Tween.progress(t, 0.7, 0.3))
  if e > 0 then
    local txt = "1 TO 4 PLAYERS"
    local ts = g.big and 2 or 1
    local tw = PixelFont.width(txt, ts)
    local pw, ph = tw + 64, 7 * ts + 8
    local px = floor(W / 2 - pw / 2 + (1 - e) * W * 0.5)
    love.graphics.setColor(0, 0, 0, 0.85)
    Ui.slant(px - 2, ty - 2, pw + 4, ph + 4, 8)
    C.gradient(px, ty, pw, ph, { 0.2, 0.28, 0.6 }, { 0.05, 0.07, 0.2 }, 1)
    love.graphics.setColor(1, 0.82, 0.2, 1)
    rect(px, ty, pw, 1)
    rect(px, ty + ph - 1, pw, 1)
    PixelFont.print(txt, px + 32, ty + 4, { 1, 1, 1, 1 }, ts, true)
    Ui.chevrons(px + 10, ty + floor((ph - 9) / 2), 9, 3, { 1, 0.82, 0.2, 1 }, 1)
    Ui.chevrons(px + pw - 12, ty + floor((ph - 9) / 2), 9, 3, { 1, 0.82, 0.2, 1 }, -1)
  end
  -- PRESS A
  local pe = Tween.outBack(Tween.progress(t, 0.95, 0.35))
  if pe > 0 then
    local on = (clock * 1.8) % 1 < 0.62
    local label = "PRESS"
    local sc = g.big and 2 or 1
    local bw = 13 * (g.big and 2 or 1)
    local lw2 = Bigfont.width("capsi", label, sc)
    local total = lw2 + 10 + bw
    local py = s.trackBot + floor((s.h - s.trackBot - 14 * sc) / 2) + 2
    local px = floor(W / 2 - total / 2)
    local yy = py + floor((1 - pe) * 40)
    if on or t < 1.6 then
      Bigfont.print("capsi", label, px, yy, { 1, 1, 1, 1 }, { scale = sc })
      C.button(px + lw2 + 10, yy + floor((14 * sc - bw) / 2) - 1, "A", g.big and 2 or 1)
      Ui.chevrons(px - 26, yy + floor(7 * sc - 5), 11, 3, C.YELLOW, -1)
      Ui.chevrons(px + total + 14, yy + floor(7 * sc - 5), 11, 3, C.YELLOW, 1)
    end
  end
  -- entrance flash
  local fl = 1 - Tween.progress(t, 0, 0.25)
  if fl > 0 then
    love.graphics.setColor(1, 1, 1, 0.7 * fl)
    love.graphics.rectangle("fill", 0, 0, L.w, L.h)
  end
  local _ = cos
end

return Title
