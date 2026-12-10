-- Small arcade UI toolkit shared by the HUD and the screens: bevelled panels, helmet chips,
-- chevron banners. Everything draws at the logical resolution with whole-pixel geometry.
local PixelFont = require("src.render.pixelfont")
local Bikes = require("src.render.bikes")

local Ui = {}

Ui.NAVY = { 0.05, 0.07, 0.14 }
Ui.GOLD = { 1, 0.82, 0.2, 1 }
Ui.WHITE = { 1, 1, 1, 1 }
Ui.DIM = { 0.66, 0.7, 0.8, 1 }
Ui.RED = { 1, 0.32, 0.26, 1 }
Ui.GREEN = { 0.4, 1, 0.5, 1 }
Ui.YELLOW = { 1, 0.86, 0.25, 1 }
Ui.CYAN = { 0.45, 0.9, 1, 1 }

local floor = math.floor

local function rect(x, y, w, h) love.graphics.rectangle("fill", floor(x), floor(y), floor(w), floor(h)) end
Ui.rect = rect

-- Dark panel with a 1 px light top edge and dark bottom edge (cheap bevel) and optional accent.
function Ui.panel(x, y, w, h, alpha, accent)
  local n = Ui.NAVY
  love.graphics.setColor(n[1], n[2], n[3], alpha or 0.82)
  rect(x, y, w, h)
  love.graphics.setColor(1, 1, 1, 0.14)
  rect(x, y, w, 1)
  love.graphics.setColor(0, 0, 0, 0.45)
  rect(x, y + h - 1, w, 1)
  if accent then
    love.graphics.setColor(accent[1], accent[2], accent[3], 1)
    rect(x, y, 2, h)
  end
end

-- Helmet-colour chip with a centred digit/label (dark text on light colours).
function Ui.chip(x, y, w, h, colorName, label, scale)
  local c = Bikes.HELMETS[colorName] or Ui.WHITE
  love.graphics.setColor(0, 0, 0, 0.8)
  rect(x - 1, y - 1, w + 2, h + 2)
  love.graphics.setColor(c[1], c[2], c[3], 1)
  rect(x, y, w, h)
  love.graphics.setColor(1, 1, 1, 0.35)
  rect(x, y, w, 1)
  love.graphics.setColor(0, 0, 0, 0.25)
  rect(x, y + h - 1, w, 1)
  if label then
    scale = scale or 1
    local dark = (colorName == "white" or colorName == "yellow")
    local tc = dark and { 0.08, 0.08, 0.14, 1 } or { 1, 1, 1, 1 }
    local tw = PixelFont.width(label, scale)
    PixelFont.print(label, x + floor((w - tw) / 2), y + floor((h - 7 * scale) / 2), tc, scale, false)
  end
end

-- Wide banner with chevron ends and a coloured core, text centred (referee messages, GO, etc.).
function Ui.banner(cx, y, w, h, color, alpha)
  local n = Ui.NAVY
  love.graphics.setColor(n[1], n[2], n[3], (alpha or 0.88))
  rect(cx - w / 2, y, w, h)
  love.graphics.setColor(color[1], color[2], color[3], alpha or 1)
  rect(cx - w / 2, y, w, 2)
  rect(cx - w / 2, y + h - 2, w, 2)
  for i = 0, 3 do -- chevrons at both ends
    rect(cx - w / 2 - 6 - i * 4, y + i, 3, h - 2 * i)
    rect(cx + w / 2 + 3 + i * 4, y + i, 3, h - 2 * i)
  end
end

return Ui
