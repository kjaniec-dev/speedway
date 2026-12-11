-- Shared pieces of the arcade screens (G3 stream E): geometry per logical resolution, the frame (backdrop,
-- header with logo and sliding title, chequer strip), the footer prompt row with drawn A / B buttons and stick
-- glyphs, text fitting and a few small drawn glyphs. LÖVE-dependent (drawing only); the measuring helpers
-- (`footerWidth`) are pure so the tests can check that prompts fit. No per-frame allocation beyond tiny tables.
local PixelFont = require("src.render.pixelfont")
local Bigfont = require("src.render.bigfont")
local Ui = require("src.render.ui")
local Tween = require("src.render.tween")
local Format = require("src.render.format")
local Bikes = require("src.render.bikes")

local C = {}

local floor, min, max, sin = math.floor, math.min, math.max, math.sin
local rect = Ui.rect

C.GOLD, C.WHITE, C.DIM, C.RED, C.GREEN, C.YELLOW, C.INK, C.CYAN, C.ORANGE =
  Ui.GOLD, Ui.WHITE, Ui.DIM, Ui.RED, Ui.GREEN, Ui.YELLOW, Ui.INK, Ui.CYAN, Ui.ORANGE

C.PROFILE_COLORS = {
  arcade = { 1, 0.55, 0.15, 1 },
  simulation = { 0.3, 0.85, 1, 1 },
}
C.PROFILE_NAMES = { arcade = "ARCADE", simulation = "SIMULATION" }

-- Helmet colour of each player station (the competition assigns them in this order).
C.SLOT_COLOR = { "red", "blue", "white", "yellow" }

-- Button colours: A (throttle, confirm) gold, B (clutch, back) blue.
C.BTN_A = { 1, 0.78, 0.15 }
C.BTN_B = { 0.3, 0.6, 1 }

local DARK = { 0.03, 0.04, 0.09 }

function C.helmet(name) return Bikes.HELMETS[name] or Ui.WHITE end

-- Geometry -----------------------------------------------------------------------------------------------------

local GEOM = {}

-- One table per logical size (kept, never rebuilt): margins, header and footer heights, text scales.
function C.geom(L)
  local key = L.w
  local g = GEOM[key]
  if g then return g end
  if L.w >= 640 then
    g = { big = true, w = L.w, h = L.h, m = 24, hdr = 48, ftr = 26, ts = 2, gap = 12, btn = 13 }
  else
    g = { big = false, w = L.w, h = L.h, m = 12, hdr = 38, ftr = 20, ts = 1, gap = 8, btn = 13 }
  end
  g.top = g.hdr + 5 -- first free row under the header chequer strip
  g.bottom = g.h - g.ftr -- first row of the footer
  GEOM[key] = g
  return g
end

-- Text helpers ----------------------------------------------------------------------------------------------------

function C.fit(text, maxPx, scale) return Format.fit(text, maxPx, scale or 1) end

-- Left-aligned, fitted to maxPx.
function C.text(text, x, y, color, scale, maxPx, shadow)
  scale = scale or 1
  if maxPx then text = Format.fit(text, maxPx, scale) end
  PixelFont.print(text, x, y, color, scale, shadow ~= false)
end

function C.textRight(text, rx, y, color, scale, shadow)
  scale = scale or 1
  PixelFont.print(text, rx - PixelFont.width(text, scale), y, color, scale, shadow ~= false)
end

function C.textCentered(text, cx, y, color, scale, maxPx, shadow)
  scale = scale or 1
  if maxPx then text = Format.fit(text, maxPx, scale) end
  PixelFont.print(text, floor(cx - PixelFont.width(text, scale) / 2), y, color, scale, shadow ~= false)
end

-- Biggest scale (<= start) at which the Bigfont `kind` text fits maxPx.
function C.bigScale(kind, text, maxPx, start)
  local sc = start or 1
  while sc > 1 and Bigfont.width(kind, text, sc) > maxPx do sc = sc - 1 end
  return sc
end

function C.alpha(c, a) return c[1], c[2], c[3], (c[4] or 1) * a end

-- Colour helper that does not allocate: sets the LÖVE colour from a table with an alpha multiplier.
function C.setColor(c, a)
  love.graphics.setColor(c[1], c[2], c[3], (c[4] or 1) * (a or 1))
end

-- Primitive glyphs ---------------------------------------------------------------------------------------------------

-- Round arcade button with a letter (13x13 at scale 1 including the dark ring). Returns its width.
local BTN_ROWS = { 5, 7, 9, 11, 11, 11, 11, 11, 9, 7, 5 }
function C.button(x, y, letter, s, dim)
  s = s or 1
  x, y = floor(x), floor(y)
  local col = letter == "A" and C.BTN_A or C.BTN_B
  local k = dim and 0.55 or 1
  -- ring
  love.graphics.setColor(DARK[1], DARK[2], DARK[3], 1)
  for r = 0, 12 do
    local w = (r == 0 or r == 12) and 7 or ((r == 1 or r == 11) and 9 or ((r == 2 or r == 10) and 11 or 13))
    love.graphics.rectangle("fill", x + (13 - w) / 2 * s, y + r * s, w * s, s)
  end
  for r = 1, 11 do
    local w = BTN_ROWS[r]
    local shade = 1.1 - 0.5 * (r - 1) / 10
    love.graphics.setColor(min(1, col[1] * shade) * k, min(1, col[2] * shade) * k, min(1, col[3] * shade) * k, 1)
    love.graphics.rectangle("fill", x + (13 - w) / 2 * s, y + r * s, w * s, s)
  end
  love.graphics.setColor(1, 1, 1, 0.5 * k)
  love.graphics.rectangle("fill", x + 4 * s, y + 2 * s, 3 * s, s)
  local tc = letter == "A" and C.INK or C.WHITE
  PixelFont.print(letter, x + 4 * s, y + 3 * s + (s > 1 and 0 or 0), { tc[1], tc[2], tc[3], k }, s, false)
  return 13 * s
end

-- Triangle arrow of `k` rows: dir "l", "r", "u" or "d".
function C.arrow(x, y, dir, k, color, alpha)
  x, y = floor(x), floor(y)
  love.graphics.setColor(color[1], color[2], color[3], (color[4] or 1) * (alpha or 1))
  for i = 0, k - 1 do
    local n = (k - i) * 2 - 1
    if dir == "r" then love.graphics.rectangle("fill", x + i, y + i, 1, n)
    elseif dir == "l" then love.graphics.rectangle("fill", x + k - 1 - i, y + i, 1, n)
    elseif dir == "u" then love.graphics.rectangle("fill", x + i, y + k - 1 - i, n, 1)
    else love.graphics.rectangle("fill", x + i, y + i, n, 1) end
  end
end

-- Joystick glyph (about 17 wide, 15 tall at scale 1): base, shaft, red ball, optional direction arrows.
-- dirs: "lr", "ud", "all" or nil.
function C.stick(x, y, s, dirs)
  s = s or 1
  x, y = floor(x), floor(y)
  local function r(px, py, w, h, cr, cg, cb, a)
    love.graphics.setColor(cr, cg, cb, a or 1)
    love.graphics.rectangle("fill", x + px * s, y + py * s, w * s, h * s)
  end
  r(1, 11, 15, 4, 0.03, 0.04, 0.09) -- base outline
  r(2, 11, 13, 3, 0.55, 0.6, 0.72)
  r(2, 13, 13, 1, 0.3, 0.33, 0.42)
  r(7, 5, 3, 7, 0.03, 0.04, 0.09) -- shaft
  r(8, 5, 1, 7, 0.75, 0.78, 0.88)
  r(4, 0, 9, 7, 0.03, 0.04, 0.09) -- ball outline
  r(5, 0, 7, 7, 0.03, 0.04, 0.09)
  r(5, 1, 7, 5, 0.93, 0.25, 0.2)
  r(4, 2, 9, 3, 0.93, 0.25, 0.2)
  r(6, 1, 3, 1, 1, 0.8, 0.75)
  r(5, 5, 7, 1, 0.55, 0.1, 0.1)
  if dirs == "lr" or dirs == "all" then
    C.arrow(x - 4 * s, y + 1 * s, "l", 3, Ui.WHITE)
    C.arrow(x + 17 * s + 1, y + 1 * s, "r", 3, Ui.WHITE)
  end
  if dirs == "ud" or dirs == "all" then
    C.arrow(x + 7 * s, y - 4 * s, "u", 3, Ui.WHITE)
  end
  return 17 * s
end

-- Footer prompts ----------------------------------------------------------------------------------
-- items: list of { btn = "A"|"B", text = "JOIN" } or { stick = "lr"|"ud"|"all", text = "STEER" } (scale 1 text).

local ICON_W = 15
local PAD = 4
local GAP = 16

local function itemWidth(it)
  local w = (it.btn or it.stick) and (ICON_W + PAD) or 0
  if it.stick == "lr" or it.stick == "all" then w = w + 8 end
  return w + PixelFont.width(it.text)
end

-- Pure width of a whole prompt row (for the fit tests).
function C.footerWidth(items)
  local w = 0
  for i, it in ipairs(items) do w = w + itemWidth(it) + (i > 1 and GAP or 0) end
  return w
end

-- Draws the row centred on cx with its text top at y. Returns the left x and the width.
function C.promptRow(cx, y, items, alpha)
  local total = C.footerWidth(items)
  local x = floor(cx - total / 2)
  local x0 = x
  for _, it in ipairs(items) do
    if it.btn then
      C.button(x, y - 3, it.btn, 1)
      x = x + ICON_W + PAD
    elseif it.stick then
      if it.stick == "lr" or it.stick == "all" then x = x + 4 end
      C.stick(x, y - 4, 1, it.stick == "all" and "all" or it.stick)
      x = x + ICON_W + PAD + (it.stick == "lr" and 4 or 0)
    end
    PixelFont.print(it.text, x, y, { 0.85, 0.9, 1, alpha or 1 }, 1, true)
    x = x + PixelFont.width(it.text) + GAP
  end
  return x0, total
end

-- Frame: backdrop, header, footer -----------------------------------------------------------------

-- Sliding chequer strip (cell 4 px, `rows` rows of 2 px): one draw call. A tiny repeating texture is built once per
-- row count (an Image, never a canvas) and a quad viewport scrolls it.
local stripImg, stripQuad = {}, {}

local function stripFor(rows)
  local img = stripImg[rows]
  if not img then
    local data = love.image.newImageData(8, 2 * rows)
    for y = 0, 2 * rows - 1 do
      for x = 0, 7 do
        local on = (floor(x / 4) + floor(y / 2)) % 2 == 0
        if on then data:setPixel(x, y, 0.95, 0.95, 0.98, 1) else data:setPixel(x, y, 0.05, 0.06, 0.12, 1) end
      end
    end
    img = love.graphics.newImage(data)
    img:setFilter("nearest", "nearest")
    img:setWrap("repeat", "repeat")
    stripImg[rows] = img
    stripQuad[rows] = love.graphics.newQuad(0, 0, 8, 2 * rows, 8, 2 * rows)
  end
  return img, stripQuad[rows]
end

function C.chequer(x, y, w, phase, alpha, rows)
  rows = rows or 2
  local img, quad = stripFor(rows)
  quad:setViewport(floor(phase) % 2 * 4, 0, w, 2 * rows, 8, 2 * rows)
  love.graphics.setColor(1, 1, 1, alpha or 0.9)
  love.graphics.draw(img, quad, floor(x), floor(y))
end

-- Vertical gradient in ONE draw call (a four-vertex mesh whose colours are rewritten per call); smooth where
-- Ui.gradient steps in 2 px bands, which at these sizes is not visible. Same arguments as Ui.gradient.
local gradMesh
local gradVerts = {
  { 0, 0, 0, 0, 1, 1, 1, 1 }, { 0, 0, 0, 0, 1, 1, 1, 1 }, { 0, 0, 0, 0, 1, 1, 1, 1 }, { 0, 0, 0, 0, 1, 1, 1, 1 },
}

function C.gradient(x, y, w, h, top, bot, alpha)
  if w <= 0 or h <= 0 then return end
  if not gradMesh then gradMesh = love.graphics.newMesh(gradVerts, "fan", "dynamic") end
  x, y, w, h = floor(x), floor(y), floor(w), floor(h)
  alpha = alpha or 1
  local v = gradVerts
  local a, b, c, d = v[1], v[2], v[3], v[4]
  a[1], a[2], a[5], a[6], a[7], a[8] = x, y, top[1], top[2], top[3], alpha
  b[1], b[2], b[5], b[6], b[7], b[8] = x + w, y, top[1], top[2], top[3], alpha
  c[1], c[2], c[5], c[6], c[7], c[8] = x + w, y + h, bot[1], bot[2], bot[3], alpha
  d[1], d[2], d[5], d[6], d[7], d[8] = x, y + h, bot[1], bot[2], bot[3], alpha
  gradMesh:setVertices(v)
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(gradMesh)
end

-- Ui.panel with the one-call gradient: bevelled panel with lit top/left and dark bottom/right edges.
function C.panel(x, y, w, h, alpha, accent, opts)
  opts = opts or {}
  x, y, w, h = floor(x), floor(y), floor(w), floor(h)
  C.gradient(x, y, w, h, opts.top or Ui.NAVY_HI, opts.bot or Ui.NAVY_LO, alpha or 0.88)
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

-- Header: gradient bar, logo, sliding title, optional sub line and right-hand label.
-- `t` = seconds on this screen; `clock` = animation time for the strip.
function C.header(L, g, t, clock, title, sub, accent, right)
  Ui.backdrop(L, 1)
  C.gradient(0, 0, L.w, g.hdr, { 0.16, 0.21, 0.42 }, { 0.04, 0.06, 0.14 }, 1)
  love.graphics.setColor(accent[1], accent[2], accent[3], 1)
  rect(0, g.hdr, L.w, 3)
  C.chequer(0, g.hdr + 3, L.w, clock * 10, 0.9)
  Ui.logo(10, floor((g.hdr - 16) / 2) + 1)
  local e = Tween.outCubic(Tween.progress(t, 0, 0.3))
  local sc = g.big and 2 or 1
  local avail = L.w - 2 * (Ui.logoWidth() + 24)
  sc = C.bigScale("capsi", title, avail, sc)
  local tw = Bigfont.width("capsi", title, sc)
  local ty = g.big and 5 or 4
  local tx = floor(L.w / 2 - tw / 2 + (1 - e) * 120)
  Bigfont.print("capsi", title, tx, ty, C.GOLD, { scale = sc })
  if sub then
    PixelFont.printCentered(sub, L.w / 2 + (1 - e) * 120, ty + 14 * sc + (g.big and 3 or 4), { 0.8, 0.85, 1, e }, 1,
      true)
  end
  if right then
    local pw = PixelFont.width(right) + 12
    love.graphics.setColor(0, 0, 0, 0.8)
    Ui.slant(L.w - pw - 11, 7, pw + 2, 13, 3)
    love.graphics.setColor(C.GOLD[1], C.GOLD[2], C.GOLD[3], 1)
    Ui.slant(L.w - pw - 10, 8, pw, 11, 3)
    PixelFont.print(right, L.w - pw - 4, 10, C.INK, 1, false)
  end
end

-- Footer bar with a row of prompts; `blinkItem` (1-based) blinks when given. alpha fades the row in.
function C.footer(L, g, items, clock, alpha)
  local y = L.h - g.ftr
  C.gradient(0, y, L.w, g.ftr, { 0.1, 0.13, 0.26 }, { 0.03, 0.04, 0.1 }, 1)
  love.graphics.setColor(1, 1, 1, 0.15)
  rect(0, y, L.w, 1)
  if items and #items > 0 then
    C.promptRow(L.w / 2, y + floor((g.ftr - 7) / 2), items, alpha)
  end
  local _ = clock
end

-- Selected-row marker: gold frame that pulses.
function C.selectFrame(clock)
  local p = 0.75 + 0.25 * sin(clock * 8)
  return { 1, 0.82, 0.2, p }
end

-- Dark plate for a row; kind = nil | "sel" | "dim" | "gold" | "human".
function C.rowPlate(x, y, w, h, kind, clock, alpha)
  local top, bot, frame = Ui.NAVY_HI, Ui.NAVY_LO, { 0.35, 0.4, 0.58, 0.8 }
  if kind == "sel" then
    top, bot, frame = { 0.26, 0.3, 0.55 }, { 0.07, 0.09, 0.22 }, C.selectFrame(clock or 0)
  elseif kind == "gold" then
    top, bot, frame = { 0.55, 0.42, 0.06 }, { 0.2, 0.14, 0.02 }, C.GOLD
  elseif kind == "dim" then
    top, bot, frame = { 0.1, 0.12, 0.22 }, { 0.04, 0.05, 0.1 }, { 0.25, 0.3, 0.45, 0.5 }
  end
  C.panel(x, y, w, h, 0.95 * (alpha or 1), nil, { top = top, bot = bot, frame = frame })
end

-- Dim the whole screen (overlays).
function C.dim(L, a)
  love.graphics.setColor(0.01, 0.02, 0.06, a)
  love.graphics.rectangle("fill", 0, 0, L.w, L.h)
end

-- Plate with a gold slanted title tab above it (used by the overlays and menus). Returns inner x, y, w, h.
function C.dialog(cx, cy, w, h, title, accent, alpha)
  alpha = alpha or 1
  local x, y = floor(cx - w / 2), floor(cy - h / 2)
  love.graphics.setColor(0, 0, 0, 0.55 * alpha)
  rect(x + 3, y + 4, w, h)
  C.panel(x, y, w, h, 0.97 * alpha, nil, { top = { 0.17, 0.21, 0.42 }, bot = { 0.04, 0.05, 0.13 },
    frame = { accent[1], accent[2], accent[3], alpha } })
  love.graphics.setColor(accent[1], accent[2], accent[3], alpha)
  rect(x, y, w, 3)
  if title then
    local sc = C.bigScale("capsi", title, w - 16, 1)
    Bigfont.printCentered("capsi", title, cx, y + 9, { 1, 0.9, 0.35, alpha }, { scale = sc })
  end
  return x, y, w, h
end

-- Smooth progress bar (gold fill) with a dark trough.
function C.bar(x, y, w, h, frac, color, alpha)
  alpha = alpha or 1
  x, y, w, h = floor(x), floor(y), floor(w), floor(h)
  love.graphics.setColor(0, 0, 0, 0.75 * alpha)
  rect(x - 1, y - 1, w + 2, h + 2)
  love.graphics.setColor(0.1, 0.12, 0.22, alpha)
  rect(x, y, w, h)
  local fw = floor(w * Tween.clamp01(frac))
  if fw > 0 then
    C.gradient(x, y, fw, h, { min(1, color[1] + 0.2), min(1, color[2] + 0.2), min(1, color[3] + 0.2) },
      { color[1] * 0.7, color[2] * 0.7, color[3] * 0.7 }, alpha)
  end
end

-- Seconds as a whole countdown number (never below 0).
function C.secs(v) return max(0, floor((v or 0) + 0.999)) end

-- Record time: 15.82 below a minute, 1:02.35 above.
function C.fmtMs(ms)
  local s = ms / 1000
  if s >= 60 then
    local m = floor(s / 60)
    return string.format("%d:%05.2f", m, s - m * 60)
  end
  return string.format("%.2f", s)
end

local dateCache, dateCount = {}, 0
-- "12 DEC 26" from a unix time (cached: no per-frame string churn). "--" when missing.
function C.fmtDate(t)
  if type(t) ~= "number" then return "--" end
  local s = dateCache[t]
  if not s then
    local ok, v = pcall(os.date, "!%d %b %y", t)
    s = ok and v and v:upper() or "--"
    if dateCount > 200 then dateCache, dateCount = {}, 0 end
    dateCache[t] = s
    dateCount = dateCount + 1
  end
  return s
end

return C
