-- Race presentation (G2-B): start tape and gates, declutter-placed rider tags, the start gantry with
-- lap board and flags, position cards and race clock in the top bar, referee banners for every decision
-- code, GO / FINAL LAP / chequered sequences, pre-start hints and pause banners. Reads the heat only.
-- LÖVE-dependent. Pure presentation logic lives in banners.lua, declutter.lua, present.lua, format.lua.
local Layout = require("src.render.layout")
local PixelFont = require("src.render.pixelfont")
local Bigfont = require("src.render.bigfont")
local Icons = require("src.render.icons")
local Bikes = require("src.render.bikes")
local Ui = require("src.render.ui")
local Banners = require("src.render.banners")
local Declutter = require("src.render.declutter")
local Format = require("src.render.format")
local Present = require("src.render.present")
local Tween = require("src.render.tween")
local Track = require("src.sim.track")
local World = require("src.sim.world")
local Heat = require("src.sim.heat")

local RaceView = {}

local floor, min, max, sin = math.floor, math.min, math.max, math.sin
local WHITE, DIM, YELLOW, RED, GREEN, GOLD, INK = Ui.WHITE, Ui.DIM, Ui.YELLOW, Ui.RED, Ui.GREEN, Ui.GOLD, Ui.INK
local rect = Ui.rect
local HZ = World.HZ

local function helmetColor(name)
  return Bikes.HELMETS[name] or WHITE
end

local function countHumans(heat)
  local n = 0
  for _, hr in ipairs(heat.riders) do if hr.human then n = n + 1 end end
  return n
end

-- Simulation clock in seconds: banner animation runs on it, so it is exact in frame-sequence captures
-- and pauses with the race.
local function simTime(heat) return heat.world.tick / HZ end

-- Infield zones, relative to the centre line of the track (world y = 0) ---------------------------------

local function zones(L)
  local H = floor(9.4 * L.ppm) -- half-height of the infield in pixels
  local cy = L.oy
  return {
    cx = L.w / 2, cy = cy, H = H,
    board = cy - H + 2,       -- gantry + lap board
    banner = cy - H + (L.w >= 640 and 50 or 42), -- main banner (up to 36 px)
    lines = cy - H + (L.w >= 640 and 98 or 90),  -- hints and compact decision lines
    big = L.w >= 640,
    maxW = (L.w >= 640) and 400 or 320,
  }
end

-- World -> screen helpers for the start line ------------------------------------------------

local function startLine(heat, L)
  local tr = heat.track
  local w = Track.widthAt(tr, tr.length)
  -- angled tape: the inside end is set back by the gate stagger
  local back = 3 * ((tr.def.start and tr.def.start.stagger) or 0)
  local x1, y1 = Track.pointAt(tr, tr.length - back, 0)
  local x2, y2 = Track.pointAt(tr, tr.length, w)
  local sx1, sy1 = Layout.toScreen(L, x1, y1)
  local sx2, sy2 = Layout.toScreen(L, x2, y2)
  return sx1, sy1, sx2, sy2
end

-- Tape: a taut tape across the track at the start line that lifts away to the outside.
function RaceView.drawTape(L, heat)
  local t = heat.tape
  local sx1, sy1, sx2, sy2 = startLine(heat, L)
  local progress = 0
  if t.state == "rising" then progress = math.min(1, t.t / heat.rules.start.tape_rise) end
  if t.state == "up" then return end
  local ax, ay = sx1 + (sx2 - sx1) * progress, sy1 + (sy2 - sy1) * progress
  -- tape shadow, then the yellow/black striped tape itself, with a slight sag while it rises
  love.graphics.setLineWidth(1)
  love.graphics.setColor(0, 0, 0, 0.28)
  love.graphics.line(ax + 2, ay + 3, sx2 + 2, sy2 + 3)
  local len = math.max(1, math.sqrt((sx2 - ax) ^ 2 + (sy2 - ay) ^ 2))
  local steps = floor(len / 3)
  for i = 0, steps do
    local f = i / math.max(1, steps)
    local px, py = ax + (sx2 - ax) * f, ay + (sy2 - ay) * f
    local sag = (t.state == "rising") and sin(f * 3.14159) * 3 * progress or 0
    if i % 2 == 0 then
      love.graphics.setColor(1, 0.82, 0.16, 0.97)
    else
      love.graphics.setColor(0.12, 0.1, 0.06, 0.95)
    end
    rect(px, py - sag, 3, 2)
  end
  -- posts
  love.graphics.setColor(0.85, 0.87, 0.92, 1)
  rect(sx2 - 1, sy2 - 3, 3, 6)
  love.graphics.setColor(0.2, 0.22, 0.28, 1)
  rect(sx2 - 1, sy2 + 2, 3, 1)
end

-- Gate numbers on the grid before the start.
function RaceView.drawGates(L, heat)
  if heat.phase ~= "grid" and heat.phase ~= "ready" and heat.phase ~= "tape" then return end
  local tr = heat.track
  local stagger = (tr.def.start and tr.def.start.stagger) or 0
  local w = Track.widthAt(tr, tr.length)
  for g = 1, 4 do
    local x, y = Track.pointAt(tr, tr.length - 3.4 - (4 - g) * stagger, w * (g - 0.5) / 4)
    local sx, sy = Layout.toScreen(L, x, y)
    -- painted gate box
    love.graphics.setColor(1, 1, 1, 0.22)
    rect(sx - 8, sy + 9, 16, 1)
    PixelFont.printCentered(tostring(g), sx, sy + 12, { 1, 1, 1, 0.5 }, 1, false)
  end
end

-- Rider tags ----------------------------------------------------------------------------------------

local tagItems, tagOut, tagPos = {}, {}, {}
local tagOpts = { gap = 1 }

-- Draw one tag (full size or marker) at its placed rect.
local function drawTag(o, info, t)
  local c = helmetColor(info.color)
  if o.mini then
    if info.human then
      love.graphics.setColor(0, 0, 0, 0.85)
      rect(o.x - 1, o.y - 1, o.w + 2, o.h + 2)
      local pulse = 0.75 + 0.25 * sin(t * 8)
      love.graphics.setColor(1, 0.86 * pulse, 0.2 * pulse, 1)
      rect(o.x, o.y, o.w, o.h)
      love.graphics.setColor(c[1], c[2], c[3], 1)
      rect(o.x + 2, o.y + 2, o.w - 4, o.h - 4)
    else
      love.graphics.setColor(0, 0, 0, 0.85)
      rect(o.x - 1, o.y - 1, o.w + 2, o.h + 2)
      love.graphics.setColor(c[1], c[2], c[3], 1)
      rect(o.x, o.y, o.w, o.h)
    end
    return
  end
  if info.human then
    local pulse = 0.5 + 0.5 * sin(t * 7)
    love.graphics.setColor(1, 0.9 + 0.1 * pulse, 0.45 + 0.5 * pulse, 1)
    rect(o.x - 2, o.y - 2, o.w + 4, o.h + 4)
    love.graphics.setColor(0.04, 0.05, 0.1, 1)
    rect(o.x - 1, o.y - 1, o.w + 2, o.h + 2)
    -- badge (gold plate, dark text) then the position chip
    local bw = PixelFont.width(info.badge) + 4
    love.graphics.setColor(1, 0.82, 0.2, 1)
    rect(o.x, o.y, bw, o.h)
    love.graphics.setColor(1, 1, 1, 0.5)
    rect(o.x, o.y, bw, 1)
    PixelFont.print(info.badge, o.x + 2, o.y + floor((o.h - 7) / 2), INK, 1, false)
    Ui.chip(o.x + bw + 1, o.y, o.w - bw - 1, o.h, info.color, info.label)
    -- bobbing marker arrow above the plate
    local bob = floor(sin(t * 6) * 1.5 + 0.5)
    local ax = o.x + floor(o.w / 2)
    local ay = o.y - 7 - bob
    love.graphics.setColor(0.04, 0.05, 0.1, 1)
    rect(ax - 3, ay, 7, 1)
    rect(ax - 2, ay + 1, 5, 1)
    rect(ax - 1, ay + 2, 3, 1)
    rect(ax, ay + 3, 1, 1)
    love.graphics.setColor(1, 0.86, 0.2, 1)
    rect(ax - 2, ay, 5, 1)
    rect(ax - 1, ay + 1, 3, 1)
    rect(ax, ay + 2, 1, 1)
  else
    Ui.chip(o.x, o.y, o.w, o.h, info.color, info.label)
  end
end

-- One tag per rider: human tags carry a gold P1/YOU badge, are placed first and keep the spot above
-- the rider; the others are moved aside (leader line) or shrink to a marker when riders are bunched.
function RaceView.drawTags(L, heat, alpha)
  local humans = countHumans(heat)
  local order = Heat.order(heat)
  for i = 1, #heat.riders do tagPos[i] = nil end
  for pos, idx in ipairs(order) do tagPos[idx] = pos end
  local ppm = Bikes.pxPerMetre()
  local n = 0
  local t = love.timer.getTime()
  for i, hr in ipairs(heat.riders) do
    local rr = heat.world.riders[i]
    if not rr.out then
      n = n + 1
      local x, y = Bikes.pose(rr.bike, alpha)
      local sx, sy = Layout.toScreen(L, x, y)
      local pos = tagPos[i]
      local it = tagItems[n]
      if not it then it = { info = {} }; tagItems[n] = it end
      local info = it.info
      info.i, info.color, info.human = i, hr.color, hr.human
      info.label = (hr.finished and "F" or "") .. tostring(pos or "-")
      info.badge = hr.human and Present.humanLabel(hr.slot, humans) or nil
      local chipW = #info.label > 1 and 15 or 11
      it.x, it.y = floor(sx + 0.5), floor(sy + 0.5)
      if hr.human then
        it.w, it.h = PixelFont.width(info.badge) + 4 + 1 + chipW, 11
        it.mw, it.mh = 7, 7
        it.prio = hr.slot
      else
        it.w, it.h = chipW, 9
        it.mw, it.mh = 5, 5
        it.prio = 10 + (pos or 5)
      end
      info.fall = rr.fall ~= nil
    end
  end
  tagOpts.clear = floor(ppm * 1.2)
  tagOpts.body = floor(ppm * 0.55)
  tagOpts.bodyW, tagOpts.bodyH = floor(ppm * 0.9), floor(ppm * 0.5)
  tagOpts.x0, tagOpts.y0, tagOpts.x1, tagOpts.y1 = 3, L.hudTop + 8, L.w - 3, L.h - L.hudBottom - 3
  Declutter.place(tagItems, n, tagOpts, tagOut)
  -- leader lines first, then the tags, humans on top
  for k = 1, n do
    local o = tagOut[k]
    if o.leader then
      local c = helmetColor(tagItems[k].info.color)
      love.graphics.setColor(0, 0, 0, 0.7)
      love.graphics.line(o.lx + 1.5, o.ly + 1.5, o.ax + 1.5, o.ay + 1.5)
      love.graphics.setColor(c[1], c[2], c[3], 0.95)
      love.graphics.line(o.lx + 0.5, o.ly + 0.5, o.ax + 0.5, o.ay + 0.5)
    end
  end
  for pass = 1, 2 do
    for k = 1, n do
      local info = tagItems[k].info
      if (pass == 1) == (not info.human) then
        local o = tagOut[k]
        drawTag(o, info, t)
        if not o.leader and not o.mini and not info.human then
          -- pointer to the rider
          local c = helmetColor(info.color)
          local px = o.x + floor(o.w / 2)
          love.graphics.setColor(0, 0, 0, 0.8)
          rect(px - 1, o.y + o.h + 1, 3, 1)
          rect(px, o.y + o.h + 2, 1, 1)
          love.graphics.setColor(c[1], c[2], c[3], 1)
          rect(px, o.y + o.h, 1, 1)
        end
        if info.fall and floor(t * 4) % 2 == 0 then
          PixelFont.outlinedCentered("!", o.x + o.w / 2, o.y - (info.human and 22 or 14), RED, 2)
        end
      end
    end
  end
end

-- Flags -----------------------------------------------------------------------------------------------

-- A short waving cloth on a pole.
local function drawFlag(x, y, w, h, kind)
  local t = love.timer.getTime()
  love.graphics.setColor(0, 0, 0, 0.5)
  rect(x - 1, y - 3, 4, h + 11)
  love.graphics.setColor(0.85, 0.87, 0.92, 1)
  rect(x, y - 2, 2, h + 8) -- pole
  for col = 0, w - 1 do
    local wave = floor(sin(t * 7 + col * 0.55) * 1.6 + 0.5)
    for row = 0, h - 1 do
      local c
      if kind == "chequer" then
        c = (floor(col / 3) + floor(row / 3)) % 2 == 0 and { 0.97, 0.97, 0.97 } or { 0.07, 0.07, 0.09 }
      elseif kind == "red" then
        c = { 0.92, 0.16, 0.14 }
        if row == 0 or row == h - 1 then c = { 0.6, 0.07, 0.08 } end
      else
        c = { 1, 0.84, 0.1 }
        if row == 0 or row == h - 1 then c = { 0.75, 0.55, 0.05 } end
      end
      love.graphics.setColor(c[1], c[2], c[3], 1)
      rect(x + 2 + col, y + row + wave, 1, 1)
    end
  end
end

-- Start gantry and lap board -----------------------------------------------------------------------------

local LAMPS = { { 1, 0.16, 0.12 }, { 1, 0.82, 0.12 }, { 0.2, 1, 0.3 } }

local function drawGantry(x, y, on)
  love.graphics.setColor(0, 0, 0, 0.35)
  rect(x + 1, y + 3, 52, 20)
  love.graphics.setColor(0.1, 0.11, 0.16, 1)
  rect(x, y, 52, 20)
  love.graphics.setColor(0.36, 0.4, 0.5, 1)
  rect(x, y, 52, 1)
  rect(x, y, 1, 20)
  love.graphics.setColor(0.03, 0.03, 0.06, 1)
  rect(x, y + 19, 52, 1)
  rect(x + 51, y, 1, 20)
  for k = 1, 3 do
    local c = LAMPS[k]
    local lx = x + 10 + (k - 1) * 16
    love.graphics.setColor(0, 0, 0, 1)
    rect(lx - 6, y + 4, 12, 12)
    if on[k] then
      love.graphics.setBlendMode("add")
      love.graphics.setColor(c[1], c[2], c[3], 0.28)
      rect(lx - 9, y + 1, 18, 18)
      love.graphics.setColor(c[1], c[2], c[3], 0.25)
      rect(lx - 7, y + 3, 14, 14)
      love.graphics.setBlendMode("alpha")
      love.graphics.setColor(c[1], c[2], c[3], 1)
      rect(lx - 5, y + 5, 10, 10)
      love.graphics.setColor(1, 1, 1, 0.85)
      rect(lx - 4, y + 6, 4, 2)
    else
      love.graphics.setColor(c[1] * 0.2, c[2] * 0.2, c[3] * 0.2, 1)
      rect(lx - 5, y + 5, 10, 10)
      love.graphics.setColor(1, 1, 1, 0.1)
      rect(lx - 4, y + 6, 4, 2)
    end
  end
end

-- Gantry (lamps), lap board with big numerals and a status line, flags and the bell. Centred on cx.
function RaceView.drawBoard(heat, Z)
  local phase = heat.phase
  local on = { false, false, false } -- red, yellow, green lamps
  local label, col = "", DIM
  local status, sage = Banners.status(heat)
  local t = love.timer.getTime()
  if phase == "grid" then label, col = "GRID", DIM
  elseif phase == "ready" or phase == "tape" then on[1], label, col = true, "READY", RED
  elseif phase == "racing" then
    if status == "go" then on[3], label, col = true, "GO!", GREEN
    elseif status == "lastlap" then on[2], label, col = true, "FINAL LAP", YELLOW
    elseif heat.flag == "green" then on[3], label, col = true, "GO!", GREEN
    elseif heat.flag == "yellow" then on[2], label, col = true, "FINAL LAP", YELLOW end
  elseif phase == "finishing" then label, col = "FINISH", WHITE
  elseif phase == "stopped" then
    on[1], label, col = Tween.blink(t, 0.5, 0.3), "RACE STOPPED", RED
  elseif phase == "done" then label, col = "FINISHED", WHITE end
  local x = floor(Z.cx - 59)
  local y = Z.board
  drawGantry(x, y + (Z.big and 7 or 0), on)
  -- lap board: big numerals (scale 2 at 640x512)
  local lap, laps = Banners.leaderLap(heat)
  local px, pw = x + 56, 62
  local ph = Z.big and 34 or 20
  local lastLap = (status == "lastlap") or (lap == laps and phase == "racing" and heat.flag == "yellow")
  local flash = lastLap and Tween.blink(simTime(heat), 0.5, 0.25)
  Ui.panel(px, y, pw, ph, 0.95, lastLap and YELLOW or nil, {
    top = flash and { 0.55, 0.42, 0.04 } or Ui.NAVY_HI, bot = flash and { 0.3, 0.22, 0.02 } or Ui.NAVY_LO,
    frame = lastLap and YELLOW or { 0.4, 0.45, 0.6, 0.8 },
  })
  local txt = lap .. "/" .. laps
  if Z.big then
    PixelFont.print("LAP", px + 6, y + 4, lastLap and YELLOW or DIM, 1, false)
    Bigfont.printRight("numi", txt, px + pw - 6, y + 9, WHITE, { outline = false, shadow = true, scale = 2 })
  else
    PixelFont.print("LAP", px + 6, y + 7, lastLap and YELLOW or DIM, 1, false)
    Bigfont.printRight("numi", txt, px + pw - 6, y + 4, WHITE, { outline = false, shadow = true })
  end
  PixelFont.outlinedCentered(label, Z.cx, y + ph + 4, col, 1)
  -- flags and bell
  if status == "lastlap" or (phase == "racing" and heat.flag == "yellow") then
    drawFlag(floor(Z.cx + 66), y - 2, 16, 11, "yellow")
    local bob = floor(sin(t * 10) * 1.5)
    Icons.draw("bell", floor(Z.cx - 59 - 17 + bob), y + 4)
  end
  if phase == "finishing" or phase == "done" then drawFlag(floor(Z.cx + 66), y - 2, 18, 12, "chequer") end
  if phase == "stopped" then drawFlag(floor(Z.cx + 66), y - 2, 16, 11, "red") end
  return sage
end

-- Cards ---------------------------------------------------------------------------------------------------

local function drawCard(L, session, heat, x, y, cw, ch, row, humans, t)
  local big = L.w >= 640
  local hr = heat.riders[row.i]
  local rr = heat.world.riders[row.i]
  local c = helmetColor(hr.color)
  local excluded = hr.excluded
  local leader = row.pos == 1
  local frame
  if hr.human then
    local p = 0.5 + 0.5 * sin(t * 5)
    frame = { 1, 0.78 + 0.18 * p, 0.2 + 0.5 * p, 1 }
  end
  Ui.panel(x, y, cw, ch, excluded and 0.6 or 0.92, nil, {
    top = hr.human and { 0.2, 0.22, 0.4 } or nil, frame = frame,
  })
  if leader and not excluded then
    love.graphics.setColor(GOLD[1], GOLD[2], GOLD[3], 1)
    rect(x + 1, y, cw - 2, 1)
  end
  local chipW, chipH = big and 18 or 13, ch - 4
  Ui.numChip(x + 2, y + 2, chipW, chipH, hr.color, row.pos and tostring(row.pos) or "-")
  local tx = x + chipW + 6
  local r1 = y + (big and 3 or 1)
  local r2 = y + (big and 12 or 9)
  -- row 1: human badge or the rider name; penalty and warnings on the right
  local right = x + cw - 4
  if hr.penalty > 0 then
    local pen = "+" .. hr.penalty .. "S"
    right = right - PixelFont.width(pen)
    PixelFont.print(pen, right, r1, YELLOW, 1, false)
    right = right - 3
  end
  if hr.warnings > 0 then
    local w = hr.warnings * 4 - 1
    for k = 0, hr.warnings - 1 do
      love.graphics.setColor(1, 0.86, 0.2, 1)
      rect(right - w + k * 4, r1 + 1, 3, 4)
      rect(right - w + k * 4, r1 + 6, 3, 1)
    end
    right = right - w - 3
  end
  if hr.human then
    Ui.badge(tx, r1 - 1, Present.humanLabel(hr.slot, humans), GOLD, INK, 9)
  else
    local name = Format.fit(hr.name, max(12, right - tx), 1)
    PixelFont.print(name, tx, r1, excluded and DIM or WHITE, 1, false)
  end
  -- row 2: state or lap; cumulative points on the right
  local info, icol
  if excluded then info, icol = "EXCLUDED", RED
  elseif hr.finished then info, icol = "FINISHED", GREEN
  elseif rr.fall then info, icol = (floor(t * 4) % 2 == 0) and "DOWN" or "", RED
  else info, icol = "LAP " .. min(heat.laps, Heat.lapOf(heat, row.i)) .. "/" .. heat.laps, DIM end
  PixelFont.print(info, tx, r2, icol, 1, false)
  local pts = tostring(session.comp.points[row.i] or 0) .. "P"
  PixelFont.print(pts, x + cw - 4 - PixelFont.width(pts), r2, GOLD, 1, false)
  -- race progress strip with a tick per lap
  local total = heat.laps * heat.track.length
  local prog = hr.finished and 1 or Tween.clamp01(rr.dist / total)
  local bx, bw = tx, x + cw - 4 - tx
  local by = big and (y + ch - 3) or (y + ch - 1)
  local bh = big and 2 or 1
  love.graphics.setColor(0, 0, 0, 0.55)
  rect(bx, by, bw, bh)
  love.graphics.setColor(c[1], c[2], c[3], excluded and 0.3 or 1)
  rect(bx, by, floor(bw * prog), bh)
  love.graphics.setColor(0, 0, 0, 0.8)
  for k = 1, heat.laps - 1 do rect(bx + floor(bw * k / heat.laps), by, 1, bh) end
end

-- Position cards in the top bar, ordered by race position (excluded riders last).
function RaceView.drawCards(L, session, heat)
  local order = Heat.order(heat)
  local rows = {}
  for pos, i in ipairs(order) do rows[#rows + 1] = { pos = pos, i = i } end
  for i, hr in ipairs(heat.riders) do
    if hr.excluded then rows[#rows + 1] = { pos = nil, i = i } end
  end
  local big = L.w >= 640
  local x0 = big and 100 or 84
  local avail = L.w - x0 - (big and 92 or 78)
  local cw = floor(avail / 4)
  local ch = L.hudTop - 6
  local humans = countHumans(heat)
  local t = love.timer.getTime()
  for r, row in ipairs(rows) do
    drawCard(L, session, heat, x0 + (r - 1) * cw, 2, cw - 3, ch, row, humans, t)
  end
end

-- Pre-start instructions for the humans (what B does depends on the phase).
local function startHint(heat, human)
  if heat.phase == "grid" then return "TAKE YOUR GATES" end
  local st = heat.rules.start
  if heat.phase == "ready" or heat.phase == "tape" then
    if st.auto_launch then return "HOLD A TO REV (OR B+A FOR A BETTER LAUNCH), RELEASE B AT THE TAPE" end
    return "HOLD B + A TO REV, RELEASE B WHEN THE TAPE RISES"
  end
  if heat.phase == "racing" and heat.flag == "green" then
    local hr = heat.riders[human]
    if hr and not hr.released then return "RELEASE B!" end
  end
  return nil
end

-- Banners -------------------------------------------------------------------------------------------------

-- Bright flash across the whole playfield when a decision lands (red decisions hardest).
local function drawFlash(L, col, age, strength)
  local k = 1 - age / 0.4
  if k <= 0 then return end
  love.graphics.setColor(col[1], col[2], col[3], 0.18 * k * strength)
  rect(0, L.hudTop, L.w, L.h - L.hudTop - L.hudBottom)
end

-- Large banner: icon plate, headline (big italic caps), optional sub line and the rider's helmet.
-- `style`: colour table; `age` drives the entrance (grow, flash) and the scrolling hazard border.
local function drawBigBanner(Z, y, o)
  local col = o.color
  local head, sub = o.head, o.sub
  local maxW = Z.maxW
  local useCaps = Bigfont.width("capsi", head) <= maxW - 70
  local hw = useCaps and Bigfont.width("capsi", head) or PixelFont.width(head, 2)
  local subLines = sub and Format.wrap(sub, maxW - 24, 1, 2) or {}
  local subW = 0
  for _, ln in ipairs(subLines) do subW = max(subW, PixelFont.width(ln, 1)) end
  local helm = o.rider and 17 or 0
  local iconW = o.icon and 30 or 0
  local textW = max(hw + helm, subW)
  local w = min(maxW + 40, iconW + textW + 26)
  local h = 26 + 9 * #subLines + (#subLines > 0 and 1 or 0)
  local grow, alpha = Tween.envelope(o.age, o.life, Banners.GROW, Banners.FADE)
  if alpha <= 0 then return end
  local e = Tween.outBack(grow)
  local bw = floor(w * (0.55 + 0.45 * e))
  local x = floor(Z.cx - bw / 2)
  local slant = 6
  -- body
  love.graphics.setColor(0, 0, 0, 0.55 * alpha)
  Ui.slant(x + 2, y + 3, bw, h, slant)
  love.graphics.setColor(0, 0, 0, 0.9 * alpha)
  Ui.slant(x - 1, y - 1, bw + 2, h + 2, slant)
  local top, bot = { col[1] * 0.28 + 0.04, col[2] * 0.28 + 0.04, col[3] * 0.28 + 0.06 }, { 0.03, 0.04, 0.09 }
  -- gradient body drawn row by row in the slanted shape
  for r = 0, h - 1 do
    local off = floor((h - 1 - r) * slant / max(1, h - 1) + 0.5)
    local cr, cg, cb = Ui.mix(top, bot, r / max(1, h - 1))
    love.graphics.setColor(cr, cg, cb, 0.96 * alpha)
    love.graphics.rectangle("fill", x + off, y + r, bw, 1)
  end
  -- hazard borders
  if o.stripes then
    local cc = { col[1], col[2], col[3], alpha }
    local dk = { 0.05, 0.05, 0.08, alpha }
    Ui.stripes(x + 4, y, bw - 8, 3, cc, dk, -o.age * 24, 4)
    Ui.stripes(x + 2, y + h - 3, bw - 8, 3, cc, dk, o.age * 24, 4)
  else
    love.graphics.setColor(col[1], col[2], col[3], alpha)
    rect(x + 3, y, bw - 6, 2)
    rect(x + 2, y + h - 2, bw - 6, 2)
  end
  if grow < 1 then return end
  -- icon plate on the left
  local tx = x + 14
  if o.icon then
    love.graphics.setColor(col[1], col[2], col[3], alpha)
    Ui.slant(x + 8, y + 4, 26, h - 8, 3)
    love.graphics.setColor(1, 1, 1, 0.3 * alpha)
    rect(x + 11, y + 4, 23, 1)
    local iw, ih = Icons.size(o.icon)
    Icons.draw(o.icon, x + 8 + floor((26 - iw) / 2), y + floor((h - ih) / 2), 1, alpha)
    tx = x + 8 + 26 + 8
  end
  local ty = y + (#subLines > 0 and 5 or 6)
  if o.rider then
    Icons.helmet(tx, ty + 1, helmetColor(o.rider), 1)
    tx = tx + 17
  end
  local hc = { col[1], col[2], col[3], alpha }
  -- a white flash on arrival
  if o.age < 0.7 and floor(o.age * 12) % 2 == 0 then hc = { 1, 1, 1, alpha } end
  if useCaps then
    Bigfont.print("capsi", head, tx, ty, hc)
  else
    PixelFont.outlined(head, tx, ty, hc, 2)
  end
  for k, ln in ipairs(subLines) do
    PixelFont.print(ln, tx - (o.rider and 17 or 0), y + 22 + (k - 1) * 9, { 1, 1, 1, alpha }, 1, true)
  end
end

-- One compact line: icon, then text on a dark pill.
local function drawCompactLine(Z, y, d, age)
  local s = Banners.spec(d.code)
  local col = Ui.named(s.color)
  local _, alpha = Tween.envelope(age, s.life, 0.12, 0.6)
  if alpha <= 0 then return end
  local text = Format.fit(Banners.line(d), Z.maxW - 30, 1)
  local tw = PixelFont.width(text)
  local w = tw + 28
  local x = floor(Z.cx - w / 2)
  love.graphics.setColor(0.03, 0.04, 0.09, 0.82 * alpha)
  Ui.slant(x, y, w, 13, 3)
  love.graphics.setColor(col[1], col[2], col[3], alpha)
  rect(x + 3, y + 12, w - 3, 1)
  Icons.draw(s.icon, x + 2, y - 1, 1, alpha)
  PixelFont.print(text, x + 20, y + 3, { col[1], col[2], col[3], alpha }, 1, true)
end

-- The status banners that do not come from a referee decision: GO!, FINAL LAP, CHEQUERED FLAG.
local function drawStatusBanner(Z, y, kind, age, heat)
  local t = simTime(heat)
  if kind == "go" then
    local g, alpha = Tween.envelope(age, Banners.GO_LIFE, 0.12, 0.4)
    if alpha <= 0 then return end
    local sc = floor(1 + 1.0 * Tween.outBack(g) + 0.5)
    local on = floor(age * 10) % 2 == 0
    local col = on and { 0.45, 1, 0.5, alpha } or { 1, 1, 1, alpha }
    local w = Bigfont.width("capsi", "GO!", 2)
    Ui.chevrons(floor(Z.cx - w / 2 - 28), y + 5, 22, 3, { 0.3, 1, 0.4, alpha }, -1)
    Ui.chevrons(floor(Z.cx + w / 2 + 8), y + 5, 22, 3, { 0.3, 1, 0.4, alpha }, 1)
    Bigfont.printCentered("capsi", "GO!", Z.cx, y + 1, col, { scale = min(2, sc) })
  elseif kind == "lastlap" then
    local g, alpha = Tween.envelope(age, Banners.LASTLAP_M / 24, 0.2, 0.6)
    if alpha <= 0 then return end
    local flash = age < 1.5 and floor(age * 8) % 2 == 0
    drawBigBanner(Z, y, {
      color = YELLOW, head = "FINAL LAP", sub = nil, icon = "bell", age = age, life = Banners.LASTLAP_M / 24,
      stripes = true,
    })
    if flash then
      love.graphics.setColor(1, 1, 0.6, 0.18 * alpha * g)
      rect(Z.cx - 70, y, 140, 26)
    end
  elseif kind == "chequered" then
    local order = Heat.order(heat)
    local winner = order[1] and heat.riders[order[1]].finished and heat.riders[order[1]] or nil
    local sub = winner and ("WINNER - " .. winner.name) or nil
    drawBigBanner(Z, y, {
      color = WHITE, head = "CHEQUERED FLAG", sub = sub, icon = "chequer", age = age, life = Banners.CHEQUERED_LIFE,
      stripes = true, rider = winner and order[1] or nil,
    })
    -- scrolling chequer strip under the banner
    local sw = 150
    local sx = floor(Z.cx - sw / 2)
    local sy = y + (sub and 40 or 30)
    local ph = floor(t * 12)
    for cx = 0, sw / 4 - 1 do
      for cyy = 0, 1 do
        love.graphics.setColor(((cx + cyy + ph) % 2 == 0) and 0.95 or 0.06, ((cx + cyy + ph) % 2 == 0) and 0.95 or 0.06,
          ((cx + cyy + ph) % 2 == 0) and 0.98 or 0.1, 0.9)
        rect(sx + cx * 4, sy + cyy * 4, 4, 4)
      end
    end
  end
end

-- Zone B + C: main banner, status banner, start hint, compact lines, flashes.
local function drawMessages(L, heat, Z, humanSlot)
  local tick = heat.world.tick
  local res = Banners.collect(heat, tick)
  local d = res.main
  local y = Z.banner
  local lineY = Z.lines
  if d then
    local s = Banners.spec(d.code)
    local head, sub = Banners.text(d)
    local red = (s.color == "red")
    drawBigBanner(Z, y, {
      color = Ui.named(s.color), head = head, sub = sub, icon = s.icon, age = res.mainAge,
      life = max(s.life, res.mainAge + 1), rider = d.rider and heat.riders[d.rider] and heat.riders[d.rider].color
        or nil,
      stripes = red or s.color == "yellow",
    })
    drawFlash(L, Ui.named(s.color), res.mainAge, red and 1.4 or 0.8)
  else
    local kind, age = Banners.status(heat)
    if kind then drawStatusBanner(Z, y, kind, age, heat) end
  end
  -- start hint (wrapped to the infield)
  if humanSlot then
    local hint = startHint(heat, humanSlot)
    if hint then
      local blink = (heat.phase ~= "racing") or (floor(love.timer.getTime() * 4) % 2 == 0)
      if blink then
        local lines = Format.wrap(hint, Z.maxW, 1, 2)
        for _, line in ipairs(lines) do
          PixelFont.outlinedCentered(line, Z.cx, lineY, YELLOW, 1)
          lineY = lineY + 11
        end
        lineY = lineY + 2
      end
    end
  end
  local maxLines = (L.w >= 640) and Banners.MAX_COMPACT or 2
  for k = 1, min(res.n, maxLines) do
    drawCompactLine(Z, lineY, res.list[k], res[k])
    lineY = lineY + 15
  end
end

-- Everything that belongs on top of the stadium and the bikes.
function RaceView.drawOverlay(L, heat, alpha, opts)
  RaceView.drawTags(L, heat, alpha)
  local Z = zones(L)
  RaceView.drawBoard(heat, Z)
  local humanSlot
  for slot, h in ipairs(heat.riders) do
    if h.human then humanSlot = humanSlot or slot end
  end
  drawMessages(L, heat, Z, humanSlot)
  if opts and opts.pause then RaceView.drawPause(L, opts.pause, opts) end
end

-- Pause and system banners: PAUSED, PAUSED - PRESS A (window focus lost), CONTROLLER LOST.
function RaceView.drawPause(L, kind, opts)
  local Z = zones(L)
  local t = love.timer.getTime()
  love.graphics.setColor(0, 0, 0, 0.35)
  rect(0, L.hudTop, L.w, L.h - L.hudTop - L.hudBottom)
  local col, head, sub = Ui.CYAN, "PAUSED", nil
  if kind == "focus" then col, head, sub = Ui.CYAN, "PAUSED", "PRESS A TO RESUME"
  elseif kind == "controller" then
    col, head = Ui.RED, "CONTROLLER LOST"
    local names = {}
    for _, slot in ipairs((opts and opts.lostSlots) or {}) do names[#names + 1] = "P" .. slot end
    sub = (#names > 0 and (table.concat(names, " ") .. ": ") or "") .. "RECONNECT, OR PRESS ENTER FOR AI"
  end
  local pulse = 0.5 + 0.5 * sin(t * 4)
  drawBigBanner(Z, Z.banner - 4, {
    color = { col[1], col[2], col[3] }, head = head, sub = sub, icon = (kind == "controller") and "warn" or "info",
    age = 5, life = 100, stripes = kind == "controller",
  })
  if not sub then return end
  love.graphics.setColor(col[1], col[2], col[3], 0.25 * pulse)
  rect(0, L.hudTop, L.w, 1)
end

-- Top and bottom bars -------------------------------------------------------------------------------------

local PROFILE_COLORS = {
  arcade = { 1, 0.55, 0.15, 1 },
  simulation = { 0.3, 0.85, 1, 1 },
}

-- Top and bottom bars: heat, race clock, position cards, profile; controls hint below.
function RaceView.drawBars(L, session, opts)
  local heat = session.heat
  local big = L.w >= 640
  local pc = PROFILE_COLORS[session.profileId] or WHITE
  -- top bar
  Ui.gradient(0, 0, L.w, L.hudTop - 3, { 0.09, 0.12, 0.24 }, { 0.02, 0.03, 0.08 }, 0.96)
  love.graphics.setColor(pc[1], pc[2], pc[3], 1)
  rect(0, L.hudTop - 4, L.w, 2)
  love.graphics.setColor(1, 1, 1, 0.1)
  rect(0, 0, L.w, 1)
  -- left block: heat number and the race clock in big numerals (frozen at the flag)
  local heatText = "HEAT " .. session.heatNo .. "/" .. session.comp.heats
  PixelFont.print(heatText, big and 6 or 5, big and 3 or 1, GOLD, 1, false)
  local secs
  if heat.raceStartTick then
    local endTick = heat.firstFinishTick or heat.world.tick
    secs = (endTick - heat.raceStartTick) / HZ
  end
  local clock = Format.clock(secs or 0)
  local cc = (not secs) and DIM or (heat.firstFinishTick and GOLD or WHITE)
  Bigfont.print("num", clock, big and 6 or 5, big and 12 or 8, cc, { outline = false, shadow = true })
  RaceView.drawCards(L, session, heat)
  -- profile chip (right), restart counter below it
  local prof = session.profile.name or session.profileId:upper()
  local pw = PixelFont.width(prof) + 12
  love.graphics.setColor(0, 0, 0, 0.8)
  Ui.slant(L.w - pw - 6, 3, pw + 2, 13, 3)
  love.graphics.setColor(pc[1], pc[2], pc[3], 1)
  Ui.slant(L.w - pw - 5, 4, pw, 11, 3)
  love.graphics.setColor(1, 1, 1, 0.4)
  rect(L.w - pw - 2, 4, pw - 3, 1)
  PixelFont.print(prof, L.w - pw + 1, 6, INK, 1, false)
  if heat.restarts > 0 then
    local txt = "RESTART " .. heat.restarts .. "/" .. heat.rules.race.max_restarts
    PixelFont.print(txt, L.w - 6 - PixelFont.width(txt), big and 18 or 12, YELLOW, 1, false)
  end
  -- bottom bar: logo, controls hint
  Ui.gradient(0, L.h - L.hudBottom + 3, L.w, L.hudBottom - 3, { 0.05, 0.07, 0.15 }, { 0.02, 0.03, 0.07 }, 0.96)
  love.graphics.setColor(pc[1], pc[2], pc[3], 0.9)
  rect(0, L.h - L.hudBottom + 2, L.w, 1)
  local by = L.h - L.hudBottom + 3 + floor((L.hudBottom - 10) / 2)
  PixelFont.print("SPEEDWAY '96", 6, by, GOLD, 1, true)
  local hint = opts and opts.hint or "<> STEER   A THROTTLE   B CLUTCH, THEN SLIDE"
  PixelFont.printCentered(hint, L.w / 2 + (big and 30 or 36), by, DIM, 1, false)
end

return RaceView
