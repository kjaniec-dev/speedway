-- Race presentation (G2): start tape and gates, rider tags, the start gantry with lamps and
-- flags, position cards in the top bar, referee banners, pre-start hints. Reads the heat only.
-- LÖVE-dependent.
local Layout = require("src.render.layout")
local PixelFont = require("src.render.pixelfont")
local Bikes = require("src.render.bikes")
local Ui = require("src.render.ui")
local Track = require("src.sim.track")
local World = require("src.sim.world")
local Heat = require("src.sim.heat")

local RaceView = {}

local floor, min, max, sin = math.floor, math.min, math.max, math.sin
local WHITE, DIM, YELLOW, RED, GREEN, CYAN, GOLD = Ui.WHITE, Ui.DIM, Ui.YELLOW, Ui.RED, Ui.GREEN, Ui.CYAN, Ui.GOLD
local rect = Ui.rect

local DECISION_COLORS = {
  FALSE_START = RED, TAPE_CONTACT = RED, EXCLUDED = RED, WRONG_WAY = RED, CUTTING = YELLOW,
  WARNING = YELLOW, TIME_PENALTY = YELLOW, CRASH = { 1, 0.6, 0.2, 1 }, RACE_STOPPED = RED,
  RESTART = CYAN, RACING_INCIDENT = DIM, REPOSITION = CYAN,
}

local function helmetColor(name)
  return Bikes.HELMETS[name] or WHITE
end

local function clockText(t)
  local m = floor(t / 60)
  return string.format("%d:%04.1f", m, t - m * 60)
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

-- Position tag above each rider: helmet-colour plate with the position, a pointer to the rider,
-- and a white frame for humans.
function RaceView.drawTags(L, heat, alpha)
  local lift = floor(Bikes.pxPerMetre() * 1.45)
  for i, hr in ipairs(heat.riders) do
    local rr = heat.world.riders[i]
    if not rr.out then
      local x, y = Bikes.pose(rr.bike, alpha)
      local sx, sy = Layout.toScreen(L, x, y)
      sx, sy = floor(sx + 0.5), floor(sy + 0.5)
      local pos = Heat.positionOf(heat, i)
      local label = (hr.finished and "F" or "") .. tostring(pos or "-")
      local w = #label > 1 and 15 or 11
      local tx, ty = sx - floor(w / 2), sy - lift - 11
      local c = helmetColor(hr.color)
      if hr.human then
        love.graphics.setColor(1, 1, 1, 0.95)
        rect(tx - 2, ty - 2, w + 4, 13)
      end
      Ui.chip(tx, ty, w, 9, hr.color, label)
      love.graphics.setColor(0, 0, 0, 0.8)
      rect(sx - 1, ty + 10, 3, 1)
      rect(sx, ty + 11, 1, 1)
      love.graphics.setColor(c[1], c[2], c[3], 1)
      rect(sx, ty + 10, 1, 1)
      if rr.fall and floor(love.timer.getTime() * 4) % 2 == 0 then
        PixelFont.outlinedCentered("!", sx, ty - 12, RED, 2)
      end
    end
  end
end

-- Flag drawing: a short waving cloth on a pole ----------------------------------------------------
local function drawFlag(x, y, w, h, kind)
  local t = love.timer.getTime()
  love.graphics.setColor(0.85, 0.87, 0.92, 1)
  rect(x, y - 2, 2, h + 8) -- pole
  for col = 0, w - 1 do
    local wave = floor(sin(t * 7 + col * 0.55) * 1.6 + 0.5)
    for row = 0, h - 1 do
      local c
      if kind == "chequer" then
        c = (floor(col / 3) + floor(row / 3)) % 2 == 0 and { 0.97, 0.97, 0.97 } or { 0.07, 0.07, 0.09 }
      else
        c = { 1, 0.84, 0.1 }
        if row == 0 or row == h - 1 then c = { 0.75, 0.55, 0.05 } end
      end
      love.graphics.setColor(c[1], c[2], c[3], 1)
      rect(x + 2 + col, y + row + wave, 1, 1)
    end
  end
end

-- Start gantry (lamps + status text + flags), centred near the top of the infield.
function RaceView.drawSignals(heat, cx, y)
  local phase = heat.phase
  local on = { false, false, false } -- red, yellow, green lamps
  local label = ""
  local col = DIM
  if phase == "grid" then label, col = "GRID", DIM
  elseif phase == "ready" then on[1], label, col = true, "READY", RED
  elseif phase == "tape" then on[1], label, col = true, "READY", RED
  elseif phase == "racing" then
    if heat.flag == "green" then on[3], label, col = true, "GO!", GREEN
    elseif heat.flag == "yellow" then on[2], label, col = true, "LAST LAP", YELLOW end
  elseif phase == "finishing" then label, col = "CHEQUERED FLAG", WHITE
  elseif phase == "stopped" then on[1], label, col = true, "RACE STOPPED", RED
  elseif phase == "done" then label, col = "FINISHED", WHITE end
  -- gantry housing with bevel
  love.graphics.setColor(0, 0, 0, 0.35)
  rect(cx - 25, y + 3, 52, 18)
  love.graphics.setColor(0.1, 0.11, 0.16, 1)
  rect(cx - 26, y, 52, 18)
  love.graphics.setColor(0.32, 0.35, 0.45, 1)
  rect(cx - 26, y, 52, 1)
  rect(cx - 26, y, 1, 18)
  love.graphics.setColor(0.03, 0.03, 0.06, 1)
  rect(cx - 26, y + 17, 52, 1)
  local lamps = { { 1, 0.16, 0.12 }, { 1, 0.82, 0.12 }, { 0.2, 1, 0.3 } }
  for k = 1, 3 do
    local c = lamps[k]
    local lx = cx - 16 + (k - 1) * 16
    love.graphics.setColor(0, 0, 0, 1)
    rect(lx - 5, y + 4, 10, 10)
    if on[k] then
      love.graphics.setBlendMode("add")
      love.graphics.setColor(c[1], c[2], c[3], 0.28)
      rect(lx - 8, y + 1, 16, 16)
      love.graphics.setColor(c[1], c[2], c[3], 0.25)
      rect(lx - 6, y + 3, 12, 12)
      love.graphics.setBlendMode("alpha")
      love.graphics.setColor(c[1], c[2], c[3], 1)
      rect(lx - 4, y + 5, 8, 8)
      love.graphics.setColor(1, 1, 1, 0.8)
      rect(lx - 3, y + 6, 3, 2)
    else
      love.graphics.setColor(c[1] * 0.22, c[2] * 0.22, c[3] * 0.22, 1)
      rect(lx - 4, y + 5, 8, 8)
      love.graphics.setColor(1, 1, 1, 0.1)
      rect(lx - 3, y + 6, 3, 2)
    end
  end
  PixelFont.outlinedCentered(label, cx, y + 22, col, 1)
  if heat.flag == "yellow" and phase == "racing" then drawFlag(cx + 40, y - 2, 16, 11, "yellow") end
  if phase == "finishing" or phase == "done" then drawFlag(cx + 40, y - 2, 18, 12, "chequer") end
end

-- Position cards in the top bar: helmet chip with the position, name, lap and cumulative points.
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
  for r, row in ipairs(rows) do
    local hr = heat.riders[row.i]
    local rr = heat.world.riders[row.i]
    local x = x0 + (r - 1) * cw
    Ui.panel(x, 2, cw - 3, ch, 0.78)
    Ui.chip(x + 2, 4, big and 14 or 12, ch - 4, hr.color, row.pos and tostring(row.pos) or "-", big and 2 or 1)
    local tx = x + (big and 20 or 17)
    local name = hr.name .. (hr.human and "*" or "")
    PixelFont.print(name, tx, 4, WHITE, 1, false)
    local info, icol
    if hr.excluded then info, icol = "EXCLUDED", RED
    elseif hr.finished then info, icol = "FINISHED", GREEN
    elseif rr.fall then info, icol = "DOWN", RED
    else info, icol = "LAP " .. min(heat.laps, Heat.lapOf(heat, row.i)) .. "/" .. heat.laps, DIM end
    if big then
      PixelFont.print(info, tx, 14, icol, 1, false)
      local pts = tostring(session.comp.points[row.i] or 0) .. "P"
      PixelFont.print(pts, x + cw - 6 - PixelFont.width(pts), 14, GOLD, 1, false)
      if hr.penalty > 0 then
        local pen = "+" .. hr.penalty .. "S"
        PixelFont.print(pen, x + cw - 6 - PixelFont.width(pen), 4, YELLOW, 1, false)
      end
    else
      PixelFont.print(info, tx, 12, icol, 1, false)
    end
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

-- Referee decisions: the newest one as a large banner, older ones as compact lines.
function RaceView.drawBanners(heat, cx, y)
  local shown = 0
  local now = heat.world.tick
  for k = #heat.decisions, 1, -1 do
    local d = heat.decisions[k]
    local age = (now - d.tick) / World.HZ
    if age < 4.5 and d.code ~= "CRASH" or (d.code == "CRASH" and age < 2.2) then
      local col = DECISION_COLORS[d.code] or WHITE
      local a = min(1, (4.5 - age) / 1.0)
      -- punchy entrance: the banner grows in over a quarter of a second
      local grow = min(1, age / 0.18)
      if shown == 0 then
        local title = d.title or d.code
        local w = max(150, PixelFont.width(title, 2) + 36)
        local h = d.detail and 36 or 22
        local bw = floor(w * (0.6 + 0.4 * grow))
        love.graphics.setColor(1, 1, 1, 1)
        Ui.banner(cx, y, bw, h, { col[1], col[2], col[3] }, a)
        if grow > 0.7 then
          PixelFont.outlinedCentered(title, cx, y + 4, { col[1], col[2], col[3], a }, 2)
          if d.detail then PixelFont.printCentered(d.detail, cx, y + 24, { 1, 1, 1, a }, 1) end
        end
      else
        PixelFont.outlinedCentered((d.title or d.code) .. (d.detail and (" - " .. d.detail) or ""), cx,
          y + 42 + (shown - 1) * 11, { col[1], col[2], col[3], a * 0.85 }, 1)
      end
      shown = shown + 1
      if shown >= 3 then break end
    end
  end
end

-- Everything that belongs on top of the stadium and the bikes.
function RaceView.drawOverlay(L, heat, alpha, opts)
  RaceView.drawTags(L, heat, alpha)
  local cx = L.w / 2
  local cy = L.oy -- world y = 0
  RaceView.drawSignals(heat, cx, cy - 46)
  local hint
  for slot, h in ipairs(heat.riders) do
    if h.human then hint = hint or startHint(heat, slot) end
  end
  if hint then
    local blink = (heat.phase ~= "racing") or (floor(love.timer.getTime() * 4) % 2 == 0)
    if blink then PixelFont.outlinedCentered(hint, cx, cy + 38, YELLOW, 1) end
  end
  RaceView.drawBanners(heat, cx, cy - 4)
  if opts and opts.banner then PixelFont.outlinedCentered(opts.banner, cx, cy + 62, WHITE, 2) end
end

local PROFILE_COLORS = {
  arcade = { 1, 0.55, 0.15, 1 },
  simulation = { 0.3, 0.85, 1, 1 },
}

-- Top and bottom bars: heat, race time, position cards, profile; controls hint below.
function RaceView.drawBars(L, session, opts)
  local heat = session.heat
  local big = L.w >= 640
  local pc = PROFILE_COLORS[session.profileId] or WHITE
  -- top bar
  love.graphics.setColor(0.03, 0.04, 0.09, 0.92)
  rect(0, 0, L.w, L.hudTop - 3)
  love.graphics.setColor(pc[1], pc[2], pc[3], 1)
  rect(0, L.hudTop - 4, L.w, 2)
  love.graphics.setColor(1, 1, 1, 0.08)
  rect(0, 0, L.w, 1)
  PixelFont.print("HEAT " .. session.heatNo .. "/" .. session.comp.heats, 6, 4, GOLD, 1, false)
  local clock = heat.raceStartTick and clockText(Heat.seconds(heat)) or "-:--.-"
  PixelFont.print(clock, 6, big and 15 or 13, WHITE, 1, false)
  RaceView.drawCards(L, session, heat)
  -- profile chip (right)
  local prof = session.profile.name or session.profileId:upper()
  local pw = PixelFont.width(prof) + 10
  love.graphics.setColor(pc[1], pc[2], pc[3], 1)
  rect(L.w - pw - 5, 4, pw, 11)
  PixelFont.print(prof, L.w - pw, 6, { 0.06, 0.06, 0.1, 1 }, 1, false)
  if heat.restarts > 0 then
    PixelFont.print("RESTART " .. heat.restarts .. "/" .. heat.rules.race.max_restarts, L.w - pw - 5 - (big and 4 or 0)
      - PixelFont.width("RESTART 0/0"), big and 18 or 13, YELLOW, 1, false)
  end
  -- bottom bar
  love.graphics.setColor(0.03, 0.04, 0.09, 0.92)
  rect(0, L.h - L.hudBottom + 3, L.w, L.hudBottom - 3)
  love.graphics.setColor(pc[1], pc[2], pc[3], 0.9)
  rect(0, L.h - L.hudBottom + 2, L.w, 1)
  local hint = opts and opts.hint or "<> STEER   A THROTTLE   B CLUTCH, THEN SLIDE"
  PixelFont.printCentered(hint, L.w / 2, L.h - L.hudBottom + 3 + floor((L.hudBottom - 10) / 2), DIM, 1, false)
end

return RaceView
