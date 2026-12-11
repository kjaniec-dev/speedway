-- JOIN screen (G3 stream E): four seat cards, helmet pop-in on join (seats[i].joinT), A JOIN / B LEAVE, host
-- marker and the auto-start countdown. Reads m.seats, m.host, m.t and m.cfg.join; the only non-public field
-- read is m.x.joinAuto (JOIN entered from attract auto-advances, entered by B from MODE it does not).
local PixelFont = require("src.render.pixelfont")
local Bigfont = require("src.render.bigfont")
local Ui = require("src.render.ui")
local Tween = require("src.render.tween")
local Icons = require("src.render.icons")
local C = require("src.render.arcade.common")

local Join = {}

local floor, min, max, sin = math.floor, math.min, math.max, math.sin
local GOLD, WHITE, DIM, INK = C.GOLD, C.WHITE, C.DIM, C.INK
local rect = Ui.rect

local SILHOUETTE = { 0.12, 0.15, 0.28 }

-- Seconds until the machine leaves JOIN by itself, or nil when it waits for the host.
function Join.countdown(m)
  if not m.host then return nil end
  local auto = m.joinAuto
  if auto == nil then auto = (m.x == nil) or (m.x.joinAuto ~= false) end
  if not auto then return nil end
  local j = m.cfg and m.cfg.join or { window = 4, max = 8 }
  local since = m.t or 0
  for slot = 1, 4 do
    local s = m.seats[slot]
    if s.joined and (s.joinT or 0) < since then since = s.joinT or 0 end
  end
  return max(0, min(j.window - since, j.max - (m.t or 0)))
end

local function seatCard(g, m, slot, x, y, w, h, t, clock, count)
  local s = m.seats[slot]
  local colour = C.SLOT_COLOR[slot]
  local hc = C.helmet(colour)
  local joined = s.joined
  local e = Tween.outCubic(Tween.progress(t, 0.04 * slot, 0.3))
  if e <= 0 then return end
  y = y + floor((1 - e) * 50)
  -- plate
  local frame = joined and { hc[1], hc[2], hc[3], 1 } or { 0.3, 0.35, 0.52, 0.7 }
  local top = joined and { 0.2 + hc[1] * 0.12, 0.24 + hc[2] * 0.12, 0.45 + hc[3] * 0.12 } or { 0.1, 0.12, 0.22 }
  C.panel(x, y, w, h, 0.95 * e, nil, { top = top, bot = { 0.04, 0.05, 0.12 }, frame = frame })
  -- header tab with the player number on a helmet-colour plate
  local th = g.big and 24 or 20
  C.gradient(x + 2, y + 2, w - 4, th, { min(1, hc[1] + 0.1), min(1, hc[2] + 0.1), min(1, hc[3] + 0.1) },
    { hc[1] * 0.6, hc[2] * 0.6, hc[3] * 0.6 }, joined and 1 or 0.45)
  love.graphics.setColor(1, 1, 1, 0.4)
  rect(x + 2, y + 2, w - 4, 1)
  local dark = Ui.isLight(colour)
  local label = "PLAYER " .. slot
  local sc = C.bigScale("caps", label, w - 12, 1)
  Bigfont.printCentered("caps", label, x + w / 2, y + 2 + floor((th - 14 * sc) / 2), dark and INK or WHITE,
    { outline = (not dark) and { 0.03, 0.04, 0.09, 1 } or false, shadow = false, scale = sc })
  -- art zone
  local zoneTop = y + th + 6
  local zoneH = h - th - (g.big and 70 or 58)
  local hs = g.big and 6 or 5
  local hw, hh = 13 * hs, 11 * hs
  local cx = x + floor(w / 2)
  local cy = zoneTop + floor(zoneH / 2)
  if joined then
    local jt = s.joinT or 0
    local k = Tween.outBack(Tween.progress(jt, 0, 0.35))
    -- sparks fly out when the seat has just joined
    if jt < 0.55 then
      local rr = 12 + jt * 150
      for i = 0, 7 do
        local ang = i * 0.7854 + 0.3
        love.graphics.setColor(1, 1, 0.9, 0.9 * (1 - jt / 0.55))
        rect(cx + math.cos(ang) * rr * 1.3, cy + math.sin(ang) * rr, 3, 3)
      end
    end
    -- spotlight under the helmet
    for i = 0, 3 do
      love.graphics.setColor(hc[1], hc[2], hc[3], 0.07)
      rect(cx - floor(hw * (0.9 - i * 0.12)), cy + floor(hh / 2) - 2 + i * 2, floor(hw * (1.8 - i * 0.24)), 4)
    end
    local bob = floor(sin(clock * 3 + slot) * 1.5)
    love.graphics.push()
    love.graphics.translate(cx, cy + bob)
    love.graphics.scale(max(0.05, k), max(0.05, k))
    Icons.helmet(-floor(hw / 2), -floor(hh / 2), hc, hs)
    love.graphics.pop()
  else
    Icons.helmet(cx - floor(hw / 2), cy - floor(hh / 2), SILHOUETTE, hs)
  end
  -- status lines under the art
  local by = y + h - (g.big and 62 or 52)
  if joined then
    local id = slot == m.host and "HOST" or "READY"
    local idc = slot == m.host and GOLD or C.GREEN
    local tag = count == 1 and "YOU" or ("P" .. slot)
    Bigfont.printCentered("capsi", tag, cx, by, WHITE, { scale = 1 })
    -- host marker: a gold plate with a star
    local bw = PixelFont.width(id) + (slot == m.host and 24 or 12)
    local bx = cx - floor(bw / 2)
    local byy = by + 22
    love.graphics.setColor(0, 0, 0, 0.8)
    Ui.slant(bx - 1, byy - 1, bw + 2, 14, 3)
    love.graphics.setColor(idc[1], idc[2], idc[3], 1)
    Ui.slant(bx, byy, bw, 12, 3)
    if slot == m.host then
      Icons.draw("star", bx + 3, byy - 1, 1)
      PixelFont.print(id, bx + 21, byy + 2, INK, 1, false)
    else
      PixelFont.print(id, bx + 6, byy + 2, INK, 1, false)
    end
    local ai = sin(clock * 4 + slot) * 0 -- keep the plate steady
    local _ = ai
  else
    local blink = (clock * 1.8 + slot * 0.2) % 1 < 0.65
    local bs = g.big and 1 or 1
    if blink then
      C.button(cx - 6 - PixelFont.width("JOIN") / 2 - 3, by - 1, "A", bs)
      PixelFont.print("JOIN", cx - PixelFont.width("JOIN") / 2 + 12, by + 3, WHITE, 1, true)
    end
    C.textCentered("AI WILL RIDE", cx, by + 22, { 0.55, 0.6, 0.75, 1 }, 1, w - 8, true)
  end
end

function Join.draw(L, g, m, _env, clock)
  local t = m.t or 0
  local count = 0
  for slot = 1, 4 do if m.seats[slot].joined then count = count + 1 end end
  C.header(L, g, t, clock, "JOIN THE RACE", "PRESS A ON YOUR STATION TO TAKE A SEAT", GOLD)
  C.footer(L, g, { { btn = "A", text = "JOIN" }, { btn = "B", text = "LEAVE" } }, clock, 1)
  local mx = g.m
  local gap = g.big and 12 or 8
  local cw = floor((L.w - 2 * mx - 3 * gap) / 4)
  local top = g.top + (g.big and 12 or 8)
  local infoH = g.big and 62 or 50
  local ch = g.bottom - top - infoH - (g.big and 22 or 16)
  for slot = 1, 4 do
    seatCard(g, m, slot, mx + (slot - 1) * (cw + gap), top, cw, ch, t, clock, count)
  end
  -- info strip: mode, AI fill, countdown or host hint
  local iy = top + ch + (g.big and 10 or 8)
  local iw = L.w - 2 * mx
  C.panel(mx, iy, iw, infoH, 0.93, nil, { frame = { 0.35, 0.4, 0.58, 0.8 } })
  local what, sub
  if count == 0 then
    what, sub = "NO PLAYERS YET", "PRESS A TO JOIN"
  elseif count == 1 then
    what, sub = "1 PLAYER", "SINGLE PLAYER - THE AI RIDES THE OTHER " .. (4 - count) .. " BIKES"
  else
    local ai = 4 - count
    what, sub = count .. " PLAYERS", "LOCAL MULTIPLAYER - THE AI RIDES " .. ai .. (ai == 1 and " BIKE" or " BIKES")
  end
  local sc = C.bigScale("capsi", what, floor(iw * 0.4), 1)
  Bigfont.print("capsi", what, mx + 12, iy + 8, GOLD, { scale = sc })
  C.text(sub, mx + 12, iy + infoH - (g.big and 20 or 17), { 0.8, 0.85, 1, 1 }, 1, floor(iw * 0.6) - 16, true)
  local rx = mx + iw - 12
  local rem = Join.countdown(m)
  if count == 0 then
    C.textRight("WAITING FOR A PLAYER", rx, iy + floor((infoH - 7) / 2), DIM, 1, true)
  else
    C.textRight("HOST P" .. tostring(m.host) .. ": PRESS A TO CONTINUE", rx, iy + (g.big and 10 or 8), GOLD, 1, true)
    if rem then
      local txt = "OR AUTO START IN " .. C.secs(rem)
      C.textRight(txt, rx, iy + (g.big and 24 or 20), WHITE, 1, true)
      local j = m.cfg and m.cfg.join or { window = 4 }
      C.bar(rx - 150, iy + infoH - (g.big and 16 or 13), 150, 6, 1 - Tween.clamp01(rem / max(0.1, j.window)), GOLD, 1)
    else
      C.textRight("B LEAVES YOUR SEAT", rx, iy + (g.big and 24 or 20), DIM, 1, true)
    end
  end
end

return Join
