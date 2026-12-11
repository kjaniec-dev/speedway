-- Arcade UI toolkit shared by the race HUD and the screens: bevelled gradient panels, slanted
-- (italic-feel) plates, helmet chips, striped hazard borders, the SPEEDWAY '96 logo lockup and the
-- pre-rendered screen backdrop. Everything draws at the logical resolution with whole-pixel geometry.
local PixelFont = require("src.render.pixelfont")
local Bigfont = require("src.render.bigfont")
local Bikes = require("src.render.bikes")

local Ui = {}

Ui.NAVY = { 0.05, 0.07, 0.14 }
Ui.NAVY_HI = { 0.13, 0.18, 0.34 } -- lit top of a panel
Ui.NAVY_LO = { 0.03, 0.04, 0.10 } -- shaded bottom
Ui.GOLD = { 1, 0.82, 0.2, 1 }
Ui.WHITE = { 1, 1, 1, 1 }
Ui.DIM = { 0.66, 0.7, 0.8, 1 }
Ui.RED = { 1, 0.32, 0.26, 1 }
Ui.GREEN = { 0.4, 1, 0.5, 1 }
Ui.YELLOW = { 1, 0.86, 0.25, 1 }
Ui.CYAN = { 0.45, 0.9, 1, 1 }
Ui.ORANGE = { 1, 0.6, 0.2, 1 }
Ui.INK = { 0.06, 0.06, 0.1, 1 } -- dark text on light plates

-- Decision / banner colour names (see render/banners.lua) -> colours.
Ui.NAMED = {
  red = Ui.RED, yellow = Ui.YELLOW, orange = Ui.ORANGE, cyan = Ui.CYAN, dim = Ui.DIM, white = Ui.WHITE,
  gold = Ui.GOLD, green = Ui.GREEN,
}

function Ui.named(name) return Ui.NAMED[name] or Ui.WHITE end

local floor = math.floor

local function rect(x, y, w, h) love.graphics.rectangle("fill", floor(x), floor(y), floor(w), floor(h)) end
Ui.rect = rect

local function mix(a, b, t)
  return a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t
end
Ui.mix = mix

-- Vertical gradient in 2 px bands from colour `top` to `bot` (alpha multiplied by `alpha`).
function Ui.gradient(x, y, w, h, top, bot, alpha)
  alpha = alpha or 1
  x, y, w, h = floor(x), floor(y), floor(w), floor(h)
  local band = 2
  local n = math.max(1, math.ceil(h / band))
  for i = 0, n - 1 do
    local r, g, b = mix(top, bot, n > 1 and i / (n - 1) or 0)
    love.graphics.setColor(r, g, b, alpha)
    local bh = math.min(band, h - i * band)
    love.graphics.rectangle("fill", x, y + i * band, w, bh)
  end
end

-- Parallelogram: rows are shifted right by up to `slant` px at the top (italic feel).
function Ui.slant(x, y, w, h, slant)
  x, y, w, h = floor(x), floor(y), floor(w), floor(h)
  for r = 0, h - 1 do
    local off = floor((h - 1 - r) * slant / math.max(1, h - 1) + 0.5)
    love.graphics.rectangle("fill", x + off, y + r, w, 1)
  end
end

-- Bevelled gradient panel: lit top edge and left edge, dark bottom and right edge, optional accent
-- colour strip on the left (or `accentTop` on top). opts: top, bot (gradient colours), alpha, accent,
-- edge (light edge alpha), frame (outer 1 px frame colour).
function Ui.panel(x, y, w, h, alpha, accent, opts)
  opts = opts or {}
  x, y, w, h = floor(x), floor(y), floor(w), floor(h)
  Ui.gradient(x, y, w, h, opts.top or Ui.NAVY_HI, opts.bot or Ui.NAVY_LO, alpha or 0.88)
  love.graphics.setColor(1, 1, 1, opts.edge or 0.2)
  rect(x, y, w, 1)
  rect(x, y, 1, h)
  love.graphics.setColor(0, 0, 0, 0.5)
  rect(x, y + h - 1, w, 1)
  rect(x + w - 1, y, 1, h)
  if opts.frame then
    local f = opts.frame
    love.graphics.setColor(f[1], f[2], f[3], f[4] or 1)
    love.graphics.rectangle("line", x + 0.5, y + 0.5, w - 1, h - 1)
  end
  if accent then
    love.graphics.setColor(accent[1], accent[2], accent[3], 1)
    rect(x, y, 2, h)
  end
end

-- Helmet-colour chip with a centred label (dark text on light colours). scale 1 = 5x7 font.
function Ui.chip(x, y, w, h, colorName, label, scale)
  local c = Bikes.HELMETS[colorName] or Ui.WHITE
  love.graphics.setColor(0, 0, 0, 0.8)
  rect(x - 1, y - 1, w + 2, h + 2)
  Ui.gradient(x, y, w, h, { math.min(1, c[1] + 0.12), math.min(1, c[2] + 0.12), math.min(1, c[3] + 0.12) },
    { c[1] * 0.72, c[2] * 0.72, c[3] * 0.72 }, 1)
  love.graphics.setColor(1, 1, 1, 0.4)
  rect(x, y, w, 1)
  love.graphics.setColor(0, 0, 0, 0.3)
  rect(x, y + h - 1, w, 1)
  if label then
    scale = scale or 1
    local dark = (colorName == "white" or colorName == "yellow")
    local tc = dark and { 0.08, 0.08, 0.14, 1 } or { 1, 1, 1, 1 }
    local tw = PixelFont.width(label, scale)
    PixelFont.print(label, x + floor((w - tw) / 2), y + floor((h - 7 * scale) / 2), tc, scale, false)
  end
end

-- True for the helmet colours that need dark text.
function Ui.isLight(colorName) return colorName == "white" or colorName == "yellow" end

-- Chip with a big numeral (the position in a race HUD card, rank on the screens).
function Ui.numChip(x, y, w, h, colorName, text, kind)
  Ui.chip(x, y, w, h, colorName, nil)
  local light = Ui.isLight(colorName)
  local tw = Bigfont.width(kind or "num", text)
  local th = Bigfont.height(kind or "num")
  local tx, ty = x + floor((w - tw) / 2), y + floor((h - th) / 2)
  if light then
    Bigfont.print(kind or "num", text, tx, ty, { 0.07, 0.08, 0.16, 1 }, { outline = false })
  else
    Bigfont.print(kind or "num", text, tx, ty, Ui.WHITE, { outline = { 0.03, 0.04, 0.09, 1 }, shadow = false })
  end
end

-- Inverse-video label (badge): dark text on a bright slanted plate. Returns the width.
function Ui.badge(x, y, text, bg, fg, h)
  h = h or 9
  local w = PixelFont.width(text) + 6
  love.graphics.setColor(0, 0, 0, 0.75)
  Ui.slant(x - 1, y - 1, w + 2, h + 2, 2)
  love.graphics.setColor(bg[1], bg[2], bg[3], 1)
  Ui.slant(x, y, w, h, 2)
  love.graphics.setColor(1, 1, 1, 0.45)
  rect(x + 2, y, w - 2, 1)
  PixelFont.print(text, x + 3, y + floor((h - 7) / 2), fg or Ui.INK, 1, false)
  return w
end

-- Diagonal stripes in a rect (hazard border); `phase` scrolls them.
function Ui.stripes(x, y, w, h, c1, c2, phase, seg)
  seg = seg or 4
  x, y, w, h = floor(x), floor(y), floor(w), floor(h)
  love.graphics.setColor(c2[1], c2[2], c2[3], c2[4] or 1)
  rect(x, y, w, h)
  love.graphics.setColor(c1[1], c1[2], c1[3], c1[4] or 1)
  for r = 0, h - 1 do
    local start = -((floor(phase or 0) + r) % (seg * 2))
    local sx = start
    while sx < w do
      local x0, x1 = math.max(0, sx), math.min(w, sx + seg)
      if x1 > x0 then love.graphics.rectangle("fill", x + x0, y + r, x1 - x0, 1) end
      sx = sx + seg * 2
    end
  end
end

-- Wide banner with slanted ends and a coloured core (kept from G2-A for simple callers).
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

-- Chevron arrows ">>>" pointing right, `n` of them, filling `h` rows (decoration for GO!/titles).
function Ui.chevrons(x, y, h, n, color, dir)
  dir = dir or 1
  for k = 0, n - 1 do
    local cx = x + k * 6 * dir
    for r = 0, h - 1 do
      local off = (r < h / 2) and r or (h - 1 - r)
      local px = (dir == 1) and (cx + off) or (cx - off - 2)
      love.graphics.setColor(color[1], color[2], color[3], (color[4] or 1) * (1 - k * 0.22))
      love.graphics.rectangle("fill", floor(px), floor(y + r), 3, 1)
    end
  end
end

-- SPEEDWAY '96 logo lockup: gold italic outlined type with a red year plate. Returns its width.
function Ui.logoWidth() return Bigfont.width("capsi", "SPEEDWAY") + 30 end

function Ui.logo(x, y, alpha)
  alpha = alpha or 1
  local w = Bigfont.width("capsi", "SPEEDWAY")
  Bigfont.print("capsi", "SPEEDWAY", x, y, { 1, 0.86, 0.22, alpha })
  -- year plate
  local px = x + w + 4
  love.graphics.setColor(0, 0, 0, 0.8 * alpha)
  Ui.slant(px - 1, y + 3, 26, 14, 3)
  love.graphics.setColor(0.93, 0.25, 0.2, alpha)
  Ui.slant(px, y + 4, 24, 12, 3)
  love.graphics.setColor(1, 1, 1, 0.4 * alpha)
  rect(px + 3, y + 4, 21, 1)
  Bigfont.print("numi", "'96", px + 3, y + 5, { 1, 1, 1, alpha }, { outline = false, shadow = true })
  return w + 4 + 26
end

-- Screen backdrop: a navy gradient with soft diagonal speed stripes and a vignette, drawn once per
-- logical size into a canvas with plain rectangles and polygons (cheap in every runtime, the
-- browser build included).
local backdrops = {}

local function buildBackdrop(w, h)
  local prev = love.graphics.getCanvas()
  local cv = love.graphics.newCanvas(w, h)
  cv:setFilter("nearest", "nearest")
  love.graphics.push("all")
  love.graphics.origin()
  love.graphics.setCanvas(cv)
  love.graphics.clear(0, 0, 0, 1)
  love.graphics.setBlendMode("alpha")
  for y = 0, h - 1, 4 do
    local t = y / h
    love.graphics.setColor(0.07 - 0.05 * t, 0.10 - 0.07 * t, 0.22 - 0.15 * t, 1)
    love.graphics.rectangle("fill", 0, y, w, 4)
  end
  for k = -h, w, 56 do
    love.graphics.setColor(0.3, 0.45, 1, 0.07)
    love.graphics.polygon("fill", k, 0, k + 14, 0, k + 14 + h, h, k + h, h)
  end
  for i = 0, 23 do
    love.graphics.setColor(0, 0, 0, 0.012 * (24 - i))
    love.graphics.rectangle("line", i + 0.5, i + 0.5, w - 2 * i - 1, h - 2 * i - 1)
  end
  love.graphics.setCanvas(prev)
  love.graphics.pop()
  return cv
end

function Ui.backdrop(L, alpha)
  local key = L.w .. "x" .. L.h
  if not backdrops[key] then backdrops[key] = buildBackdrop(L.w, L.h) end
  love.graphics.setColor(1, 1, 1, alpha or 1)
  love.graphics.draw(backdrops[key], 0, 0)
end

return Ui
