-- Attract pages and the boot splash (G3 stream E): BOOT, RECORDS and HOW TO PLAY. Pure drawing from the view model
-- (`m`) and the environment (`env.records.top(kind, profile)`); the lists are never copied or sorted here.
local PixelFont = require("src.render.pixelfont")
local Bigfont = require("src.render.bigfont")
local Ui = require("src.render.ui")
local Tween = require("src.render.tween")
local Format = require("src.render.format")
local Icons = require("src.render.icons")
local C = require("src.render.arcade.common")
local Title = require("src.render.arcade.title")

local Pages = {}

local floor, min, max, sin = math.floor, math.min, math.max, math.sin
local GOLD, WHITE, DIM, INK = C.GOLD, C.WHITE, C.DIM, C.INK
local rect = Ui.rect

-- Wrapped text is cached (Format.wrap allocates): key = scale|width|lines|text.
local wrapCache = {}
local function wrapped(text, w, scale, maxLines)
  local key = scale .. "|" .. w .. "|" .. (maxLines or 0) .. "|" .. text
  local v = wrapCache[key]
  if not v then
    v = Format.wrap(text, w, scale, maxLines)
    wrapCache[key] = v
  end
  return v
end
Pages.wrapped = wrapped

-- BOOT ----------------------------------------------------------------------------------------------------------------

function Pages.boot(L, g, m, _env, clock)
  local t = m.t or 0
  Ui.backdrop(L, 1)
  C.chequer(0, 0, L.w, clock * 10, 0.9)
  C.chequer(0, L.h - 4, L.w, -clock * 10, 0.9)
  local sc = g.big and 4 or 3
  local y = floor(L.h / 2 - 14 * sc / 2 - 14)
  Title.lockup(L, nil, t + 0.4, clock, L.w / 2, y, sc)
  -- progress bar
  local frac = (m.cfg and m.cfg.boot and m.cfg.boot.min or 0.8)
  frac = Tween.clamp01(t / max(0.1, frac))
  local bw = g.big and 240 or 180
  local by = y + 14 * sc + (g.big and 36 or 26)
  C.bar(L.w / 2 - bw / 2, by, bw, 6, frac, GOLD, 1)
  C.textCentered("LOADING", L.w / 2, by + 12, DIM, 1, nil, true)
  Title.prepare(L)
end

-- RECORDS -----------------------------------------------------------------------------------------

local KINDS = { { "lap", "BEST LAP" }, { "heat", "BEST HEAT" } }
local PROFILES = { "arcade", "simulation" }
local RANK = { { 1, 0.84, 0.22 }, { 0.82, 0.86, 0.94 }, { 0.86, 0.55, 0.28 }, { 0.4, 0.46, 0.6 }, { 0.4, 0.46, 0.6 } }

local function topList(env, kind, profile)
  local r = env and env.records
  if not r then return nil end
  local list
  if type(r) == "function" then
    list = r(kind, profile)
  elseif type(r.top) == "function" then
    list = r.top(kind, profile)
  end
  return list
end

-- One table: caption plate then 5 rows. x, y = top left; w = width; rowH = row height.
local function table5(g, list, x, y, w, rowH, caption, accent, t, clock, delay)
  local fade = Tween.progress(t, delay, 0.3)
  if fade <= 0 then return end
  local slide = floor((1 - Tween.outCubic(fade)) * 40)
  x = x + slide
  -- caption
  love.graphics.setColor(0, 0, 0, 0.8 * fade)
  Ui.slant(x - 1, y - 1, PixelFont.width(caption) + 22, 13, 4)
  love.graphics.setColor(accent[1], accent[2], accent[3], fade)
  Ui.slant(x, y, PixelFont.width(caption) + 20, 11, 4)
  PixelFont.print(caption, x + 8, y + 2, INK, 1, false)
  local ty = y + 14
  local th = rowH * 5 + 2
  C.panel(x, ty, w, th, 0.9 * fade, nil, { frame = { 0.35, 0.4, 0.58, 0.6 * fade } })
  local count = list and #list or 0
  local mid = floor((rowH - 11) / 2)
  for i = 1, 5 do
    local ry = ty + 1 + (i - 1) * rowH
    local e = list and list[i]
    if i == 1 and e then
      love.graphics.setColor(1, 0.82, 0.2, 0.13 * fade)
      rect(x + 1, ry, w - 2, rowH)
    end
    if i > 1 then
      love.graphics.setColor(1, 1, 1, 0.06 * fade)
      rect(x + 3, ry, w - 6, 1)
    end
    -- rank plate
    local rc = RANK[i]
    local pw = g.big and 18 or 16
    local ph = rowH - 6
    local px, py = x + 5, ry + 3
    if e then
      love.graphics.setColor(0, 0, 0, 0.8 * fade)
      rect(px - 1, py - 1, pw + 2, ph + 2)
      C.gradient(px, py, pw, ph, { min(1, rc[1] + 0.15), min(1, rc[2] + 0.15), min(1, rc[3] + 0.15) },
        { rc[1] * 0.65, rc[2] * 0.65, rc[3] * 0.65 }, fade)
      Bigfont.printCentered("num", tostring(i), px + pw / 2, py + floor((ph - 11) / 2), i <= 3 and INK or WHITE,
        { outline = false, shadow = false })
    else
      love.graphics.setColor(0.2, 0.24, 0.38, 0.6 * fade)
      rect(px, py, pw, ph)
      PixelFont.print(tostring(i), px + floor((pw - 5) / 2), py + floor((ph - 7) / 2), { 0.45, 0.5, 0.65, fade }, 1,
        false)
    end
    local cx = px + pw + 7
    if e then
      -- helmet chip, time, players, date
      Ui.chip(cx, ry + 4, 14, rowH - 8, e.colour, nil)
      local tx = cx + 22
      Bigfont.print("numi", C.fmtMs(e.ms), tx, ry + mid, i == 1 and GOLD or WHITE, { outline = false, shadow = true })
      local rightEdge = x + w - 6
      local date = C.fmtDate(e.time)
      C.textRight(date, rightEdge, ry + floor((rowH - 7) / 2), DIM, 1, true)
      local players = tostring(e.players or 1) .. "P"
      local pxw = PixelFont.width(players)
      local dateW = PixelFont.width(date)
      local pxp = rightEdge - dateW - 10 - pxw
      PixelFont.print(players, pxp, ry + floor((rowH - 7) / 2), { 0.6, 0.9, 1, fade }, 1, true)
    elseif count > 0 then
      PixelFont.print("- - -", cx + 22, ry + floor((rowH - 7) / 2), { 0.4, 0.45, 0.6, fade }, 1, false)
    end
  end
  if count == 0 then
    -- friendly empty state in the middle of the table
    local cy = ty + 1 + floor(rowH * 1.5)
    local blink = 0.75 + 0.25 * sin(clock * 4)
    local sc = C.bigScale("caps", "NO TIMES YET", w - 20, 1)
    Bigfont.printCentered("caps", "NO TIMES YET", x + w / 2 + 8, cy - 14 * sc / 2 - 2, { 1, 1, 1, fade },
      { scale = sc, shadow = true })
    C.textCentered("BE THE FIRST!", x + w / 2 + 8, cy + 14 * sc / 2 + 4, { GOLD[1], GOLD[2], GOLD[3], blink * fade },
      1, w - 40, true)
  end
end

function Pages.records(L, g, m, env, clock)
  local t = m.pageT or m.t or 0
  C.header(L, g, t, clock, "RECORDS", "BEST TIMES ON THIS MACHINE", GOLD)
  -- footer: attract pages interrupt on A only
  local on = (clock * 1.8) % 1 < 0.7
  C.footer(L, g, on and { { btn = "A", text = "PRESS A TO PLAY" } } or nil, clock, 1)
  local mx = g.m
  local colGap = g.big and 16 or 12
  local colW = floor((L.w - 2 * mx - colGap) / 2)
  local top = g.top + (g.big and 8 or 6)
  local avail = g.bottom - top - (g.big and 8 or 6)
  local profH = 20
  local gapV = g.big and 8 or 6
  local rowH = floor((avail - profH - 6 - gapV - 2 * 16) / 10)
  rowH = max(18, min(g.big and 32 or 26, rowH))
  local any = false
  for ci, prof in ipairs(PROFILES) do
    local x = mx + (ci - 1) * (colW + colGap)
    local acc = C.PROFILE_COLORS[prof]
    local fade = Tween.progress(t, 0.05 + 0.1 * ci, 0.3)
    -- profile bar
    C.gradient(x, top, colW, profH, { acc[1] * 0.9, acc[2] * 0.9, acc[3] * 0.9 },
      { acc[1] * 0.45, acc[2] * 0.45, acc[3] * 0.45 }, fade)
    love.graphics.setColor(1, 1, 1, 0.5 * fade)
    rect(x, top, colW, 1)
    local name = C.PROFILE_NAMES[prof]
    Bigfont.printCentered("caps", name, x + colW / 2, top + 3, { 1, 1, 1, fade }, { shadow = true })
    local y = top + profH + 6
    for ki, k in ipairs(KINDS) do
      local list = topList(env, k[1], prof)
      if list and #list > 0 then any = true end
      table5(g, list, x, y, colW, rowH, k[2], acc, t, clock, 0.2 + 0.12 * (ci - 1) + 0.1 * ki)
      y = y + 14 + rowH * 5 + 2 + gapV
    end
  end
  local _ = any
end

-- HOW TO PLAY -------------------------------------------------------------------------------------

local function card(g, x, y, w, h, n, title, t, delay, accent)
  local e = Tween.outCubic(Tween.progress(t, delay, 0.35))
  if e <= 0 then return false end
  local dy = floor((1 - e) * 60)
  y = y + dy
  C.panel(x, y, w, h, 0.93 * e, nil, { frame = { accent[1], accent[2], accent[3], 0.9 * e } })
  love.graphics.setColor(accent[1], accent[2], accent[3], e)
  rect(x, y, w, 3)
  -- number chip and title
  local cs = g.big and 22 or 18
  Ui.chip(x + 8, y + 9, cs, cs, "yellow", nil)
  Bigfont.print("num", tostring(n), x + 8 + floor((cs - 7) / 2), y + 9 + floor((cs - 11) / 2), { 0.07, 0.08, 0.16, 1 },
    { outline = false, shadow = false })
  local tw = w - cs - 26
  local sc = C.bigScale("caps", title, tw, 1)
  Bigfont.print("caps", title, x + cs + 16, y + 9 + floor((cs - 14 * sc) / 2), WHITE, { scale = sc, shadow = true })
  return true, y
end

local function body(_g, lines, x, y, color, lh)
  for i = 1, #lines do
    PixelFont.print(lines[i], x, y + (i - 1) * lh, color, 1, true)
  end
  return y + #lines * lh
end

-- One small box of the start strip: an icon row on top, a gold headline and a dim sub line.
local function stepBox(g, x, y, w, h, e, head, sub, icon, clock)
  C.panel(x, y, w, h, 0.93 * e, nil, { frame = { 0.35, 0.4, 0.58, 0.8 * e } })
  local cx = x + floor(w / 2)
  local iy = y + (g.big and 10 or 7)
  if icon == "ba" then
    local down = (clock * 1.5) % 1 < 0.7
    C.button(cx - 17, iy + (down and 1 or 0), "B", 1)
    C.button(cx + 4, iy + (down and 1 or 0), "A", 1)
  elseif icon == "tape" then
    local lift = floor(((clock * 1.5) % 1) * 5)
    Icons.draw("tape", cx - 6, iy - lift + 3, 1)
  else
    local ph = floor(clock * 8)
    Ui.chevrons(cx - 12, iy + 1, 11, 3, ph % 2 == 0 and C.YELLOW or WHITE, 1)
  end
  local hy = iy + 22
  C.textCentered(head, cx, hy, GOLD, 1, w - 8, true)
  C.textCentered(sub, cx, hy + 11, { 0.8, 0.85, 1, 1 }, 1, w - 8, true)
end

function Pages.howto(L, g, m, _env, clock)
  local t = m.pageT or m.t or 0
  C.header(L, g, t, clock, "HOW TO PLAY", "ONE STICK, TWO BUTTONS", GOLD)
  local on = (clock * 1.8) % 1 < 0.7
  C.footer(L, g, on and { { btn = "A", text = "PRESS A TO PLAY" } } or nil, clock, 1)
  local mx = g.m
  local gap = g.big and 12 or 8
  local cw = floor((L.w - 2 * mx - 2 * gap) / 3)
  local top = g.top + (g.big and 10 or 7)
  local gapV = g.big and 12 or 9
  local goalH = g.big and 28 or 22
  local startH = g.big and 76 or 62
  local avail = g.bottom - top - (g.big and 10 or 8)
  local ch = avail - startH - goalH - 2 * gapV - 14
  local textW = cw - 16
  local ks = g.big and 4 or 3 -- scale of the drawn controls
  local ly = g.big and 12 or 10 -- line height
  local headH = g.big and 40 or 34
  local zoneH = ch - headH - 16 - 3 * ly - 14 -- room for the big drawing
  -- 1: STICK ------------------------------------------------------------------------------------------------
  local ok, y = card(g, mx, top, cw, ch, 1, "STEER", t, 0.05, C.CYAN)
  if ok then
    local x = mx
    local cx = x + floor(cw / 2)
    local sway = sin(clock * 2.4)
    local gh = 15 * ks
    local gy = y + headH + floor((zoneH - gh) / 2)
    local gx = cx - floor(8.5 * ks) + floor(sway * 2 * ks)
    C.stick(gx, gy, ks, nil)
    local ar = g.big and 7 or 5
    C.arrow(cx - 20 * ks / 2 * 1.4 - 8, gy + 4 * ks, "l", ar, sway < -0.3 and GOLD or { 0.6, 0.65, 0.8, 1 })
    C.arrow(cx + 20 * ks / 2 * 1.4 + 2, gy + 4 * ks, "r", ar, sway > 0.3 and GOLD or { 0.6, 0.65, 0.8, 1 })
    local by = y + headH + zoneH + 2
    C.textCentered("STICK", cx, by, GOLD, 1, nil, true)
    body(g, wrapped("PUSH LEFT OR RIGHT TO STEER THE BIKE", textW, 1, 3), x + 8, by + 14, { 0.85, 0.9, 1, 1 }, ly)
  end
  -- 2: A ----------------------------------------------------------------------------------------------------------
  ok, y = card(g, mx + cw + gap, top, cw, ch, 2, "THROTTLE", t, 0.15, C.ORANGE)
  if ok then
    local x = mx + cw + gap
    local cx = x + floor(cw / 2)
    local press = (clock * 2) % 1 < 0.6
    local bh = 13 * ks
    local by0 = y + headH + floor((zoneH - bh) / 2) + (press and ks or 0)
    C.button(cx - floor(bh / 2), by0, "A", ks)
    for k = 0, 2 do
      local a = press and (0.35 + 0.65 * ((clock * 6 - k) % 3) / 3) or 0.15
      Ui.chevrons(cx + bh / 2 + 6 + k * 9, by0 + floor(bh / 2) - 5, 11, 1, { 1, 0.82, 0.2, a }, 1)
      Ui.chevrons(cx - bh / 2 - 12 - k * 9, by0 + floor(bh / 2) - 5, 11, 1, { 1, 0.82, 0.2, a * 0.6 }, -1)
    end
    local ty = y + headH + zoneH + 2
    C.textCentered("A", cx, ty, GOLD, 1, nil, true)
    body(g, wrapped("HOLD A TO GO FASTER. LET GO TO COAST.", textW, 1, 3), x + 8, ty + 14, { 0.85, 0.9, 1, 1 }, ly)
  end
  -- 3: B ----------------------------------------------------------------------------------------------------------
  ok, y = card(g, mx + 2 * (cw + gap), top, cw, ch, 3, "SLIDE", t, 0.25, C.BTN_B)
  if ok then
    local x = mx + 2 * (cw + gap)
    local cx = x + floor(cw / 2)
    local press = (clock * 1.6) % 1 < 0.55
    local bh = 13 * ks
    local gy = y + headH + floor((zoneH - bh) / 2)
    C.button(x + 14 + (g.big and 6 or 0), gy + (press and ks or 0), "B", ks)
    -- the bike slides through the corner while B is held
    local bx = x + cw - (g.big and 66 or 50)
    Title.bike(bx, gy + floor(bh / 2) + 4, g.big and 2 or 1, "blue", press and 0.66 or 0.02, press, 142)
    local ty = y + headH + zoneH + 2
    C.textCentered("B", cx, ty, GOLD, 1, nil, true)
    body(g, wrapped("HOLD B INTO A CORNER TO SLIDE THROUGH IT", textW, 1, 3), x + 8, ty + 14, { 0.85, 0.9, 1, 1 }, ly)
  end
  -- the start in three steps -----------------------------------------------------------------------------------------
  local sy = top + ch + gapV
  local e = Tween.outCubic(Tween.progress(t, 0.4, 0.3))
  if e > 0 then
    local label = "THE START"
    local lw = PixelFont.width(label) + 20
    love.graphics.setColor(0, 0, 0, 0.8 * e)
    Ui.slant(mx - 1, sy - 1, lw + 2, 13, 4)
    love.graphics.setColor(GOLD[1], GOLD[2], GOLD[3], e)
    Ui.slant(mx, sy, lw, 11, 4)
    PixelFont.print(label, mx + 8, sy + 2, INK, 1, false)
    local by = sy + 15
    local bh = startH - 15
    local aw = g.big and 22 or 14
    local bw = floor((L.w - 2 * mx - 2 * aw) / 3)
    stepBox(g, mx, by, bw, bh, e, "HOLD B + A", "REV UNDER THE TAPE", "ba", clock)
    C.arrow(mx + bw + floor(aw / 2) - 3, by + floor(bh / 2) - 4, "r", 5, GOLD, e)
    stepBox(g, mx + bw + aw, by, bw, bh, e, "TAPE RISES", "LET GO OF B", "tape", clock)
    C.arrow(mx + 2 * bw + aw + floor(aw / 2) - 3, by + floor(bh / 2) - 4, "r", 5, GOLD, e)
    stepBox(g, mx + 2 * (bw + aw), by, bw, bh, e, "GO!", "KEEP A DOWN", "go", clock)
  end
  -- goal strip
  local gy = sy + startH + gapV
  local e2 = Tween.outCubic(Tween.progress(t, 0.55, 0.3))
  if e2 > 0 then
    local gw = L.w - 2 * mx
    C.panel(mx, gy, gw, goalH, 0.93 * e2, nil, { top = { 0.55, 0.42, 0.06 }, bot = { 0.2, 0.14, 0.02 }, frame = GOLD })
    Icons.draw("chequer", mx + 10, gy + floor((goalH - 13) / 2), 1)
    C.textCentered("FIRST OVER THE LINE WINS. STAY ON THE TRACK.", L.w / 2 + 6, gy + floor((goalH - 7) / 2),
      { 1, 1, 1, e2 }, 1, gw - 60, true)
  end
end

return Pages
