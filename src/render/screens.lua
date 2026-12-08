-- Plain-text screens between heats (temporary G1 presentation; real menus arrive in G3):
-- heat result, cumulative standings, final standings. LÖVE-dependent.
local PixelFont = require("src.render.pixelfont")
local Bikes = require("src.render.bikes")
local Competition = require("src.comp.competition")

local Screens = {}

local WHITE = { 1, 1, 1, 1 }
local DIM = { 0.7, 0.72, 0.78, 1 }
local YELLOW = { 1, 0.85, 0.25, 1 }
local RED = { 1, 0.3, 0.25, 1 }
local GREEN = { 0.35, 1, 0.45, 1 }
local GOLD = { 1, 0.82, 0.2, 1 }

local function panel(L, title, sub)
  love.graphics.setColor(0.04, 0.05, 0.08, 0.97)
  love.graphics.rectangle("fill", 0, 0, L.w, L.h)
  love.graphics.setColor(1, 1, 1, 0.12)
  love.graphics.rectangle("fill", 0, 28, L.w, 1)
  PixelFont.printCentered(title, L.w / 2, 8, GOLD, 2)
  if sub then PixelFont.printCentered(sub, L.w / 2, 34, DIM, 1) end
end

local function dot(color, x, y)
  love.graphics.setColor(Bikes.HELMETS[color] or WHITE)
  love.graphics.rectangle("fill", x, y, 8, 8)
end

local function fmt(t) return t and string.format("%.2f", t) or "--" end

local function prompt(L, text, human)
  local blink = (math.floor(love.timer.getTime() * 2) % 2 == 0)
  if blink then
    PixelFont.printCentered(text or (human and "PRESS A TO CONTINUE" or "..."), L.w / 2, L.h - 22, YELLOW, 1)
  end
end

local OUTCOME_TEXT = {
  finished = nil,
  classified = "HEAT CLASSIFIED",
  void = "HEAT VOID - NO POINTS",
}

-- Heat result: position, rider, time, penalty, laps, points.
function Screens.heatResult(L, session, anyHuman)
  local r = session.result
  panel(L, "HEAT " .. session.heatNo .. " RESULT", session.profile.name .. " - " .. session.comp.heats .. " HEATS")
  local y = 56
  local note = OUTCOME_TEXT[r.outcome]
  if note then
    PixelFont.printCentered(note .. (r.reason and (" (" .. r.reason:upper() .. ")") or ""), L.w / 2, y, RED, 1)
    y = y + 14
  end
  PixelFont.print("POS  RIDER", 60, y, DIM)
  PixelFont.print("TIME", 270, y, DIM)
  PixelFont.print("PEN", 340, y, DIM)
  PixelFont.print("LAPS", 390, y, DIM)
  PixelFont.print("PTS", 450, y, DIM)
  y = y + 14
  for _, e in ipairs(r.entries) do
    local who = e.name .. (e.human and "*" or "")
    dot(e.color, 86, y)
    PixelFont.print(e.position and tostring(e.position) or "-", 64, y, WHITE)
    PixelFont.print(who, 100, y, e.excluded and RED or WHITE)
    if e.excluded then
      PixelFont.print("EXCLUDED", 270, y, RED)
    elseif e.finished then
      PixelFont.print(fmt(e.total), 270, y, GREEN)
    else
      PixelFont.print("DNF", 270, y, DIM)
    end
    if e.penalty > 0 then PixelFont.print("+" .. e.penalty .. "S", 340, y, YELLOW) end
    PixelFont.print(e.laps .. "/" .. r.laps, 390, y, DIM)
    PixelFont.print("+" .. e.points, 450, y, e.points > 0 and GOLD or DIM)
    y = y + 16
  end
  y = y + 6
  PixelFont.print("REFEREE", 60, y, DIM)
  y = y + 12
  local shown = 0
  for k = #r.decisions, 1, -1 do
    local d = r.decisions[k]
    if d.code ~= "CRASH" and d.code ~= "RESTART" and d.code ~= "RACING_INCIDENT" and shown < 6 then
      PixelFont.print((d.title or d.code) .. (d.detail and (" - " .. d.detail) or ""), 60, y, YELLOW, 1)
      y = y + 10
      shown = shown + 1
    end
  end
  if shown == 0 then PixelFont.print("NO PENALTIES", 60, y, DIM) end
  if r.restarts > 0 then PixelFont.print("RESTARTS: " .. r.restarts, 60, y + 14, DIM) end
  prompt(L, nil, anyHuman)
end

-- Cumulative standings after a heat (and the final table).
function Screens.standings(L, session, final, anyHuman)
  local c = session.comp
  local rows = Competition.standings(c)
  local title = final and "FINAL STANDINGS" or ("STANDINGS AFTER HEAT " .. c.played .. "/" .. c.heats)
  panel(L, title, session.profile.name)
  local y = 58
  if final then
    local w = Competition.winners(c)
    local names = {}
    for _, r in ipairs(w) do names[#names + 1] = r.name end
    PixelFont.printCentered((#w > 1 and "SHARED WIN: " or "WINNER: ") .. table.concat(names, " / "),
      L.w / 2, y, GOLD, 2)
    y = y + 28
  end
  PixelFont.print("POS", 70, y, DIM)
  PixelFont.print("RIDER", 110, y, DIM)
  PixelFont.print("PTS", 290, y, DIM)
  PixelFont.print("WINS", 340, y, DIM)
  -- points per heat
  local hx = 400
  local maxShow = math.min(c.played, 8)
  for h = c.played - maxShow + 1, c.played do
    PixelFont.print("H" .. h, hx, y, DIM)
    hx = hx + 26
  end
  y = y + 14
  for _, r in ipairs(rows) do
    local pos = (r.tied and "=" or "") .. r.position
    PixelFont.print(pos, 70, y, r.position == 1 and GOLD or WHITE)
    dot(r.color, 94, y)
    PixelFont.print(r.name .. (r.human and "*" or ""), 110, y, WHITE)
    PixelFont.print(tostring(r.points), 290, y, GOLD)
    PixelFont.print(tostring(r.wins), 345, y, DIM)
    local hx2 = 400
    for h = c.played - maxShow + 1, c.played do
      local g = c.results[h].gained[r.slot]
      PixelFont.print("+" .. g, hx2, y, g > 0 and WHITE or DIM)
      hx2 = hx2 + 26
    end
    y = y + 18
  end
  y = y + 10
  if c.tieBreak then
    PixelFont.print("TIE-BREAK: MOST WINS, THEN BEST PLACES", 70, y, DIM)
  else
    PixelFont.print("EQUAL POINTS SHARE A POSITION (=)", 70, y, DIM)
  end
  if not final then
    local nxt = c.played + 1
    local spec = Competition.nextHeat(c)
    if spec then
      PixelFont.print("NEXT: HEAT " .. nxt .. " - GATES", 70, y + 16, DIM)
      local gx = 70
      for _, rd in ipairs(spec.riders) do
        dot(rd.color, gx, y + 30)
        PixelFont.print(tostring(rd.gate), gx + 11, y + 30, WHITE)
        gx = gx + 34
      end
    end
  end
  prompt(L, final and "PRESS A FOR A NEW COMPETITION   ESC QUITS" or nil, anyHuman)
end

return Screens
