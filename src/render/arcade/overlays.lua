-- Overlays, notices, transitions and the DEMO marquee (G3 stream E). Drawn on top of whatever the integrator or
-- the screens drew: STILL THERE? countdown, CONTROLLER LOST (controller-only recovery text), focus lost, seat idle
-- warning, RECORDS NOT SAVED, the seat notices ("SEAT 2 JOINED"), chequer wipes and fades from m.transition.
local PixelFont = require("src.render.pixelfont")
local Bigfont = require("src.render.bigfont")
local Ui = require("src.render.ui")
local Tween = require("src.render.tween")
local Icons = require("src.render.icons")
local C = require("src.render.arcade.common")
local Pages = require("src.render.arcade.pages")

local Overlays = {}

local floor, sin = math.floor, math.sin
local GOLD, WHITE, DIM, INK = C.GOLD, C.WHITE, C.DIM, C.INK
local rect = Ui.rect

local ORANGE_RED = { 1, 0.45, 0.2, 1 }

-- Wrapped body lines inside a dialog; returns the y below the text.
local function lines(text, x, y, w, color, lh)
  local ls = Pages.wrapped(text, w, 1, 4)
  for i = 1, #ls do PixelFont.print(ls[i], x, y + (i - 1) * lh, color, 1, true) end
  return y + #ls * lh
end

local function centeredLines(text, cx, y, w, color, lh)
  local ls = Pages.wrapped(text, w, 1, 4)
  for i = 1, #ls do C.textCentered(ls[i], cx, y + (i - 1) * lh, color, 1, nil, true) end
  return y + #ls * lh
end

-- STILL THERE? ------------------------------------------------------------------------------------

local function stillThere(L, g, m, clock)
  local o = m.overlay
  C.dim(L, 0.55)
  local w, h = g.big and 380 or 300, g.big and 170 or 136
  local cx, cy = L.w / 2, L.h / 2
  local x, y = C.dialog(cx, cy, w, h, "STILL THERE?", ORANGE_RED, 1)
  local n = C.secs(o.remaining)
  local urgent = n <= 3
  local col = urgent and ((floor(clock * 4) % 2 == 0) and C.RED or WHITE) or GOLD
  local sc = g.big and 3 or 2
  local num = tostring(n)
  Bigfont.printCentered("numi", num, cx, y + (g.big and 40 or 34), col, { scale = sc })
  local by = y + (g.big and 40 or 34) + 11 * sc + 10
  local label = "PRESS ANY BUTTON TO STAY"
  local lw = PixelFont.width(label) + 20
  C.button(cx - lw / 2, by - 3, "A", 1)
  PixelFont.print(label, cx - lw / 2 + 20, by, WHITE, 1, true)
  local warn = m.cfg and m.cfg.menu and m.cfg.menu.warn or 10
  C.bar(x + 20, y + h - 18, w - 40, 6, o.remaining / warn, urgent and C.RED or GOLD, 1)
end

-- CONTROLLER LOST ---------------------------------------------------------------------------------

local function slotsText(slots)
  local parts = {}
  for i, s in ipairs(slots) do parts[i] = "P" .. s end
  if #parts <= 1 then return parts[1] or "" end
  return table.concat(parts, ", ", 1, #parts - 1) .. " AND " .. parts[#parts]
end

local function controllerLost(L, g, m, clock)
  local o = m.overlay
  C.dim(L, 0.62)
  local w, h = g.big and 460 or 372, g.big and 180 or 164
  local cx, cy = L.w / 2, L.h / 2
  local x, y = C.dialog(cx, cy, w, h, "CONTROLLER LOST", C.RED, 1)
  -- the seats that lost their pad, as chips
  local slots = o.slots or {}
  local chipW = 26
  local tot = #slots * (chipW + 6) - 6
  local chipsY = y + 32
  for i, slot in ipairs(slots) do
    Ui.chip(floor(cx - tot / 2) + (i - 1) * (chipW + 6), chipsY, chipW, 16, C.SLOT_COLOR[slot] or "white", "P" .. slot)
  end
  local ty = chipsY + 26
  local tw = w - 40
  local lh = g.big and 12 or 11
  ty = centeredLines("PLUG THE CONTROLLER BACK IN. THE RACE CONTINUES BY ITSELF.", cx, ty, tw, WHITE, lh)
  if o.canHandOver then
    ty = ty + 8
    local text = "OR: ANOTHER PLAYER HOLDS B FOR 3 SECONDS TO HAND " .. slotsText(slots) .. " TO THE AI."
    C.button(x + 14, ty - 1, "B", 1)
    lines(text, x + 36, ty, tw - 24, { 0.7, 0.9, 1, 1 }, lh)
  end
  local rem = C.secs(o.remaining)
  local label = (o.canHandOver and "THE AI TAKES OVER IN " or "BACK TO THE TITLE IN ") .. rem
  C.textCentered(label, cx, y + h - 32, (rem <= 5 and floor(clock * 4) % 2 == 0) and C.RED or GOLD, 1, nil, true)
  local lost = m.cfg and m.cfg.lost and m.cfg.lost.handover or 30
  C.bar(x + 20, y + h - 18, w - 40, 6, (o.remaining or 0) / lost, C.RED, 1)
end

-- FOCUS LOST --------------------------------------------------------------------------------------

local function focusLost(L, g, m, clock)
  local o = m.overlay
  C.dim(L, 0.66)
  local w, h = g.big and 400 or 330, g.big and 150 or 124
  local cx, cy = L.w / 2, L.h / 2
  local x, y = C.dialog(cx, cy, w, h, "PAUSED", C.CYAN, 1)
  local blink = floor(clock * 2.5) % 2 == 0
  local ty = y + (g.big and 34 or 30)
  local label = "PRESS A TO CONTINUE"
  local lw = PixelFont.width(label) + 20
  if blink then
    C.button(cx - lw / 2, ty - 3, "A", 1)
    PixelFont.print(label, cx - lw / 2 + 20, ty, WHITE, 1, true)
  end
  C.textCentered("THE WINDOW LOST FOCUS", cx, ty + 20, DIM, 1, nil, true)
  local rem = C.secs(o.remaining)
  C.textCentered("BACK TO THE TITLE IN " .. rem, cx, y + h - 32, GOLD, 1, nil, true)
  local abandon = m.cfg and m.cfg.focus and m.cfg.focus.abandon or 60
  C.bar(x + 20, y + h - 18, w - 40, 6, (o.remaining or 0) / abandon, GOLD, 1)
end

-- SEAT IDLE (not blocking: the race goes on behind it) --------------------------------------------

local function seatIdle(L, g, m, clock)
  local o = m.overlay
  local w, h = g.big and 400 or 330, g.big and 40 or 36
  local x = floor((L.w - w) / 2)
  local y = (L.hudTop or 30) + (g.big and 14 or 10)
  local pulse = 0.65 + 0.35 * sin(clock * 9)
  love.graphics.setColor(0, 0, 0, 0.5)
  rect(x + 2, y + 3, w, h)
  C.panel(x, y, w, h, 0.95, nil, { top = { 0.35, 0.16, 0.08 }, bot = { 0.14, 0.05, 0.03 },
    frame = { 1, 0.5 * pulse + 0.3, 0.2, 1 } })
  love.graphics.setColor(1, 0.5, 0.2, 1)
  rect(x, y, w, 2)
  Ui.chip(x + 8, y + floor((h - 16) / 2), 26, 16, C.SLOT_COLOR[o.slot] or "white", "P" .. tostring(o.slot))
  Icons.draw("warn", x + 42, y + floor((h - 12) / 2) - 1, 1)
  PixelFont.print("STILL THERE?", x + 62, y + 8, WHITE, 1, true)
  local n = C.secs(o.remaining)
  C.text("MOVE OR PRESS A BUTTON. THE AI TAKES OVER IN " .. n, x + 62, y + h - 14, { 1, 0.85, 0.6, 1 }, 1, w - 70, true)
end

-- RECORDS NOT SAVED -------------------------------------------------------------------------------

local function recordsUnsaved(L, g, clock)
  local text = "RECORDS NOT SAVED"
  local w = PixelFont.width(text) + 34
  local x, y = L.w - w - 10, g.big and 14 or 10
  local blink = 0.8 + 0.2 * sin(clock * 5)
  love.graphics.setColor(0, 0, 0, 0.85)
  Ui.slant(x - 1, y - 1, w + 2, 17, 4)
  love.graphics.setColor(0.75 * blink, 0.12, 0.1, 1)
  Ui.slant(x, y, w, 15, 4)
  Icons.draw("warn", x + 6, y - 2, 1)
  PixelFont.print(text, x + 26, y + 4, WHITE, 1, false)
end

function Overlays.draw(L, g, m, _env, clock)
  local o = m.overlay
  if not o then return end
  local k = o.kind
  if k == "still_there" then stillThere(L, g, m, clock)
  elseif k == "controller_lost" then controllerLost(L, g, m, clock)
  elseif k == "focus" then focusLost(L, g, m, clock)
  elseif k == "seat_idle" then seatIdle(L, g, m, clock)
  elseif k == "records_unsaved" then recordsUnsaved(L, g, clock) end
end

-- Notice ------------------------------------------------------------------------------------------

local function noticeColour(text)
  if text:find("JOINED", 1, true) then return C.GREEN end
  if text:find("LEFT", 1, true) or text:find("AI", 1, true) or text:find("LOST", 1, true) then return ORANGE_RED end
  return GOLD
end

function Overlays.notice(L, g, m, _env, _clock)
  local n = m.notice
  if not n or not n.text then return end
  local life = m.cfg and m.cfg.ui and m.cfg.ui.notice or 2.5
  local age = n.t or 0
  if age >= life then return end
  local grow, a = Tween.envelope(age, life, 0.18, 0.4)
  if a <= 0 then return end
  local text = n.text
  local w = PixelFont.width(text, g.big and 2 or 1) + 44
  local h = g.big and 26 or 20
  local x = floor((L.w - w) / 2)
  local base = (m.state == "race") and ((L.hudTop or 30) + 8) or (g.hdr + 12)
  local y = base - floor((1 - Tween.outCubic(grow)) * 30)
  local col = noticeColour(text)
  love.graphics.setColor(0, 0, 0, 0.8 * a)
  Ui.slant(x - 1, y - 1, w + 2, h + 2, 6)
  C.gradient(x, y, w, h, { 0.2, 0.26, 0.5 }, { 0.05, 0.07, 0.18 }, a)
  love.graphics.setColor(col[1], col[2], col[3], a)
  rect(x + 3, y, w - 3, 2)
  rect(x, y + h - 2, w, 2)
  PixelFont.print(text, x + 22, y + floor((h - 7 * (g.big and 2 or 1)) / 2), { 1, 1, 1, a }, g.big and 2 or 1, true)
  Ui.chevrons(x + 6, y + floor((h - 9) / 2), 9, 2, { col[1], col[2], col[3], a }, 1)
end

-- Transitions -------------------------------------------------------------------------------------

local CELL = 32

function Overlays.transition(L, _g, m, _env, _clock)
  local tr = m.transition
  if not tr then return end
  local p = Tween.clamp01(tr.t or 0)
  if p >= 1 then return end
  if tr.kind == "fade" then
    love.graphics.setColor(0.01, 0.02, 0.06, (1 - p) * (1 - p))
    love.graphics.rectangle("fill", 0, 0, L.w, L.h)
    return
  end
  -- chequer wipe: a diagonal wave of cells that shrink away to show the new screen
  local cols, rows = floor(L.w / CELL) + 1, floor(L.h / CELL) + 1
  local span = cols * 0.6 + rows * 0.4
  for cy = 0, rows - 1 do
    for cx = 0, cols - 1 do
      local th = (cx * 0.6 + cy * 0.4) / span
      local s = Tween.clamp01((p - th * 0.55) / 0.45)
      if s < 1 then
        local size = floor(CELL * (1 - s) + 0.5)
        if size > 0 then
          local dark = (cx + cy) % 2 == 0
          if dark then love.graphics.setColor(0.04, 0.06, 0.14, 1) else love.graphics.setColor(0.93, 0.94, 0.97, 1) end
          local off = floor((CELL - size) / 2)
          love.graphics.rectangle("fill", cx * CELL + off, cy * CELL + off, size, size)
        end
      end
    end
  end
end

-- DEMO marquee ------------------------------------------------------------------------------------

function Overlays.demo(L, _g, _m, _env, clock)
  local bh = (L.hudBottom or 22) + 6
  local y = L.h - bh
  C.gradient(0, y, L.w, bh, { 0.1, 0.13, 0.26 }, { 0.02, 0.03, 0.07 }, 0.97)
  love.graphics.setColor(GOLD[1], GOLD[2], GOLD[3], 1)
  rect(0, y, L.w, 2)
  C.chequer(0, y + 2, L.w, clock * 10, 0.9, 1)
  local ty = y + 4 + floor((bh - 4 - 7) / 2)
  -- DEMO badge (left)
  local on = floor(clock * 1.5) % 2 == 0
  Ui.badge(8, ty - 2, "DEMO", on and GOLD or { 0.8, 0.6, 0.1, 1 }, INK, 11)
  -- centre: PRESS A TO PLAY in big type
  local blink = (clock * 1.8) % 1 < 0.7
  if blink then
    local label = "PRESS A TO PLAY"
    local lw = Bigfont.width("caps", label, 1)
    local total = lw + 22
    local x = floor(L.w / 2 - total / 2)
    local by = y + 4 + floor((bh - 4 - 14) / 2)
    C.button(x, by, "A", 1)
    Bigfont.print("caps", label, x + 22, by, WHITE, { shadow = true })
    Ui.chevrons(x - 24, by + 1, 11, 2, C.YELLOW, -1)
    Ui.chevrons(x + total + 12, by + 1, 11, 2, C.YELLOW, 1)
  end
  -- right: players
  C.textRight("1 TO 4 PLAYERS", L.w - 8, ty, DIM, 1, true)
end

return Overlays
