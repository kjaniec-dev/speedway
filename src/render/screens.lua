-- Result screens in the SPEEDWAY '96 arcade presentation: heat result, cumulative standings and the
-- final (podium, winner banner, trophy, confetti). Animated reveals run on the screen time passed in
-- by the game (never the simulation RNG) and finish in about 1.5 s; the screens advance on the same
-- button presses as before (see game.lua), nothing here waits. LÖVE-dependent.
local PixelFont = require("src.render.pixelfont")
local Bigfont = require("src.render.bigfont")
local Icons = require("src.render.icons")
local Bikes = require("src.render.bikes")
local Ui = require("src.render.ui")
local Tween = require("src.render.tween")
local Format = require("src.render.format")
local Present = require("src.render.present")

local Screens = {}

local floor, min, max, sin = math.floor, math.min, math.max, math.sin
local WHITE, DIM, YELLOW, RED, GREEN, GOLD, INK, CYAN = Ui.WHITE, Ui.DIM, Ui.YELLOW, Ui.RED, Ui.GREEN, Ui.GOLD, Ui.INK,
  Ui.CYAN
local rect = Ui.rect

-- Seconds before the prompt lights up: mirrors the input gate in game.lua (MIN_SCREEN_TIME).
Screens.PROMPT_AT = 0.9

local PROFILE_COLORS = {
  arcade = { 1, 0.55, 0.15, 1 },
  simulation = { 0.3, 0.85, 1, 1 },
}

-- Rank plate colours: gold, silver, bronze, the rest.
local RANK = { { 1, 0.84, 0.22 }, { 0.82, 0.86, 0.94 }, { 0.86, 0.55, 0.28 }, { 0.4, 0.46, 0.6 } }

local function helmet(name) return Bikes.HELMETS[name] or WHITE end

local function geom(L)
  if L.w >= 640 then
    return { big = true, m = 24, hdr = 48, ftr = 26, rowH = 58, pitch = 64, ns = 2, hs = 2, rank = 30,
      titleScale = 2 }
  end
  return { big = false, m = 12, hdr = 38, ftr = 20, rowH = 36, pitch = 41, ns = 1, hs = 1, rank = 22,
    titleScale = 1 }
end

-- Frame: backdrop, header with logo and sliding title, footer prompt ----------------------------------------

local function header(L, g, t, title, sub, accent, session)
  Ui.backdrop(L, 1)
  Ui.gradient(0, 0, L.w, g.hdr, { 0.16, 0.21, 0.42 }, { 0.04, 0.06, 0.14 }, 1)
  love.graphics.setColor(accent[1], accent[2], accent[3], 1)
  rect(0, g.hdr, L.w, 3)
  -- sliding chequer strip
  local ph = floor(love.timer.getTime() * 10)
  for k = 0, floor(L.w / 4) do
    local on = (k + ph) % 2 == 0
    love.graphics.setColor(on and 0.95 or 0.05, on and 0.95 or 0.06, on and 0.98 or 0.12, 0.9)
    rect(k * 4, g.hdr + 3, 4, 2)
  end
  Ui.logo(10, floor((g.hdr - 16) / 2) + 1)
  -- profile chip, right
  local prof = session.profile.name or session.profileId:upper()
  local pw = PixelFont.width(prof) + 12
  local pc = PROFILE_COLORS[session.profileId] or WHITE
  love.graphics.setColor(0, 0, 0, 0.8)
  Ui.slant(L.w - pw - 11, 7, pw + 2, 13, 3)
  love.graphics.setColor(pc[1], pc[2], pc[3], 1)
  Ui.slant(L.w - pw - 10, 8, pw, 11, 3)
  PixelFont.print(prof, L.w - pw - 4, 10, INK, 1, false)
  -- title: slides in from the right
  local e = Tween.outCubic(Tween.progress(t, 0, 0.35))
  local sc = g.titleScale
  while sc > 1 and Bigfont.width("capsi", title, sc) > L.w - 2 * 150 do sc = sc - 1 end
  local tw = Bigfont.width("capsi", title, sc)
  local th = 14 * sc
  local ty = g.big and 5 or 4
  local tx = floor(L.w / 2 - tw / 2 + (1 - e) * 120)
  Bigfont.print("capsi", title, tx, ty, GOLD, { scale = sc })
  if sub then
    PixelFont.printCentered(sub, L.w / 2 + (1 - e) * 120, ty + th + (g.big and 3 or 4), { 0.8, 0.85, 1, e }, 1, true)
  end
end

local function footer(L, g, t, text, interactive)
  local y = L.h - g.ftr
  Ui.gradient(0, y, L.w, g.ftr, { 0.1, 0.13, 0.26 }, { 0.03, 0.04, 0.1 }, 1)
  love.graphics.setColor(1, 1, 1, 0.15)
  rect(0, y, L.w, 1)
  if t < Screens.PROMPT_AT then return end
  local on = floor(love.timer.getTime() * 2.5) % 2 == 0
  if not on then return end
  local col = interactive and YELLOW or DIM
  local w = PixelFont.width(text)
  local ty = y + floor((g.ftr - 7) / 2)
  PixelFont.print(text, floor(L.w / 2 - w / 2), ty, col, 1, true)
  if interactive then
    Ui.chevrons(floor(L.w / 2 - w / 2 - 26), ty - 2, 11, 3, YELLOW, -1)
    Ui.chevrons(floor(L.w / 2 + w / 2 + 12), ty - 2, 11, 3, YELLOW, 1)
  end
end

-- Pieces --------------------------------------------------------------------------------------------------------

-- Rank plate: position in big italic numerals on a gold/silver/bronze plate.
local function rankPlate(x, y, w, h, pos, g, text)
  local c = RANK[min(4, pos or 4)]
  if not pos then c = { 0.5, 0.2, 0.2 } end
  love.graphics.setColor(0, 0, 0, 0.8)
  rect(x - 1, y - 1, w + 2, h + 2)
  Ui.gradient(x, y, w, h, { min(1, c[1] + 0.15), min(1, c[2] + 0.15), min(1, c[3] + 0.15) },
    { c[1] * 0.65, c[2] * 0.65, c[3] * 0.65 }, 1)
  love.graphics.setColor(1, 1, 1, 0.45)
  rect(x, y, w, 1)
  text = text or tostring(pos or "-")
  local light = pos and pos <= 3
  local ns = g.ns
  while ns > 1 and Bigfont.width("numi", text, ns) > w - 4 do ns = ns - 1 end
  local tw = Bigfont.width("numi", text, ns)
  local th = 11 * ns
  Bigfont.print("numi", text, x + floor((w - tw) / 2), y + floor((h - th) / 2),
    light and { 0.08, 0.09, 0.18, 1 } or WHITE, { outline = false, shadow = not light, scale = ns })
end

-- Dark plate for a screen row (slanted left edge feel is carried by the accent strip).
local function rowPlate(x, y, w, h, kind)
  local top, bot, frame = Ui.NAVY_HI, Ui.NAVY_LO, { 0.35, 0.4, 0.58, 0.8 }
  if kind == "winner" then
    top, bot, frame = { 0.55, 0.42, 0.06 }, { 0.2, 0.14, 0.02 }, GOLD
  elseif kind == "human" then
    top, bot, frame = { 0.22, 0.25, 0.48 }, { 0.06, 0.08, 0.2 }, { 1, 0.82, 0.2, 0.9 }
  elseif kind == "out" then
    top, bot, frame = { 0.28, 0.1, 0.12 }, { 0.1, 0.03, 0.05 }, { 0.8, 0.25, 0.25, 0.7 }
  end
  Ui.panel(x, y, w, h, 0.95, nil, { top = top, bot = bot, frame = frame })
end

local function hand(x, y, text, color, scale)
  PixelFont.print(text, x, y, color, scale or 1, true)
end

-- Label for a rider on a screen: gold P1/YOU for humans, the name for the AI.
local function riderLabel(row, humans)
  if row.human then return Present.humanLabel(row.slot, humans) end
  return row.name
end

local function humanCount(rows)
  local n = 0
  for _, r in ipairs(rows) do if r.human then n = n + 1 end end
  return n
end

-- Heat result -----------------------------------------------------------------------------------------------------

local OUTCOME_TEXT = {
  classified = "HEAT CLASSIFIED",
  void = "HEAT VOID - NO POINTS",
}

local REASONS = {
  EXCLUDED = "DANGEROUS RIDING", FALSE_START = "FALSE START", TAPE_CONTACT = "TAPE CONTACT",
  CUTTING = "CORNER CUT", WRONG_WAY = "WRONG WAY",
}

local function resultRow(L, g, row, y, x, w, slide, t, humans, revealAt, laps)
  if slide <= 0 then return end
  local h = g.rowH
  local dx = floor((1 - slide) * (L.w - x))
  x = x + dx
  local kind = row.winner and "winner" or (row.status == "excluded" and "out") or (row.human and "human") or nil
  rowPlate(x, y, w, h, kind)
  -- winner shimmer sweeping over the plate once the reveal is done
  if row.winner and t > revealAt + 0.2 then
    local sw = floor(((t - revealAt - 0.2) * 260) % (w + 80)) - 40
    love.graphics.setColor(1, 1, 1, 0.16)
    Ui.slant(x + max(0, sw), y + 1, min(20, max(0, w - sw)), h - 2, 8)
  end
  local pad = g.big and 4 or 3
  rankPlate(x + pad, y + pad, g.rank, h - 2 * pad, row.pos, g, row.pos and tostring(row.pos) or "-")
  local hx = x + pad + g.rank + (g.big and 12 or 7)
  local hh = 11 * g.hs
  Icons.helmet(hx, y + floor((h - hh) / 2), helmet(row.color), g.hs)
  local nx = hx + 13 * g.hs + (g.big and 10 or 6)
  local name = riderLabel(row, humans)
  local nameCol = row.human and GOLD or (row.status == "excluded" and { 1, 0.55, 0.5, 1 } or WHITE)
  Bigfont.print("caps", name:sub(1, 8), nx, y + (g.big and 8 or 4), nameCol, { shadow = true })
  hand(nx, y + h - (g.big and 16 or 12), "GATE " .. row.gate, DIM)
  if row.winner then
    local bx = nx + Bigfont.width("caps", name:sub(1, 8)) + 8
    if floor(t * 4) % 2 == 0 or t < revealAt then
      Icons.draw("star", bx, y + (g.big and 8 or 4), 1)
    end
  end
  -- time block
  local tx = x + (g.big and 190 or 140)
  local numY = y + (g.big and 6 or 4)
  if row.status == "finished" then
    local total = Format.time(row.total)
    Bigfont.print("numi", total, tx, numY, row.winner and GOLD or WHITE,
      { outline = false, shadow = true, scale = g.ns })
    local sub, subCol
    if row.penalty > 0 then
      sub, subCol = Format.time(row.raw) .. " +" .. row.penalty .. "S", YELLOW
    elseif row.gap then
      sub, subCol = Format.gap(row.total, row.total - row.gap), DIM
    else
      sub, subCol = "WINNER TIME", { 1, 0.9, 0.5, 1 }
    end
    hand(tx, y + h - (g.big and 16 or 12), sub, subCol)
  elseif row.status == "dnf" then
    Bigfont.print("caps", "DNF", tx, numY, DIM, { shadow = true })
    hand(tx, y + h - (g.big and 16 or 12), "DID NOT FINISH", DIM)
  else
    Bigfont.print("caps", "EXCLUDED", tx, numY, RED, { shadow = true })
    local why = REASONS[row.reason] or (row.reason and row.reason:gsub("_", " ")) or "RULE BREACH"
    hand(tx, y + h - (g.big and 16 or 12), why, { 1, 0.6, 0.55, 1 })
  end
  -- penalty and laps
  local px = x + (g.big and 350 or 262)
  if row.penalty > 0 then
    Icons.draw("stopwatch", px - 2, y + floor((h - 12) / 2) - 1, 1)
    hand(px + 16, y + floor((h - 7) / 2), "+" .. row.penalty .. "S", YELLOW)
  elseif row.warnings > 0 then
    Icons.draw("warn", px - 2, y + floor((h - 12) / 2) - 1, 1)
    hand(px + 16, y + floor((h - 7) / 2), "WARNING", YELLOW)
  end
  local lx = x + (g.big and 440 or 340)
  hand(lx, y + (g.big and 10 or 5), "LAPS", DIM)
  hand(lx, y + h - (g.big and 20 or 14), row.laps .. "/" .. laps, WHITE)
  -- points plate with count-up
  local pw = g.big and 84 or 56
  local ptx = x + w - pw - pad
  local shown = Tween.countUp(t, revealAt + 0.15, 0.4, 0, row.points)
  love.graphics.setColor(0, 0, 0, 0.7)
  rect(ptx - 1, y + pad - 1, pw + 2, h - 2 * pad + 2)
  Ui.gradient(ptx, y + pad, pw, h - 2 * pad, { 0.18, 0.2, 0.34 }, { 0.05, 0.06, 0.14 }, 1)
  hand(ptx + 5, y + pad + 3, "PTS", DIM)
  local ptsCol = row.points > 0 and GOLD or DIM
  Bigfont.printRight("numi", "+" .. shown, ptx + pw - 6, y + floor((h - 11 * g.ns) / 2) + (g.big and 3 or 1), ptsCol,
    { outline = false, shadow = true, scale = g.ns })
end

function Screens.heatResult(L, session, anyHuman, t)
  t = t or 99
  local g = geom(L)
  local r = session.result
  local rows = Present.resultRows(r)
  local humans = humanCount(rows)
  local accent = PROFILE_COLORS[session.profileId] or WHITE
  header(L, g, t, "HEAT " .. session.heatNo .. " RESULT",
    session.profile.name .. " - HEAT " .. session.heatNo .. " OF " .. session.comp.heats, accent, session)
  local y = g.hdr + (g.big and 16 or 12)
  local note = OUTCOME_TEXT[r.outcome]
  if note then
    local txt = note .. (r.reason and (" (" .. r.reason:upper() .. ")") or "")
    local w = PixelFont.width(txt) + 24
    love.graphics.setColor(0.5, 0.08, 0.1, 0.9)
    Ui.slant(floor(L.w / 2 - w / 2), y - 3, w, 13, 4)
    PixelFont.printCentered(txt, L.w / 2, y, WHITE, 1, true)
    y = y + 16
  end
  -- column captions
  local x0, w = g.m, L.w - 2 * g.m
  local cx = x0
  hand(cx + 4, y, "POS", DIM)
  hand(cx + (g.big and 76 or 48), y, "RIDER", DIM)
  hand(cx + (g.big and 190 or 140), y, "TIME", DIM)
  hand(cx + (g.big and 350 or 262), y, "PENALTY", DIM)
  y = y + 11
  -- rows slide in from the bottom up: 4th first, winner last
  local n = #rows
  local gap, dur = 0.16, 0.34
  for i, row in ipairs(rows) do
    local k = n - i
    local slide = Tween.stagger(t, k, gap, dur, Tween.outCubic)
    resultRow(L, g, row, y + (i - 1) * g.pitch, x0, w, slide, t, humans, k * gap + 0.1, r.laps)
  end
  y = y + n * g.pitch + 4
  -- referee notes
  local revealRef = n * gap + dur
  local fade = Tween.progress(t, revealRef - 0.2, 0.3)
  if fade > 0 then
    local lines = Present.refereeLines(r, g.big and 6 or 4)
    local ph = 18 + max(1, #lines) * 14 + (r.restarts > 0 and 0 or 0)
    ph = min(ph, L.h - g.ftr - y - 4)
    Ui.panel(x0, y, w, ph, 0.9 * fade, nil, { frame = { 0.35, 0.4, 0.58, 0.6 * fade } })
    PixelFont.print("REFEREE", x0 + 8, y + 5, { GOLD[1], GOLD[2], GOLD[3], fade }, 1, false)
    if r.restarts > 0 then
      local rt = "RESTARTS: " .. r.restarts
      PixelFont.print(rt, x0 + w - 8 - PixelFont.width(rt), y + 5, { CYAN[1], CYAN[2], CYAN[3], fade }, 1, false)
    end
    local ly = y + 17
    if #lines == 0 then
      PixelFont.print("NO PENALTIES - CLEAN HEAT", x0 + 8, ly, { GREEN[1], GREEN[2], GREEN[3], fade }, 1, false)
    end
    for _, ln in ipairs(lines) do
      if ly + 14 > y + ph then break end
      local c = Ui.named(ln.color)
      Icons.draw(ln.icon, x0 + 6, ly - 3, 1, fade)
      PixelFont.print(Format.fit(ln.text, w - 40, 1), x0 + 24, ly, { c[1], c[2], c[3], fade }, 1, true)
      ly = ly + 14
    end
  end
  footer(L, g, t, anyHuman and "PRESS A TO CONTINUE" or "NEXT: STANDINGS", anyHuman)
end

-- Standings ---------------------------------------------------------------------------------------------------------

-- Movement arrow since the previous heat: green up, red down, grey dash. `k` = pixel scale.
local function moveArrow(x, y, delta, alpha, k)
  local function row(rx, ry, w)
    love.graphics.rectangle("fill", x + rx * k, y + ry * k, w * k, k)
  end
  if delta > 0 then
    love.graphics.setColor(0.35, 1, 0.45, alpha)
    row(3, 0, 1); row(2, 1, 3); row(1, 2, 5); row(0, 3, 7)
  elseif delta < 0 then
    love.graphics.setColor(1, 0.35, 0.3, alpha)
    row(0, 0, 7); row(1, 1, 5); row(2, 2, 3); row(3, 3, 1)
  else
    love.graphics.setColor(0.6, 0.65, 0.78, alpha * 0.7)
    row(1, 1, 5)
  end
end

local HEAT_CHIP = { { 1, 0.84, 0.22 }, { 0.82, 0.86, 0.94 }, { 0.86, 0.55, 0.28 } } -- 3, 2, 1 points

local function standingsRow(L, g, row, rowY, x, w, e, t, humans, final, baseT)
  local h = g.rowH
  local dx = floor((1 - e) * (L.w - x))
  x = x + dx
  local kind = (final and row.pos == 1) and "winner" or (row.human and "human") or nil
  rowPlate(x, rowY, w, h, kind)
  local pad = g.big and 4 or 3
  rankPlate(x + pad, rowY + pad, g.rank, h - 2 * pad, row.pos, g, Format.place(row.pos, row.tied))
  local ak = g.big and 2 or 1
  moveArrow(x + pad + g.rank + 4, rowY + floor(h / 2) - 2 * ak, final and 0 or row.delta, e, ak)
  local hx = x + pad + g.rank + (g.big and 18 or 14)
  local hh = 11 * g.hs
  Icons.helmet(hx, rowY + floor((h - hh) / 2), helmet(row.color), g.hs)
  local nx = hx + 13 * g.hs + (g.big and 10 or 6)
  local name = riderLabel(row, humans)
  Bigfont.print("caps", name:sub(1, 8), nx, rowY + floor((h - 14) / 2), row.human and GOLD or WHITE, { shadow = true })
  -- wins
  local wx = x + (g.big and 200 or 138)
  hand(wx, rowY + (g.big and 10 or 5), "WINS", DIM)
  Bigfont.print("num", tostring(row.wins), wx, rowY + h - (g.big and 22 or 15), WHITE,
    { outline = false, shadow = true })
  -- heat-by-heat points chips
  local plateW = g.big and 100 or 64
  local ptx = x + w - plateW - pad
  local chipX = x + (g.big and 262 or 180)
  local pitch = g.big and 27 or 21
  local cw = pitch - 3
  local cols = floor((ptx - 6 - chipX) / pitch)
  local f, l, cut = Present.heatColumns(#row.perHeat, cols)
  if f <= l then
    if cut then hand(chipX - 8, rowY + floor((h - 7) / 2), "<", DIM) end
    for hn = f, l do
      local k = hn - f
      local cxp = chipX + k * pitch
      local pts = row.perHeat[hn]
      local c = HEAT_CHIP[pts] or nil
      local chH = g.big and 32 or 22
      local cyy = rowY + floor((h - chH) / 2)
      love.graphics.setColor(0, 0, 0, 0.7)
      rect(cxp - 1, cyy - 1, cw + 2, chH + 2)
      if c then
        Ui.gradient(cxp, cyy, cw, chH, { min(1, c[1] + 0.1), min(1, c[2] + 0.1), min(1, c[3] + 0.1) },
          { c[1] * 0.7, c[2] * 0.7, c[3] * 0.7 }, 1)
      else
        Ui.gradient(cxp, cyy, cw, chH, { 0.16, 0.18, 0.3 }, { 0.07, 0.08, 0.15 }, 1)
      end
      local lab = "H" .. hn
      hand(cxp + floor((cw - PixelFont.width(lab)) / 2), cyy + 3, lab, c and { 0.1, 0.1, 0.2, 0.9 } or DIM, 1)
      local ptxt = tostring(pts)
      Bigfont.print("num", ptxt, cxp + floor((cw - 7) / 2), cyy + chH - 14, c and INK or DIM,
        { outline = false, shadow = false })
      if hn == l and not final and floor(t * 3) % 2 == 0 and pts > 0 then
        love.graphics.setColor(1, 1, 1, 0.9)
        love.graphics.rectangle("line", cxp - 0.5, cyy - 0.5, cw + 1, chH + 1)
      end
    end
  end
  -- total points: counts from the previous total to the new one
  local shown = Tween.countUp(t, baseT, 0.5, row.points - row.gained, row.points)
  love.graphics.setColor(0, 0, 0, 0.7)
  rect(ptx - 1, rowY + pad - 1, plateW + 2, h - 2 * pad + 2)
  Ui.gradient(ptx, rowY + pad, plateW, h - 2 * pad, { 0.2, 0.22, 0.38 }, { 0.05, 0.06, 0.14 }, 1)
  hand(ptx + 5, rowY + pad + 3, "TOTAL", DIM)
  Bigfont.printRight("numi", tostring(shown), ptx + plateW - 6, rowY + floor((h - 11 * g.ns) / 2) + (g.big and 3 or 1),
    GOLD, { outline = false, shadow = true, scale = g.ns })
  if not final and row.gained > 0 and shown < row.points + 1 then
    local gx = ptx + plateW - 6 - PixelFont.width("+" .. row.gained)
    PixelFont.print("+" .. row.gained, gx, rowY + pad + 3, GREEN, 1, true)
  end
end

local function gatesPanel(L, g, y, c, fade)
  local list, nextNo = Present.nextGates(c)
  if not list then return y end
  local x0, w = g.m, L.w - 2 * g.m
  local ph = g.big and 56 or 42
  Ui.panel(x0, y, w, ph, 0.9 * fade, nil, { frame = { 0.35, 0.4, 0.58, 0.6 * fade } })
  PixelFont.print("NEXT: HEAT " .. nextNo .. " - GATES", x0 + 8, y + 5, { GOLD[1], GOLD[2], GOLD[3], fade }, 1, false)
  PixelFont.print("GATE 1 IS THE INSIDE", x0 + w - 8 - PixelFont.width("GATE 1 IS THE INSIDE"), y + 5,
    { DIM[1], DIM[2], DIM[3], fade }, 1, false)
  local cell = floor((w - 16) / 4)
  for k, rd in ipairs(list) do
    local cx = x0 + 8 + (k - 1) * cell
    local cy = y + 17
    love.graphics.setColor(0, 0, 0, 0.6 * fade)
    rect(cx, cy, cell - 6, ph - 22)
    love.graphics.setColor(1, 1, 1, 0.1 * fade)
    rect(cx, cy, cell - 6, 1)
    Bigfont.print("num", tostring(rd.gate), cx + 6, cy + floor((ph - 22 - 11) / 2), { 1, 1, 1, fade },
      { outline = false, shadow = true })
    Icons.helmet(cx + 22, cy + floor((ph - 22 - 11) / 2), helmet(rd.color), 1)
    local label = rd.human and Present.humanLabel(rd.slot, humanCount(list)) or rd.name
    PixelFont.print(Format.fit(label, cell - 6 - 42, 1), cx + 40, cy + floor((ph - 22 - 7) / 2),
      rd.human and { GOLD[1], GOLD[2], GOLD[3], fade } or { 1, 1, 1, fade }, 1, false)
  end
  return y + ph + 4
end

local function standingsBody(L, g, session, final, t)
  local c = session.comp
  local rows = Present.standingsRows(c)
  local humans = humanCount(rows)
  local x0, w = g.m, L.w - 2 * g.m
  local y = g.hdr + (g.big and 16 or 12)
  local n = #rows
  -- caption row
  hand(x0 + 4, y, "POS", DIM)
  hand(x0 + (g.big and 76 or 48), y, "RIDER", DIM)
  hand(x0 + (g.big and 200 or 138), y, "", DIM)
  hand(x0 + (g.big and 262 or 180), y, "POINTS BY HEAT", DIM)
  y = y + 11
  local gap, dur = 0.12, 0.3
  local swapAt, swapDur = 0.85, 0.45
  local baseT = 0.35
  local swap = final and 1 or Tween.inOutQuad(Tween.progress(t, swapAt, swapDur))
  for i, row in ipairs(rows) do
    -- rows start in the order of the previous standings and slide to the new order
    local prevIdx = i + (final and 0 or row.delta)
    prevIdx = max(1, min(n, prevIdx))
    local slot = prevIdx + (i - prevIdx) * swap
    local e = Tween.stagger(t, i - 1, gap, dur, Tween.outCubic)
    if e > 0 then
      standingsRow(L, g, row, y + (slot - 1) * g.pitch, x0, w, e, t, humans, final, baseT)
    end
  end
  y = y + n * g.pitch + 4
  return y, c
end

function Screens.standings(L, session, final, anyHuman, t)
  t = t or 99
  local g = geom(L)
  local c = session.comp
  local accent = PROFILE_COLORS[session.profileId] or WHITE
  if final then return Screens.final(L, session, anyHuman, t) end
  header(L, g, t, "STANDINGS", "AFTER HEAT " .. c.played .. " OF " .. c.heats, accent, session)
  local y = standingsBody(L, g, session, false, t)
  local fade = Tween.progress(t, 0.9, 0.3)
  if fade > 0 then
    y = gatesPanel(L, g, y, c, fade)
    local tie = c.tieBreak and "TIE-BREAK: MOST WINS, THEN BEST PLACES" or "EQUAL POINTS SHARE A POSITION (=)"
    PixelFont.print(tie, g.m, y + 2, { DIM[1], DIM[2], DIM[3], fade }, 1, false)
  end
  footer(L, g, t, anyHuman and "PRESS A FOR THE NEXT HEAT" or "NEXT HEAT STARTS AUTOMATICALLY", anyHuman)
end

-- Final: winner banner, trophy, podium, confetti ---------------------------------------------------------------------

local CONFETTI = { { 0.93, 0.25, 0.2 }, { 0.18, 0.45, 0.94 }, { 0.95, 0.96, 0.98 }, { 1, 0.86, 0.14 } }

-- Bounded, stateless confetti: piece i is a closed-form function of the time (no RNG, no allocation).
local function confetti(L, t, top, count)
  local fade = Tween.progress(t, 1.0, 0.5)
  if fade <= 0 then return end
  for i = 1, count do
    local h1, h2, h3 = Tween.hash(i), Tween.hash(i + 100), Tween.hash(i + 200)
    local span = L.h - top + 20
    local y = top - 10 + (t * (26 + 44 * h3) + h2 * span) % span
    local x = h1 * L.w + sin(t * (1.5 + 2 * h2) + i) * 12
    local c = CONFETTI[i % 4 + 1]
    local flip = floor(t * (3 + 4 * h3) + i) % 2 == 0
    love.graphics.setColor(c[1], c[2], c[3], 0.85 * fade)
    if flip then rect(x, y, 3, 2) else rect(x, y, 2, 3) end
  end
end

function Screens.final(L, session, anyHuman, t)
  local g = geom(L)
  local c = session.comp
  local accent = PROFILE_COLORS[session.profileId] or WHITE
  local rows = Present.standingsRows(c)
  local humans = humanCount(rows)
  local winners = {}
  for _, r in ipairs(rows) do if r.pos == 1 then winners[#winners + 1] = r end end
  header(L, g, t, "FINAL RESULT", session.profile.name .. " - " .. c.heats .. (c.heats == 1 and " HEAT" or " HEATS"),
    accent, session)
  confetti(L, t, g.hdr + 6, g.big and 46 or 30)
  -- winner banner
  local by = g.hdr + (g.big and 12 or 8)
  local names = {}
  for _, r in ipairs(winners) do names[#names + 1] = riderLabel(r, humans) end
  local text = (#winners > 1 and "SHARED WIN " or "WINNER ") .. table.concat(names, " / ")
  local bsc = g.big and 2 or 1
  while bsc > 1 and Bigfont.width("capsi", text, bsc) > L.w - 120 do bsc = bsc - 1 end
  local bw = Bigfont.width("capsi", text, bsc) + 64
  local bh = 14 * bsc + 10
  local e = Tween.outBack(Tween.progress(t, 0.15, 0.4))
  local bxw = floor(bw * max(0.05, e))
  local bx = floor(L.w / 2 - bxw / 2)
  love.graphics.setColor(0, 0, 0, 0.85)
  Ui.slant(bx - 2, by - 2, bxw + 4, bh + 4, 8)
  Ui.gradient(bx, by, bxw, bh, { 0.75, 0.55, 0.06 }, { 0.3, 0.2, 0.02 }, 1)
  love.graphics.setColor(1, 0.95, 0.6, 1)
  rect(bx, by, bxw, 2)
  rect(bx, by + bh - 2, bxw, 2)
  if e > 0.95 then
    local flash = floor(t * 5) % 2 == 0
    Bigfont.printCentered("capsi", text, L.w / 2, by + 5, flash and WHITE or { 1, 0.95, 0.6, 1 }, { scale = bsc })
    local ts = g.big and 2 or 1
    Icons.draw("trophy", bx - 18 * ts - 4, by + floor((bh - 15 * ts) / 2), ts)
    Icons.draw("trophy", bx + bxw + 6, by + floor((bh - 15 * ts) / 2), ts)
  end
  -- podium
  local cols = Present.podium(rows)
  local top = by + bh + (g.big and 10 or 6)
  local unit = g.big and 34 or 22
  local colW = floor((L.w - 2 * g.m) / #cols)
  local baseY = top + (g.big and 236 or 150)
  local hs = g.big and 3 or 2
  for k, col in ipairs(cols) do
    local row = col.row
    local cx = g.m + (k - 1) * colW
    local stepH = col.step * unit + (col.step > 0 and 14 or 6)
    local delay = col.place == 1 and 0.4 or (col.place == 4 and 0 or 0.15)
    local rise = Tween.outBack(Tween.progress(t, 0.3 + delay, 0.45))
    local sy = baseY - stepH * rise
    -- step
    local sw = colW - 10
    local sx = cx + 5
    local c0 = RANK[min(4, col.place)]
    love.graphics.setColor(0, 0, 0, 0.85)
    rect(sx - 1, sy - 1, sw + 2, baseY - sy + 2)
    Ui.gradient(sx, sy, sw, baseY - sy, { min(1, c0[1] + 0.12), min(1, c0[2] + 0.12), min(1, c0[3] + 0.12) },
      { c0[1] * 0.45, c0[2] * 0.45, c0[3] * 0.45 }, 1)
    love.graphics.setColor(1, 1, 1, 0.5)
    rect(sx, sy, sw, 1)
    if baseY - sy > 22 then
      Bigfont.printCentered("numi", Format.place(col.place, row.tied), sx + sw / 2, sy + 6,
        { 0.08, 0.09, 0.18, 1 }, { outline = false, shadow = false, scale = g.big and 2 or 1 })
    end
    -- helmet and name on top of the step
    local hh = 11 * hs
    local bounce = (col.place == 1 and Tween.progress(t, 0.9, 5) > 0) and floor(math.abs(sin(t * 4)) * 4) or 0
    Icons.helmet(floor(sx + sw / 2 - 13 * hs / 2), sy - hh - 4 - bounce, helmet(row.color), hs)
    local label = riderLabel(row, humans)
    Bigfont.printCentered("caps", label:sub(1, 8), sx + sw / 2, sy - hh - 20 - (g.big and 4 or 0) - bounce,
      row.human and GOLD or WHITE, { shadow = true })
  end
  love.graphics.setColor(0, 0, 0, 0.8)
  rect(g.m, baseY, L.w - 2 * g.m, 3)
  -- compact table: total points, wins and the heat chips
  local ty = baseY + (g.big and 10 or 6)
  local fade = Tween.progress(t, 0.9, 0.3)
  if fade > 0 then
    local rh = g.big and 22 or 16
    local x0, w = g.m, L.w - 2 * g.m
    PixelFont.print("PTS", x0 + w - 150, ty, { DIM[1], DIM[2], DIM[3], fade }, 1, false)
    PixelFont.print("WINS", x0 + w - 100, ty, { DIM[1], DIM[2], DIM[3], fade }, 1, false)
    PixelFont.print("PLACES 1-2-3-4", x0 + w - 250, ty, { DIM[1], DIM[2], DIM[3], fade }, 1, false)
    ty = ty + 10
    for _, r in ipairs(rows) do
      if ty + rh > L.h - g.ftr - 2 then break end
      Ui.panel(x0, ty, w, rh - 2, 0.85 * fade, nil, {
        frame = r.human and { 1, 0.82, 0.2, 0.8 * fade } or { 0.3, 0.35, 0.5, 0.5 * fade },
      })
      Icons.helmet(x0 + 6, ty + floor((rh - 2 - 11) / 2), helmet(r.color), 1)
      local textY = ty + floor((rh - 2 - 7) / 2)
      PixelFont.print(Format.place(r.pos, r.tied) .. "  " .. riderLabel(r, humans), x0 + 26, textY,
        r.human and { GOLD[1], GOLD[2], GOLD[3], fade } or { 1, 1, 1, fade }, 1, false)
      local pl = r.places or {}
      local placesText = (pl[1] or 0) .. "-" .. (pl[2] or 0) .. "-" .. (pl[3] or 0) .. "-" .. (pl[4] or 0)
      PixelFont.print(placesText, x0 + w - 250, textY, { 1, 1, 1, fade }, 1, false)
      PixelFont.print(tostring(r.points), x0 + w - 150, textY, { GOLD[1], GOLD[2], GOLD[3], fade }, 1, false)
      PixelFont.print(tostring(r.wins), x0 + w - 100, textY, { 1, 1, 1, fade }, 1, false)
      ty = ty + rh
    end
  end
  footer(L, g, t, anyHuman and "PRESS A FOR A NEW COMPETITION   ESC QUITS" or "ESC QUITS", anyHuman)
end

return Screens
