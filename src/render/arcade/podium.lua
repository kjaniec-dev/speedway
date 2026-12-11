-- PODIUM and REMATCH (G3 stream E): the reworked final screen. Podium steps carrying the finishing riders'
-- helmets, a trophy, confetti, record banners (env.podiumRecords) and a compact points table; after the podium the
-- REMATCH menu (RACE AGAIN / CHANGE SETUP / LEAVE, with the per-seat confirmation countdown) is drawn over the
-- settled podium. Reads env.session (a finished Session; its competition gives the standings), m.podium, m.menu.
-- No keyboard prompts: A and B only.
local PixelFont = require("src.render.pixelfont")
local Bigfont = require("src.render.bigfont")
local Ui = require("src.render.ui")
local Tween = require("src.render.tween")
local Icons = require("src.render.icons")
local Present = require("src.render.present")
local Format = require("src.render.format")
local C = require("src.render.arcade.common")

local Podium = {}

local floor, min, max, sin = math.floor, math.min, math.max, math.sin
local GOLD, WHITE, DIM, INK = C.GOLD, C.WHITE, C.DIM, C.INK
local rect = Ui.rect

local RANK = { { 1, 0.84, 0.22 }, { 0.82, 0.86, 0.94 }, { 0.86, 0.55, 0.28 }, { 0.4, 0.46, 0.6 } }
local CONFETTI = { { 0.93, 0.25, 0.2 }, { 0.18, 0.45, 0.94 }, { 0.95, 0.96, 0.98 }, { 1, 0.86, 0.14 } }

local function humanCount(rows)
  local n = 0
  for _, r in ipairs(rows) do if r.human then n = n + 1 end end
  return n
end

local function label(row, humans) return row.human and Present.humanLabel(row.slot, humans) or row.name end

-- Bounded stateless confetti (closed form of the clock): no allocation.
local function confetti(L, t, clock, top, count)
  local fade = Tween.progress(t, 0.9, 0.5)
  if fade <= 0 then return end
  for i = 1, count do
    local h1, h2, h3 = Tween.hash(i), Tween.hash(i + 100), Tween.hash(i + 200)
    local span = L.h - top + 20
    local y = top - 10 + (clock * (26 + 44 * h3) + h2 * span) % span
    local x = h1 * L.w + sin(clock * (1.5 + 2 * h2) + i) * 12
    local c = CONFETTI[i % 4 + 1]
    local flip = floor(clock * (3 + 4 * h3) + i) % 2 == 0
    love.graphics.setColor(c[1], c[2], c[3], 0.85 * fade)
    if flip then rect(x, y, 3, 2) else rect(x, y, 2, 3) end
  end
end

-- A slanted gold banner for one new record: chip, kind, time and rank. Returns nothing.
local function recordBanner(_g, x, y, w, h, rec, e, clock)
  local flash = (floor(clock * 3) % 2 == 0)
  love.graphics.setColor(0, 0, 0, 0.85 * e)
  Ui.slant(x - 1, y - 1, w + 2, h + 2, 6)
  C.gradient(x, y, w, h, flash and { 0.95, 0.72, 0.12 } or { 0.85, 0.6, 0.08 }, { 0.4, 0.26, 0.02 }, e)
  love.graphics.setColor(1, 0.95, 0.6, e)
  rect(x + 3, y, w - 3, 1)
  Ui.chip(x + 12, y + 3, 14, h - 6, rec.colour or "red", nil)
  local kind = rec.kind == "lap" and "BEST LAP" or "BEST HEAT"
  local tx = x + 34
  PixelFont.print("NEW RECORD", tx, y + 3, flash and WHITE or { 1, 0.95, 0.6, 1 }, 1, true)
  local rank = rec.rank == 1 and "NEW BEST" or ("RANK " .. tostring(rec.rank))
  PixelFont.print(kind .. " - " .. rank, tx, y + h - 10, { 1, 0.95, 0.8, 1 }, 1, true)
  Bigfont.printRight("numi", C.fmtMs(rec.ms or 0), x + w - 12, y + floor((h - 11) / 2), WHITE,
    { outline = false, shadow = true })
end

local function winnerBanner(L, g, t, rows, humans)
  local winners = {}
  for _, r in ipairs(rows) do if r.pos == 1 then winners[#winners + 1] = r end end
  local text
  if #winners == 1 and winners[1].human and humans == 1 then
    text = "YOU WIN!"
  else
    local names = {}
    for _, r in ipairs(winners) do names[#names + 1] = label(r, humans) end
    text = (#winners > 1 and "SHARED WIN " or "WINNER ") .. table.concat(names, " / ")
  end
  local by = g.top + (g.big and 4 or 3)
  local bsc = C.bigScale("capsi", text, L.w - 150, g.big and 2 or 1)
  local bw = Bigfont.width("capsi", text, bsc) + 64
  local bh = 14 * bsc + 10
  local e = Tween.outBack(Tween.progress(t, 0.15, 0.4))
  local bxw = floor(bw * max(0.05, e))
  local bx = floor(L.w / 2 - bxw / 2)
  love.graphics.setColor(0, 0, 0, 0.85)
  Ui.slant(bx - 2, by - 2, bxw + 4, bh + 4, 8)
  C.gradient(bx, by, bxw, bh, { 0.75, 0.55, 0.06 }, { 0.3, 0.2, 0.02 }, 1)
  love.graphics.setColor(1, 0.95, 0.6, 1)
  rect(bx, by, bxw, 2)
  rect(bx, by + bh - 2, bxw, 2)
  if e > 0.95 then
    local flash = floor(t * 5) % 2 == 0
    Bigfont.printCentered("capsi", text, L.w / 2, by + 5, flash and WHITE or { 1, 0.95, 0.6, 1 }, { scale = bsc })
    local ts = g.big and 2 or 1
    Icons.draw("trophy", bx - 15 * ts - 6, by + floor((bh - 15 * ts) / 2), ts)
    Icons.draw("trophy", bx + bxw + 6, by + floor((bh - 15 * ts) / 2), ts)
  end
  return by + bh
end

-- The steps. Returns the y of the floor line.
local function steps(L, g, t, clock, rows, humans, top, floorY, unit)
  local cols = Present.podium(rows)
  local n = max(1, #cols)
  local colW = floor((L.w - 2 * g.m) / n)
  local hs = g.big and 3 or 2
  -- a spotlight cone on the winner's step
  love.graphics.setBlendMode("add")
  for k, col in ipairs(cols) do
    if col.place == 1 then
      local cx = g.m + (k - 1) * colW + floor(colW / 2)
      local fade = Tween.progress(t, 0.5, 0.5)
      love.graphics.setColor(1, 0.9, 0.5, 0.07 * fade)
      love.graphics.polygon("fill", cx - 6, top, cx + 6, top, cx + colW * 0.55, floorY, cx - colW * 0.55, floorY)
      love.graphics.setColor(1, 0.95, 0.7, 0.05 * fade)
      love.graphics.polygon("fill", cx - 3, top, cx + 3, top, cx + colW * 0.3, floorY, cx - colW * 0.3, floorY)
    end
  end
  love.graphics.setBlendMode("alpha")
  for k, col in ipairs(cols) do
    local row = col.row
    local cx = g.m + (k - 1) * colW
    local stepH = col.step * unit + (col.step > 0 and 14 or 6)
    local delay = col.place == 1 and 0.4 or (col.place == 4 and 0 or 0.15)
    local rise = Tween.outBack(Tween.progress(t, 0.3 + delay, 0.45))
    local sy = floorY - stepH * rise
    local sw = colW - 10
    local sx = cx + 5
    local c0 = RANK[min(4, col.place)]
    love.graphics.setColor(0, 0, 0, 0.85)
    rect(sx - 1, sy - 1, sw + 2, floorY - sy + 2)
    C.gradient(sx, sy, sw, floorY - sy, { min(1, c0[1] + 0.12), min(1, c0[2] + 0.12), min(1, c0[3] + 0.12) },
      { c0[1] * 0.45, c0[2] * 0.45, c0[3] * 0.45 }, 1)
    love.graphics.setColor(1, 1, 1, 0.5)
    rect(sx, sy, sw, 1)
    if col.place == 1 then -- a lit stripe on the winner's step
      love.graphics.setColor(1, 1, 1, 0.12)
      Ui.slant(sx + 6, sy + 2, 10, floorY - sy - 3, 8)
    end
    if floorY - sy > 22 then
      Bigfont.printCentered("numi", Format.place(col.place, row.tied), sx + sw / 2, sy + 6,
        { 0.08, 0.09, 0.18, 1 }, { outline = false, shadow = false, scale = g.big and 2 or 1 })
    end
    -- helmet and name on top of the step
    local hh = 11 * hs
    local bounce = (col.place == 1 and Tween.progress(t, 0.9, 5) > 0) and floor(math.abs(sin(clock * 4)) * 4) or 0
    local hy = sy - hh - 4 - bounce
    Icons.helmet(floor(sx + sw / 2 - 13 * hs / 2), hy, C.helmet(row.color), hs)
    local name = label(row, humans)
    local nsc = C.bigScale("caps", name:sub(1, 8), sw - 4, 1)
    Bigfont.printCentered("caps", name:sub(1, 8), sx + sw / 2, hy - 16 * nsc, row.human and GOLD or WHITE,
      { shadow = true, scale = nsc })
  end
  love.graphics.setColor(0, 0, 0, 0.8)
  rect(g.m, floorY, L.w - 2 * g.m, 3)
  return floorY + 3
end

local function pointsTable(L, g, t, rows, humans, y, h)
  local fade = Tween.progress(t, 0.9, 0.3)
  if fade <= 0 then return end
  local x0, w = g.m, L.w - 2 * g.m
  local rh = floor((h - 10) / 4)
  rh = min(rh, g.big and 22 or 16)
  local cPts, cWins = x0 + w - (g.big and 150 or 100), x0 + w - (g.big and 96 or 56)
  local cPl = x0 + w - (g.big and 250 or 200)
  PixelFont.print("PLACES 1-2-3-4", cPl, y, { DIM[1], DIM[2], DIM[3], fade }, 1, false)
  PixelFont.print("PTS", cPts, y, { DIM[1], DIM[2], DIM[3], fade }, 1, false)
  PixelFont.print("WINS", cWins, y, { DIM[1], DIM[2], DIM[3], fade }, 1, false)
  y = y + 10
  for _, r in ipairs(rows) do
    C.panel(x0, y, w, rh - 2, 0.85 * fade, nil, {
      frame = r.human and { 1, 0.82, 0.2, 0.8 * fade } or { 0.3, 0.35, 0.5, 0.5 * fade },
    })
    Icons.helmet(x0 + 6, y + floor((rh - 2 - 11) / 2), C.helmet(r.color), 1)
    local ty = y + floor((rh - 2 - 7) / 2)
    PixelFont.print(Format.place(r.pos, r.tied) .. "  " .. label(r, humans), x0 + 26, ty,
      r.human and { GOLD[1], GOLD[2], GOLD[3], fade } or { 1, 1, 1, fade }, 1, false)
    local pl = r.places or {}
    PixelFont.print((pl[1] or 0) .. "-" .. (pl[2] or 0) .. "-" .. (pl[3] or 0) .. "-" .. (pl[4] or 0), cPl, ty,
      { 1, 1, 1, fade }, 1, false)
    PixelFont.print(tostring(r.points), cPts, ty, { GOLD[1], GOLD[2], GOLD[3], fade }, 1, false)
    PixelFont.print(tostring(r.wins), cWins, ty, { 1, 1, 1, fade }, 1, false)
    y = y + rh
  end
end

-- REMATCH menu ------------------------------------------------------------------------------------

local REMATCH_ROWS = {
  { "RACE AGAIN", "SAME SEATS, SAME SETUP, NEW SEED" },
  { "CHANGE SETUP", "BACK TO RACE SELECT" },
  { "LEAVE", "BACK TO THE TITLE" },
}

local function rematchMenu(_L, g, m, t, clock, x, y, w, h)
  local conf = m.menu.rematchConfirm
  local e = Tween.outCubic(Tween.progress(t, 0, 0.25))
  C.panel(x, y, w, h, 0.95 * e, nil, { top = { 0.17, 0.21, 0.42 }, bot = { 0.04, 0.05, 0.13 },
    frame = { 1, 0.82, 0.2, e } })
  love.graphics.setColor(GOLD[1], GOLD[2], GOLD[3], e)
  rect(x, y, w, 3)
  if conf then
    -- waiting for the other seats to confirm
    Bigfont.printCentered("capsi", "RACE AGAIN?", x + w / 2, y + 9, { 1, 0.9, 0.35, e }, { scale = 1 })
    PixelFont.printCentered("OTHER PLAYERS: PRESS A TO JOIN THE NEXT RACE", x + w / 2, y + 28, { 0.85, 0.9, 1, e }, 1,
      true)
    local list = {}
    for slot = 1, 4 do if conf[slot] then list[#list + 1] = slot end end
    local ry = y + 44
    local rh = min(g.big and 26 or 20, floor((h - 54) / max(1, #list)))
    local cd = m.cfg and m.cfg.rematch and m.cfg.rematch.confirm or 5
    for _, slot in ipairs(list) do
      local left = conf[slot]
      local cx = x + 16
      Ui.chip(cx, ry + 1, 20, rh - 4, C.SLOT_COLOR[slot], "P" .. slot)
      local pressCol = (floor(clock * 3) % 2 == 0) and GOLD or WHITE
      PixelFont.print("PRESS A", cx + 30, ry + floor((rh - 4 - 7) / 2) + 1, pressCol, 1, true)
      C.bar(cx + 100, ry + floor((rh - 4 - 8) / 2) + 1, w - 100 - 70, 8, left / cd, GOLD, 1)
      Bigfont.printRight("numi", tostring(C.secs(left)), x + w - 16, ry + floor((rh - 4 - 11) / 2) + 1, WHITE,
        { outline = false, shadow = true })
      ry = ry + rh
    end
    return
  end
  if g.big then Bigfont.printCentered("capsi", "NEXT RACE", x + w / 2, y + 9, { 1, 0.9, 0.35, e }, { scale = 1 }) end
  local sel = m.menu.rematchSel or 1
  local ry = y + (g.big and 30 or 7)
  local rh = floor((h - (g.big and 36 or 10)) / 3)
  for i = 1, 3 do
    local isSel = i == sel
    local rowTop = ry + (i - 1) * rh
    local plateH = rh - 4
    if isSel then
      local fr = C.selectFrame(clock)
      C.panel(x + 10, rowTop, w - 20, plateH, 0.95 * e, nil, { top = { 0.3, 0.34, 0.6 }, bot = { 0.08, 0.1, 0.24 },
        frame = fr })
      Ui.chevrons(x + 16 + floor((clock * 6) % 3), rowTop + floor((plateH - 11) / 2), 11, 2, C.YELLOW, 1)
    else
      C.panel(x + 10, rowTop, w - 20, plateH, 0.8 * e, nil, { top = { 0.1, 0.12, 0.22 }, bot = { 0.04, 0.05, 0.1 },
        frame = { 0.25, 0.3, 0.45, 0.5 } })
    end
    local r = REMATCH_ROWS[i]
    local sc = C.bigScale("caps", r[1], floor(w * 0.5), 1)
    local nameCol = isSel and GOLD or (i == 3 and { 0.8, 0.85, 1, 1 } or WHITE)
    Bigfont.print("caps", r[1], x + 40, rowTop + (g.big and 5 or 3), nameCol, { scale = sc, shadow = true })
    C.text(r[2], x + 40, rowTop + plateH - (g.big and 14 or 10), DIM, 1, w - 60, true)
  end
end

-- Entry -------------------------------------------------------------------------------------------

function Podium.draw(L, g, m, env, clock)
  local rematch = m.state == "rematch"
  local t = rematch and 99 or (m.podium and m.podium.t or m.t or 0)
  local session = env and env.session
  local accent = (session and C.PROFILE_COLORS[session.profileId]) or WHITE
  local sub
  local rows, humans = {}, 0
  if session and session.comp then
    rows = Present.standingsRows(session.comp)
    humans = humanCount(rows)
    local heats = session.comp.heats
    local pname = session.profile and session.profile.name or "ARCADE"
    sub = pname .. " - " .. heats .. (heats == 1 and " HEAT" or " HEATS")
  end
  C.header(L, g, rematch and 99 or t, clock, "FINAL RESULT", sub, accent)
  confetti(L, t, clock, g.top + 4, g.big and 46 or 30)
  -- footer
  local items
  if rematch then
    local sel = m.menu.rematchSel or 1
    if m.menu.rematchConfirm then
      items = { { btn = "A", text = "JOIN THE RACE" }, { btn = "B", text = "HOST: CANCEL" } }
    else
      items = { { stick = "ud", text = "CHOOSE" }, { btn = "A", text = sel == 1 and "RACE AGAIN" or "SELECT" },
        { btn = "B", text = "CHANGE SETUP" } }
    end
  elseif m.podium and m.podium.canContinue then
    items = (floor(clock * 2.5) % 2 == 0) and { { btn = "A", text = "PRESS A FOR REMATCH" } } or nil
  else
    items = nil
  end
  C.footer(L, g, items, clock, 1)
  if #rows == 0 then
    C.textCentered("NO RESULT", L.w / 2, floor(L.h / 2), DIM, g.ts, nil, true)
    return
  end
  local bannerBottom = winnerBanner(L, g, t, rows, humans)
  local top = bannerBottom + (g.big and 14 or 10)
  -- the lower block (table + record banners, or the rematch menu) has a fixed height, so the floor line is the
  -- same in PODIUM and REMATCH and the steps use all the room above it
  local bh = g.big and 28 or 22
  local rh = g.big and 22 or 16
  local lowerH = 10 + 4 * rh + bh + 8
  local floorY = g.bottom - lowerH - (g.big and 14 or 10)
  local headroom = (g.big and 36 or 28) + (g.big and 22 or 16) + 14
  local unit = max(12, min(g.big and 44 or 30, floor((floorY - top - headroom) / 3)))
  local below = steps(L, g, t, clock, rows, humans, top, floorY, unit) + (g.big and 8 or 6)
  local areaH = g.bottom - below - (g.big and 6 or 4)
  if rematch then
    -- the menu replaces the table and the record banners
    local w = min(L.w - 2 * g.m, g.big and 460 or 380)
    rematchMenu(L, g, m, m.t or 0, clock, floor((L.w - w) / 2), below, w, areaH)
    return
  end
  local recs = env and env.podiumRecords
  local nrec = recs and min(2, #recs) or 0
  pointsTable(L, g, t, rows, humans, below, 10 + 4 * rh + 6)
  if nrec > 0 then
    local gap = g.big and 12 or 8
    local bw = nrec == 1 and floor((L.w - 2 * g.m) * 0.55) or floor((L.w - 2 * g.m - gap) / 2)
    local x0 = nrec == 1 and floor((L.w - bw) / 2) or g.m
    local by = below + 10 + 4 * rh + 4
    for i = 1, nrec do
      local e = Tween.outCubic(Tween.progress(t, 1.2 + 0.25 * i, 0.35))
      if e > 0 then
        local x = x0 + (i - 1) * (bw + gap) - floor((1 - e) * L.w * 0.5)
        recordBanner(g, x, by, bw, bh, recs[i], e, clock)
      end
    end
  end
  local _ = INK
end

return Podium
