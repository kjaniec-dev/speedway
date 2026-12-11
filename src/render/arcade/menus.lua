-- MODE, OPTIONS and AUDIO screens (G3 stream E): big rows with a side panel (estimated duration, summary),
-- values with arrows, START, volume bars. Reads m.menu.modeRows / optRows / audioRows and the selections; only the
-- host steers these menus, so the header says whose stick it is.
local PixelFont = require("src.render.pixelfont")
local Bigfont = require("src.render.bigfont")
local Ui = require("src.render.ui")
local Tween = require("src.render.tween")
local C = require("src.render.arcade.common")
local Pages = require("src.render.arcade.pages")

local Menus = {}

local floor, min, max, sin = math.floor, math.min, math.max, math.sin
local GOLD, WHITE, DIM, INK = C.GOLD, C.WHITE, C.DIM, C.INK
local rect = Ui.rect

local function hostLabel(m) return m.host and ("P" .. m.host .. " CHOOSES") or nil end

local function playerCount(m)
  local n = 0
  for slot = 1, 4 do if m.seats[slot].joined then n = n + 1 end end
  return n
end

-- Row slide-in: returns the x offset and the fade for row i.
local function rowIn(t, i)
  local e = Tween.outCubic(Tween.progress(t, 0.04 * i, 0.3))
  return floor((1 - e) * 90), e
end

local function chevronMark(x, y, h, clock)
  local nudge = floor((clock * 6) % 3)
  Ui.chevrons(x + nudge, y + floor((h - 11) / 2), 11, 2, C.YELLOW, 1)
end

-- Side panel scaffold: titled panel at x, y, w, h. Returns the inner x and y.
local function sidePanel(_g, x, y, w, h, title, e)
  C.panel(x, y, w, h, 0.93 * e, nil, { frame = { 0.35, 0.4, 0.58, 0.8 * e } })
  love.graphics.setColor(GOLD[1], GOLD[2], GOLD[3], e)
  rect(x, y, w, 2)
  C.text(title, x + 10, y + 8, { GOLD[1], GOLD[2], GOLD[3], e }, 1, w - 20, false)
  return x + 10, y + 22
end

-- Joined seats as a row of helmets (and the AI count) inside a panel.
local function seatsRow(_g, m, x, y, e)
  local n = 0
  for slot = 1, 4 do
    local hc = C.helmet(C.SLOT_COLOR[slot])
    local on = m.seats[slot].joined
    if on then n = n + 1 end
    Ui.chip(x + (slot - 1) * 22, y, 17, 13, on and C.SLOT_COLOR[slot] or "white", nil)
    if not on then
      love.graphics.setColor(0.05, 0.07, 0.16, 0.8 * e)
      rect(x + (slot - 1) * 22, y, 17, 13)
    end
    local _ = hc
  end
  return n
end

-- MODE --------------------------------------------------------------------------------------------

local DESC = {
  quick = "ONE HEAT. WIN IT AND THAT IS IT.",
  mini = "FOUR HEATS. THE BEST TOTAL TAKES THE CUP.",
  gp = "EIGHT HEATS FOR A FULL GRAND PRIX.",
  championship = "TWELVE HEATS. THE LONG HAUL.",
  custom = "PICK 1 TO 15 HEATS IN THE OPTIONS.",
}

function Menus.mode(L, g, m, _env, clock)
  local t = m.t or 0
  C.header(L, g, t, clock, "SELECT RACE", "HOW LONG DO YOU WANT TO RACE?", GOLD, hostLabel(m))
  C.footer(L, g, { { stick = "ud", text = "CHOOSE" }, { btn = "A", text = "SELECT" }, { btn = "B", text = "BACK" } },
    clock, 1)
  local rows = m.menu.modeRows
  local mx = g.m
  local top = g.top + (g.big and 12 or 8)
  local avail = g.bottom - top - (g.big and 14 or 10)
  local n = #rows
  local pitch = min(g.big and 82 or 60, floor(avail / n))
  local rowH = pitch - (g.big and 10 or 7)
  local listW = floor((L.w - 2 * mx) * (g.big and 0.62 or 0.6))
  local panelX = mx + listW + (g.big and 14 or 10)
  local panelW = L.w - mx - panelX
  for i = 1, n do
    local r = rows[i]
    local ox, e = rowIn(t, i)
    local x, y = mx + ox, top + (i - 1) * pitch
    local sel = i == m.menu.modeSel
    C.rowPlate(x, y, listW, rowH, sel and "sel" or nil, clock, e)
    -- heat count chip
    local cs = rowH - 10
    local chipW = g.big and 46 or 36
    local heats = r.heats or m.setup.heats
    Ui.chip(x + 6, y + 5, chipW, cs, sel and "yellow" or "white", nil)
    local txt = tostring(heats)
    local kind = "numi"
    local tw = Bigfont.width(kind, txt)
    Bigfont.print(kind, txt, x + 6 + floor((chipW - tw) / 2), y + 5 + floor((cs - 11) / 2), { 0.07, 0.08, 0.16, 1 },
      { outline = false, shadow = false })
    local lx = x + chipW + 18
    local sc = C.bigScale("caps", r.label, listW - chipW - 24 - (g.big and 130 or 96), 1)
    Bigfont.print("caps", r.label, lx, y + floor((rowH - 14 * sc) / 2) - (g.big and 6 or 4), sel and GOLD or WHITE,
      { scale = sc, shadow = true })
    local sub = r.heats and (r.heats == 1 and "1 HEAT" or (r.heats .. " HEATS")) or "SET IN OPTIONS"
    C.text(sub, lx, y + rowH - (g.big and 20 or 15), DIM, 1, nil, true)
    C.textRight(r.text, x + listW - 10, y + floor((rowH - 7) / 2), sel and WHITE or { 0.75, 0.8, 0.95, 1 }, 1, true)
    if sel then chevronMark(x - 26 + 6, y, rowH, clock) end
  end
  -- side panel for the selected row
  local sel = rows[m.menu.modeSel]
  local e = Tween.outCubic(Tween.progress(t, 0.15, 0.3))
  if sel and e > 0 then
    local ph = top + n * pitch - top - (g.big and 8 or 6)
    local ix, iy = sidePanel(g, panelX, top, panelW, ph, "YOUR RACE", e)
    local sc = C.bigScale("capsi", sel.label, panelW - 20, g.big and 1 or 1)
    Bigfont.print("capsi", sel.label, ix, iy + 4, WHITE, { scale = sc })
    iy = iy + 14 * sc + 14
    -- duration
    C.text("ESTIMATED TIME", ix, iy, DIM, 1, panelW - 20, true)
    local d = sel.text or ""
    local ds = g.big and 2 or 1
    local dsc = ds
    while dsc > 1 and PixelFont.width(d, dsc) > panelW - 20 do dsc = dsc - 1 end
    PixelFont.print(d, ix, iy + 12, GOLD, dsc, true)
    iy = iy + 12 + 7 * dsc + 12
    local heats = sel.heats or m.setup.heats
    C.text(heats .. (heats == 1 and " HEAT" or " HEATS") .. ", 3-2-1 POINTS", ix, iy, WHITE, 1, panelW - 20, true)
    iy = iy + 16
    local lines = Pages.wrapped(DESC[sel.id] or "", panelW - 20, 1, 4)
    for i = 1, #lines do
      PixelFont.print(lines[i], ix, iy + (i - 1) * (g.big and 12 or 10), { 0.8, 0.85, 1, 1 }, 1, true)
    end
    -- one pip per heat (a feel for the length of the race)
    local pips = sel.heats or m.setup.heats
    local py = iy + #lines * (g.big and 12 or 10) + (g.big and 12 or 8)
    local pp = g.big and 14 or 11
    local perRow = max(1, floor((panelW - 20) / pp))
    for p = 1, pips do
      local px = ix + ((p - 1) % perRow) * pp
      local pyy = py + floor((p - 1) / perRow) * (pp + 1)
      love.graphics.setColor(0, 0, 0, 0.8)
      rect(px - 1, pyy - 1, (g.big and 12 or 9) + 2, 12)
      C.gradient(px, pyy, g.big and 12 or 9, 10, { 1, 0.9, 0.4 }, { 0.85, 0.5, 0.1 }, e)
    end
    -- seats
    local sy = top + ph - (g.big and 46 or 40)
    local count = playerCount(m)
    seatsRow(g, m, ix, sy, e)
    C.text(count == 1 and "1 PLAYER + AI" or (count .. " PLAYERS + AI"), ix + 94, sy + 3, DIM, 1, panelW - 108, true)
  end
end

-- OPTIONS -----------------------------------------------------------------------------------------

local HINT = {
  profile = { arcade = "FORGIVING AND FAST. EASY TO SLIDE.", simulation = "REALISTIC GRIP. STRICT REFEREE." },
  ai = { easy = "RELAXED OPPONENTS.", medium = "AN EVEN MATCH.", hard = "SHARP, CLEAN, HARD TO BEAT." },
  tiebreak = { [true] = "EQUAL POINTS: MOST WINS FIRST.", [false] = "EQUAL POINTS SHARE A POSITION." },
  time = { day = "A SUNLIT STADIUM.", night = "FLOODLIGHTS ON." },
}

local function hint(row, m)
  local id = row.id
  if id == "heats" then return "NUMBER OF HEATS, 1 TO 15." end
  if id == "audio" then return "VOLUMES, MUTE AND MUSIC IN RACE." end
  if id == "start" then return "LIGHTS OUT! " .. playerCount(m) .. (playerCount(m) == 1 and " PLAYER" or " PLAYERS") end
  local t = HINT[id]
  return t and t[row.value] or ""
end

-- Arrow pair around a value zone.
local function arrows(x, y, w, h, sel, clock)
  local k = 4
  local ay = y + floor(h / 2) - 4
  local nudge = sel and floor(sin(clock * 8) * 1.5) or 0
  local a = sel and 1 or 0.35
  C.arrow(x + nudge, ay, "l", k, GOLD, a)
  C.arrow(x + w - k - nudge, ay, "r", k, GOLD, a)
end

local function toggle(x, y, on, w)
  w = w or 34
  love.graphics.setColor(0, 0, 0, 0.8)
  rect(x - 1, y - 1, w + 2, 16)
  love.graphics.setColor(on and 0.2 or 0.25, on and 0.65 or 0.28, on and 0.3 or 0.36, 1)
  rect(x, y, w, 14)
  love.graphics.setColor(1, 1, 1, 0.3)
  rect(x, y, w, 1)
  local kx = on and (x + w - 15) or (x + 1)
  C.gradient(kx, y + 1, 14, 12, { 0.95, 0.96, 1 }, { 0.6, 0.64, 0.78 }, 1)
end

local function optionValue(_g, r, x, y, w, h, sel, _clock)
  local id = r.id
  local cy = y + floor((h - 14) / 2)
  local col = sel and WHITE or { 0.8, 0.85, 1, 1 }
  if id == "profile" then
    local pc = C.PROFILE_COLORS[r.value] or WHITE
    local tw = PixelFont.width(r.text) + 20
    local bx = x + floor((w - tw) / 2)
    love.graphics.setColor(0, 0, 0, 0.8)
    Ui.slant(bx - 1, cy - 1, tw + 2, 16, 4)
    love.graphics.setColor(pc[1], pc[2], pc[3], 1)
    Ui.slant(bx, cy, tw, 14, 4)
    love.graphics.setColor(1, 1, 1, 0.45)
    rect(bx + 3, cy, tw - 3, 1)
    PixelFont.print(r.text, bx + 10, cy + 4, INK, 1, false)
  elseif id == "ai" then
    local lvl = r.value == "easy" and 1 or (r.value == "medium" and 2 or 3)
    local tw = PixelFont.width(r.text)
    local total = tw + 8 + 3 * 11
    local bx = x + floor((w - total) / 2)
    PixelFont.print(r.text, bx, cy + 4, col, 1, true)
    for p = 1, 3 do
      local on = p <= lvl
      local px = bx + tw + 8 + (p - 1) * 11
      love.graphics.setColor(0, 0, 0, 0.8)
      rect(px - 1, cy + 1, 10, 12)
      if on then C.gradient(px, cy + 2, 8, 10, { 1, 0.9, 0.4 }, { 0.9, 0.5, 0.1 }, 1)
      else love.graphics.setColor(0.18, 0.2, 0.32, 1) rect(px, cy + 2, 8, 10) end
    end
  elseif id == "tiebreak" then
    local on = r.value == true
    local tw = PixelFont.width(r.text)
    local total = 34 + 8 + tw
    local bx = x + floor((w - total) / 2)
    toggle(bx, cy, on)
    PixelFont.print(r.text, bx + 42, cy + 4, on and C.GREEN or DIM, 1, true)
  elseif id == "time" then
    local night = r.value == "night"
    local tw = PixelFont.width(r.text)
    local total = 15 + 8 + tw
    local bx = x + floor((w - total) / 2)
    if night then -- moon
      love.graphics.setColor(0.95, 0.95, 0.7, 1)
      rect(bx + 4, cy, 7, 14)
      rect(bx + 2, cy + 2, 11, 10)
      love.graphics.setColor(0.2, 0.24, 0.45, 1)
      rect(bx + 7, cy + 2, 6, 10)
      rect(bx + 9, cy, 4, 14)
    else -- sun
      love.graphics.setColor(1, 0.85, 0.2, 1)
      rect(bx + 3, cy + 2, 9, 10)
      rect(bx + 1, cy + 4, 13, 6)
      love.graphics.setColor(1, 0.95, 0.5, 1)
      rect(bx + 7, cy - 1, 1, 3)
      rect(bx + 7, cy + 12, 1, 3)
      rect(bx - 2, cy + 6, 3, 1)
      rect(bx + 14, cy + 6, 3, 1)
    end
    PixelFont.print(r.text, bx + 23, cy + 4, col, 1, true)
  elseif id == "heats" then
    Bigfont.printCentered("numi", tostring(r.value), x + w / 2, cy + 1, GOLD, { outline = false, shadow = true })
  elseif id == "audio" then
    PixelFont.print("OPEN", x + floor((w - PixelFont.width("OPEN")) / 2), cy + 4, col, 1, true)
  end
end

function Menus.options(L, g, m, _env, clock)
  local t = m.t or 0
  C.header(L, g, t, clock, "RACE OPTIONS", "SET UP THE RACE, THEN START", GOLD, hostLabel(m))
  local rows = m.menu.optRows
  local sel = m.menu.optSel
  local r = rows[sel]
  local items
  if r and (r.id == "start") then
    items = { { stick = "ud", text = "CHOOSE" }, { btn = "A", text = "START RACE" }, { btn = "B", text = "BACK" } }
  elseif r and r.id == "audio" then
    items = { { stick = "ud", text = "CHOOSE" }, { btn = "A", text = "OPEN AUDIO" }, { btn = "B", text = "BACK" } }
  else
    items = { { stick = "ud", text = "CHOOSE" }, { stick = "lr", text = "CHANGE" }, { btn = "B", text = "BACK" } }
  end
  C.footer(L, g, items, clock, 1)
  local mx = g.m
  local top = g.top + (g.big and 10 or 7)
  local avail = g.bottom - top - (g.big and 12 or 9)
  local n = #rows
  local pitch = min(g.big and 62 or 46, floor(avail / n))
  local rowH = pitch - (g.big and 8 or 6)
  local listW = floor((L.w - 2 * mx) * (g.big and 0.64 or 0.62))
  local panelX = mx + listW + (g.big and 14 or 10)
  local panelW = L.w - mx - panelX
  local labelW = g.big and 150 or 110
  for i = 1, n do
    local row = rows[i]
    local ox, e = rowIn(t, i)
    local x, y = mx + ox, top + (i - 1) * pitch
    local isSel = i == sel
    if row.id == "start" then
      -- the big gold START bar
      local pulse = isSel and (0.85 + 0.15 * sin(clock * 8)) or 0.6
      love.graphics.setColor(0, 0, 0, 0.85 * e)
      rect(x - 1, y - 1, listW + 2, rowH + 2)
      C.gradient(x, y, listW, rowH, { pulse, 0.85 * pulse, 0.25 * pulse },
        { 0.75 * pulse, 0.4 * pulse, 0.06 * pulse }, e)
      love.graphics.setColor(1, 1, 1, 0.6 * e)
      rect(x, y, listW, 1)
      local label = "START RACE"
      local sc = C.bigScale("capsi", label, listW - 100, g.big and 2 or 1)
      Bigfont.printCentered("capsi", label, x + listW / 2, y + floor((rowH - 14 * sc) / 2), WHITE,
        { scale = sc, outline = { 0.3, 0.12, 0.02, 1 } })
      if isSel then
        Ui.chevrons(x + 14, y + floor((rowH - 13) / 2), 13, 3, WHITE, 1)
        Ui.chevrons(x + listW - 28, y + floor((rowH - 13) / 2), 13, 3, WHITE, -1)
      end
    else
      C.rowPlate(x, y, listW, rowH, isSel and "sel" or nil, clock, e)
      local sc = C.bigScale("caps", row.label, labelW, 1)
      Bigfont.print("caps", row.label, x + 14, y + floor((rowH - 14 * sc) / 2), isSel and GOLD or WHITE,
        { scale = sc, shadow = true })
      local vx = x + 14 + labelW + 8
      local vw = listW - (vx - x) - 10
      optionValue(g, row, vx, y, vw, rowH, isSel, clock)
      if row.id ~= "audio" then arrows(vx, y, vw, rowH, isSel, clock) else
        C.arrow(vx + vw - 6, y + floor(rowH / 2) - 4, "r", 4, GOLD, isSel and 1 or 0.35)
      end
      if isSel then chevronMark(x - 26 + 6, y, rowH, clock) end
    end
  end
  -- summary panel
  local e = Tween.outCubic(Tween.progress(t, 0.15, 0.3))
  if e > 0 then
    local ph = n * pitch - (g.big and 8 or 6)
    local ix, iy = sidePanel(g, panelX, top, panelW, ph, "YOUR RACE", e)
    local comp = nil
    for _, c in ipairs(m.menu.modeRows) do if c.id == m.setup.competition then comp = c end end
    if comp then
      local sc = C.bigScale("caps", comp.label, panelW - 20, 1)
      Bigfont.print("caps", comp.label, ix, iy + 2, WHITE, { scale = sc, shadow = true })
      iy = iy + 14 * sc + 8
      local heats = comp.heats or m.setup.heats
      local info = heats .. (heats == 1 and " HEAT" or " HEATS") .. " - " .. (comp.text or "")
      C.text(info, ix, iy, DIM, 1, panelW - 20, true)
      iy = iy + 16
    end
    local pc = C.PROFILE_COLORS[m.setup.profile] or WHITE
    local pn = C.PROFILE_NAMES[m.setup.profile] or "ARCADE"
    local pw = PixelFont.width(pn) + 16
    love.graphics.setColor(0, 0, 0, 0.8)
    Ui.slant(ix - 1, iy - 1, pw + 2, 13, 3)
    love.graphics.setColor(pc[1], pc[2], pc[3], 1)
    Ui.slant(ix, iy, pw, 11, 3)
    PixelFont.print(pn, ix + 7, iy + 2, INK, 1, false)
    iy = iy + 18
    local aiLine = "AI " .. m.setup.difficulty:upper() .. "  -  " .. (m.setup.look == "night" and "NIGHT" or "DAY")
    C.text(aiLine, ix, iy, WHITE, 1, panelW - 20, true)
    iy = iy + 14
    C.text("TIE-BREAK " .. (m.setup.tieBreak and "ON" or "OFF"), ix, iy, WHITE, 1, panelW - 20, true)
    iy = iy + 18
    -- hint of the selected row
    if r then
      local lines = Pages.wrapped(hint(r, m), panelW - 20, 1, 3)
      for i = 1, #lines do
        PixelFont.print(lines[i], ix, iy + (i - 1) * (g.big and 12 or 10), { 1, 0.9, 0.5, 1 }, 1, true)
      end
    end
    local sy = top + ph - (g.big and 28 or 24)
    seatsRow(g, m, ix, sy, e)
  end
end

-- AUDIO -------------------------------------------------------------------------------------------

local function volumeBar(x, y, value, sel, muted, clock)
  local segW, gap, h = 12, 3, 16
  for i = 1, 10 do
    local on = i <= value
    local sx = x + (i - 1) * (segW + gap)
    love.graphics.setColor(0, 0, 0, 0.8)
    rect(sx - 1, y - 1, segW + 2, h + 2)
    if on then
      local f = (i - 1) / 9
      local r, gg, b = f * 1 + (1 - f) * 0.4, 0.95 - 0.45 * f, 0.35 - 0.15 * f
      if muted then r, gg, b = 0.35, 0.37, 0.45 end
      C.gradient(sx, y, segW, h, { min(1, r + 0.2), min(1, gg + 0.2), min(1, b + 0.2) },
        { r * 0.65, gg * 0.65, b * 0.65 }, 1)
      love.graphics.setColor(1, 1, 1, 0.35)
      rect(sx, y, segW, 1)
    else
      love.graphics.setColor(0.12, 0.14, 0.26, 1)
      rect(sx, y, segW, h)
    end
  end
  local _ = sel or clock
end

function Menus.audio(L, g, m, _env, clock)
  local t = m.t or 0
  local rows = m.menu.audioRows
  local sel = m.menu.audioSel
  C.header(L, g, t, clock, "AUDIO", "VOLUMES, MUTE AND MUSIC", GOLD, hostLabel(m))
  local cur = rows[sel]
  local items
  if cur and cur.id == "back" then
    items = { { stick = "ud", text = "CHOOSE" }, { btn = "A", text = "BACK" }, { btn = "B", text = "BACK" } }
  else
    items = { { stick = "ud", text = "CHOOSE" }, { stick = "lr", text = "ADJUST" }, { btn = "B", text = "BACK" } }
  end
  C.footer(L, g, items, clock, 1)
  local n = #rows
  local top = g.top + (g.big and 12 or 8)
  local avail = g.bottom - top - (g.big and 12 or 8)
  local pitch = min(g.big and 50 or 38, floor(avail / n))
  local rowH = pitch - (g.big and 6 or 5)
  local listW = g.big and 520 or 440
  local x0 = floor((L.w - listW) / 2)
  local barW = 10 * 12 + 9 * 3
  local muted = m.audio and m.audio.muted
  for i = 1, n do
    local r = rows[i]
    local ox, e = rowIn(t, i)
    local x, y = x0 + ox, top + (i - 1) * pitch
    local isSel = i == sel
    C.rowPlate(x, y, listW, rowH, isSel and "sel" or nil, clock, e)
    local lw = g.big and 190 or 150
    local sc = C.bigScale("caps", r.label, lw, 1)
    Bigfont.print("caps", r.label, x + 14, y + floor((rowH - 14 * sc) / 2), isSel and GOLD or WHITE,
      { scale = sc, shadow = true })
    local vx = x + 14 + lw + 6
    local vw = listW - (vx - x) - 12
    local cy = y + floor((rowH - 16) / 2)
    if r.id == "muted" or r.id == "music_in_race" then
      local on = r.value == true
      toggle(vx, cy + 1, on, 40)
      local onColour = r.id == "muted" and C.RED or C.GREEN
      PixelFont.print(on and "ON" or "OFF", vx + 50, cy + 5, on and onColour or DIM, 1, true)
    elseif r.id == "back" then
      if isSel then
        Ui.chevrons(vx, y + floor((rowH - 11) / 2), 11, 2, C.YELLOW, -1)
      end
    else
      local bx = vx + floor((vw - barW - 30) / 2)
      volumeBar(bx, cy, r.value or 0, isSel, muted, clock)
      Bigfont.printRight("numi", tostring(r.value or 0), x + listW - 12, cy + 3, muted and DIM or WHITE,
        { outline = false, shadow = true })
      if isSel then
        C.arrow(bx - 12, cy + 4, "l", 4, GOLD)
        C.arrow(bx + barW + 6, cy + 4, "r", 4, GOLD)
      end
    end
    if isSel then chevronMark(x - 26 + 6, y, rowH, clock) end
  end
  if muted then
    local label = "MUTED"
    local pw = PixelFont.width(label) + 14
    love.graphics.setColor(0.5, 0.08, 0.1, 0.95)
    Ui.slant(L.w - pw - 24, g.hdr + 12, pw, 13, 4)
    PixelFont.print(label, L.w - pw - 17, g.hdr + 15, WHITE, 1, true)
  end
end

return Menus
