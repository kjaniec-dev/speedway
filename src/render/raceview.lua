-- Race presentation (temporary G1 visuals; the real art arrives in G2): start tape and
-- gates, rider tags, start lights / flags, live leaderboard in the infield, referee
-- banners and the pre-start instructions. LÖVE-dependent.
local Layout = require("src.render.layout")
local PixelFont = require("src.render.pixelfont")
local Bikes = require("src.render.bikes")
local Track = require("src.sim.track")
local World = require("src.sim.world")
local Heat = require("src.sim.heat")

local RaceView = {}

local WHITE = { 1, 1, 1, 1 }
local DIM = { 0.72, 0.74, 0.8, 1 }
local YELLOW = { 1, 0.85, 0.25, 1 }
local RED = { 1, 0.3, 0.25, 1 }
local GREEN = { 0.35, 1, 0.45, 1 }
local CYAN = { 0.45, 0.9, 1, 1 }

local DECISION_COLORS = {
  FALSE_START = RED, TAPE_CONTACT = RED, EXCLUDED = RED, WRONG_WAY = RED, CUTTING = YELLOW,
  WARNING = YELLOW, TIME_PENALTY = YELLOW, CRASH = { 1, 0.6, 0.2, 1 }, RACE_STOPPED = RED,
  RESTART = CYAN, RACING_INCIDENT = DIM, REPOSITION = CYAN,
}

local function fmtTime(t)
  if not t then return "--.--" end
  return string.format("%.2f", t)
end

local function helmetColor(name)
  return Bikes.HELMETS[name] or WHITE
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

-- Tape: a taut line across the track at the start line that lifts away to the outside.
function RaceView.drawTape(L, heat)
  local t = heat.tape
  local sx1, sy1, sx2, sy2 = startLine(heat, L)
  local progress = 0
  if t.state == "rising" then progress = math.min(1, t.t / heat.rules.start.tape_rise) end
  if t.state == "up" then return end
  -- the tape retracts from the inside towards the outer fence
  local ax, ay = sx1 + (sx2 - sx1) * progress, sy1 + (sy2 - sy1) * progress
  love.graphics.setLineWidth(2)
  love.graphics.setColor(1, 0.78, 0.15, 0.95)
  love.graphics.line(ax, ay, sx2, sy2)
  love.graphics.setColor(0.25, 0.2, 0.05, 0.8)
  love.graphics.setLineWidth(1)
  love.graphics.line(ax, ay + 2, sx2, sy2 + 2)
  -- tape posts
  love.graphics.setColor(0.9, 0.9, 0.9, 1)
  love.graphics.rectangle("fill", sx2 - 1, sy2 - 2, 3, 5)
  love.graphics.rectangle("fill", sx1 - 1, sy1 - 2, 3, 5)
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
    PixelFont.printCentered(tostring(g), sx, sy + 14, DIM, 1, false)
  end
end

-- Small tag above each rider: helmet colour + slot number (+ underline for humans).
function RaceView.drawTags(L, heat, alpha)
  for i, hr in ipairs(heat.riders) do
    local rr = heat.world.riders[i]
    if not rr.out then
      local x, y = Bikes.pose(rr.bike, alpha)
      local sx, sy = Layout.toScreen(L, x, y)
      local c = helmetColor(hr.color)
      local pos = Heat.positionOf(heat, i)
      local label = (hr.finished and "F" or "") .. tostring(pos or "-")
      local tx, ty = math.floor(sx - 6), math.floor(sy - 22)
      love.graphics.setColor(0, 0, 0, 0.6)
      love.graphics.rectangle("fill", tx - 1, ty - 1, 13, 10)
      love.graphics.setColor(c)
      love.graphics.rectangle("fill", tx, ty, 11, 8)
      local dark = (hr.color == "white" or hr.color == "yellow")
      PixelFont.print(label, tx + 2, ty + 1, dark and { 0.1, 0.1, 0.1, 1 } or WHITE, 1, false)
      if hr.human then
        love.graphics.setColor(WHITE)
        love.graphics.rectangle("fill", tx, ty + 9, 11, 1)
      end
      if rr.fall then
        PixelFont.printCentered("!", sx, sy - 34, RED, 2)
      end
    end
  end
end

-- Start lights and flag, centred near the top of the infield.
function RaceView.drawSignals(heat, cx, y)
  local phase = heat.phase
  local on = { false, false, false } -- red, yellow, green lamps
  local label = ""
  local col = DIM
  if phase == "grid" then label, col = "GRID", DIM
  elseif phase == "ready" then on[1], label, col = true, "READY", RED
  elseif phase == "tape" then on[1], label, col = true, "READY", RED
  elseif phase == "racing" then
    if heat.flag == "green" then on[3], label, col = true, "GO", GREEN
    elseif heat.flag == "yellow" then on[2], label, col = true, "LAST LAP", YELLOW end
  elseif phase == "finishing" then label, col = "CHEQUERED FLAG", WHITE
  elseif phase == "stopped" then on[1], label, col = true, "RACE STOPPED", RED
  elseif phase == "done" then label, col = "FINISHED", WHITE end
  local lamps = { { 1, 0.15, 0.12 }, { 1, 0.8, 0.1 }, { 0.2, 1, 0.3 } }
  for k = 1, 3 do
    local c = lamps[k]
    love.graphics.setColor(0, 0, 0, 0.7)
    love.graphics.circle("fill", cx - 14 + (k - 1) * 14, y + 5, 6)
    local lit = on[k] and 1 or 0.22
    love.graphics.setColor(c[1] * lit, c[2] * lit, c[3] * lit, 1)
    love.graphics.circle("fill", cx - 14 + (k - 1) * 14, y + 5, 4.5)
  end
  if phase == "finishing" or phase == "done" then
    for k = 0, 5 do -- chequered strip
      for r = 0, 1 do
        local v = ((k + r) % 2 == 0) and 1 or 0.1
        love.graphics.setColor(v, v, v, 1)
        love.graphics.rectangle("fill", cx + 30 + k * 4, y + 1 + r * 4, 4, 4)
      end
    end
  end
  PixelFont.printCentered(label, cx, y + 14, col, 1)
end

-- Live leaderboard (and results order after the finish) in the infield.
function RaceView.drawBoard(heat, cx, y)
  local order = Heat.order(heat)
  local rows = {}
  for pos, i in ipairs(order) do rows[#rows + 1] = { pos = pos, i = i } end
  for i, hr in ipairs(heat.riders) do
    if hr.excluded then rows[#rows + 1] = { pos = nil, i = i } end
  end
  local lead = order[1] and heat.world.riders[order[1]].dist or 0
  local x0 = cx - 100
  for r, row in ipairs(rows) do
    local hr = heat.riders[row.i]
    local rr = heat.world.riders[row.i]
    local yy = y + (r - 1) * 11
    local c = helmetColor(hr.color)
    love.graphics.setColor(0, 0, 0, 0.5)
    love.graphics.rectangle("fill", x0 - 3, yy - 1, 206, 10)
    love.graphics.setColor(c)
    love.graphics.rectangle("fill", x0, yy, 8, 8)
    PixelFont.print(row.pos and tostring(row.pos) or "-", x0 + 12, yy, WHITE, 1, false)
    local name = hr.name
    PixelFont.print(name .. (hr.human and "*" or ""), x0 + 24, yy, WHITE, 1, false)
    local info
    local icol = DIM
    if hr.excluded then info, icol = "EXCLUDED", RED
    elseif hr.finished then info, icol = "FIN " .. fmtTime(hr.finishTime), GREEN
    elseif rr.fall then info, icol = "DOWN", RED
    else
      local gap = lead - rr.dist
      info = "L" .. Heat.lapOf(heat, row.i) .. "/" .. heat.laps
      if row.pos and row.pos > 1 then info = info .. string.format(" -%.1fM", gap) end
    end
    PixelFont.print(info, x0 + 84, yy, icol, 1, false)
    if hr.penalty > 0 then PixelFont.print("+" .. hr.penalty .. "S", x0 + 176, yy, YELLOW, 1, false) end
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

function RaceView.drawBanners(L, heat, y)
  -- newest decisions of the last few seconds, on a dark strip so the text stays readable
  local shown = 0
  local now = heat.world.tick
  local newest = heat.decisions[#heat.decisions]
  if newest then
    local age0 = (now - newest.tick) / World.HZ
    if age0 < 4.5 then
      love.graphics.setColor(0, 0, 0, 0.55 * math.min(1, (4.5 - age0)))
      love.graphics.rectangle("fill", L.w / 2 - 190, y - 3, 380, 54)
    end
  end
  for k = #heat.decisions, 1, -1 do
    local d = heat.decisions[k]
    local age = (now - d.tick) / World.HZ
    if age < 4.5 and d.code ~= "CRASH" or (d.code == "CRASH" and age < 2.2) then
      local col = DECISION_COLORS[d.code] or WHITE
      local a = math.min(1, (4.5 - age) / 1.0)
      local c = { col[1], col[2], col[3], a }
      if shown == 0 then
        PixelFont.printCentered(d.title or d.code, L.w / 2, y, c, 2)
        if d.detail then PixelFont.printCentered(d.detail, L.w / 2, y + 17, { 1, 1, 1, a }, 1) end
      else
        PixelFont.printCentered((d.title or d.code) .. (d.detail and (" - " .. d.detail) or ""), L.w / 2,
          y + 31 + (shown - 1) * 10, { c[1], c[2], c[3], a * 0.8 }, 1)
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
  RaceView.drawSignals(heat, cx, cy - 56)
  RaceView.drawBoard(heat, cx, cy - 30)
  local hint
  for slot, h in ipairs(heat.riders) do
    if h.human then hint = hint or startHint(heat, slot) end
  end
  if hint then PixelFont.printCentered(hint, cx, cy + 46, YELLOW, 1) end
  RaceView.drawBanners(L, heat, L.hudTop + 6)
  if opts and opts.banner then PixelFont.printCentered(opts.banner, cx, cy + 62, WHITE, 2) end
end

local PROFILE_COLORS = {
  arcade = { 1, 0.55, 0.15, 1 },
  simulation = { 0.3, 0.85, 1, 1 },
}

-- Top and bottom bars: heat, profile, race time, restarts, lap counts, controls.
function RaceView.drawBars(L, session, opts)
  local heat = session.heat
  love.graphics.setColor(0, 0, 0, 0.55)
  love.graphics.rectangle("fill", 0, 0, L.w, L.hudTop - 4)
  love.graphics.rectangle("fill", 0, L.h - L.hudBottom + 3, L.w, L.hudBottom - 3)
  local pc = PROFILE_COLORS[session.profileId] or WHITE
  love.graphics.setColor(pc)
  love.graphics.rectangle("fill", 0, L.hudTop - 5, L.w, 1)
  local y = 4
  PixelFont.print("HEAT " .. session.heatNo .. "/" .. session.comp.heats, 6, y, WHITE)
  PixelFont.print(string.format("TIME %s", heat.raceStartTick and string.format("%.1f", Heat.seconds(heat)) or "--"),
    6, y + 10, DIM)
  PixelFont.print("RESTARTS " .. heat.restarts .. "/" .. heat.rules.race.max_restarts, 120, y, DIM)
  local prof = session.profile.name or session.profileId:upper()
  PixelFont.print(prof, L.w - PixelFont.width(prof) - 6, y, pc)
  -- lap counters of the humans (individual laps)
  local x = 120
  for slot, hr in ipairs(heat.riders) do
    if hr.human then
      local txt = string.format("P%d LAP %d/%d", slot, Heat.lapOf(heat, slot), heat.laps)
      love.graphics.setColor(helmetColor(hr.color))
      love.graphics.rectangle("fill", x, y + 10, 6, 7)
      PixelFont.print(txt, x + 9, y + 10, WHITE)
      x = x + PixelFont.width(txt) + 22
    end
  end
  local hint = opts and opts.hint or "<> STEER   A THROTTLE   B CLUTCH, THEN SLIDE"
  PixelFont.printCentered(hint, L.w / 2, L.h - L.hudBottom + 3 + math.floor((L.hudBottom - 10) / 2), DIM)
end

return RaceView
