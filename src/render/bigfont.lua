-- Second typeface: big arcade type, generated at load time (original, no font files).
--
--   "num"   7x11 chunky numerals with  : . / + - ' ! P  (position, lap, clock, points)
--   "numi"  the same sheared into an italic (speed feel)
--   "caps"  the project's 5x7 capitals smoothed 2x (Scale2x) into a 10x14 bold face (banners, titles)
--   "capsi" italic version of caps (logo lockup, WINNER, GO!)
--
-- Every face is baked twice into image fonts: a fill layer with a vertical bevel gradient (tinted
-- by the draw colour) and a dilated outline layer. Drawing is outline, then fill: two prints.
-- The glyph tables, metrics and Scale2x are pure (testable without LOVE); only `ensure` needs it.
local PixelFont = require("src.render.pixelfont")

local Bigfont = {}

local floor = math.floor

-- 7 wide, 11 tall numerals (strokes 2 px) ---------------------------------------------------------
local NUM = {
  ["0"] = { ".#####.", "##...##", "##...##", "##...##", "##...##", "##...##", "##...##", "##...##", "##...##",
    "##...##", ".#####." },
  ["1"] = { "...##..", "..###..", ".####..", "...##..", "...##..", "...##..", "...##..", "...##..", "...##..",
    "...##..", ".######" },
  ["2"] = { ".#####.", "##...##", ".....##", ".....##", "....##.", "...##..", "..##...", ".##....", "##.....",
    "##.....", "#######" },
  ["3"] = { ".#####.", "##...##", ".....##", ".....##", "..####.", "..####.", ".....##", ".....##", ".....##",
    "##...##", ".#####." },
  ["4"] = { "....##.", "...###.", "..####.", ".##.##.", "##..##.", "#######", "....##.", "....##.", "....##.",
    "....##.", "....##." },
  ["5"] = { "#######", "##.....", "##.....", "##.....", "######.", "##...##", ".....##", ".....##", ".....##",
    "##...##", ".#####." },
  ["6"] = { "..####.", ".##....", "##.....", "##.....", "######.", "##...##", "##...##", "##...##", "##...##",
    "##...##", ".#####." },
  ["7"] = { "#######", ".....##", ".....##", "....##.", "....##.", "...##..", "...##..", "..##...", "..##...",
    "..##...", "..##..." },
  ["8"] = { ".#####.", "##...##", "##...##", "##...##", ".#####.", "##...##", "##...##", "##...##", "##...##",
    "##...##", ".#####." },
  ["9"] = { ".#####.", "##...##", "##...##", "##...##", "##...##", ".######", ".....##", ".....##", ".....##",
    "....##.", ".####.." },
  [":"] = { "..", "..", "##", "##", "..", "..", "..", "##", "##", "..", ".." },
  ["."] = { "..", "..", "..", "..", "..", "..", "..", "..", "..", "##", "##" },
  ["/"] = { "....##", "....##", "...##.", "...##.", "..##..", "..##..", "..##..", ".##...", ".##...", "##....",
    "##...." },
  ["+"] = { ".......", ".......", ".......", "...##..", "...##..", "#######", "#######", "...##..", "...##..",
    ".......", "......." },
  ["-"] = { "......", "......", "......", "......", "......", "######", "######", "......", "......", "......",
    "......" },
  ["="] = { "......", "......", "......", "......", "######", "......", "######", "......", "......", "......",
    "......" },
  [" "] = { "....", "....", "....", "....", "....", "....", "....", "....", "....", "....", "...." },
  ["'"] = { "##", "##", "#.", "#.", "..", "..", "..", "..", "..", "..", ".." },
  ["!"] = { "##", "##", "##", "##", "##", "##", "##", "..", "..", "##", "##" },
  ["P"] = { "######.", "##..###", "##...##", "##...##", "##..###", "######.", "##.....", "##.....", "##.....",
    "##.....", "##....." },
  ["X"] = { "##...##", "##...##", ".##.##.", "..###..", "..###..", "..###..", "..###..", ".##.##.", "##...##",
    "##...##", "##...##" },
}
-- the original source glyphs of the numeral set (also reused by the tests)
Bigfont.NUM_GLYPHS = NUM
Bigfont.NUM_HEIGHT = 11

-- Scale2x (EPX) of a 5x7 glyph into 10x14, which rounds the corners and diagonals ------------------
local function scale2x(rows)
  local h, w = #rows, #rows[1]
  local function px(x, y)
    if x < 1 or y < 1 or x > w or y > h then return false end
    return rows[y]:sub(x, x) == "#"
  end
  local out = {}
  for y = 1, h do
    local top, bot = {}, {}
    for x = 1, w do
      local p, a, b, c, d = px(x, y), px(x, y - 1), px(x + 1, y), px(x - 1, y), px(x, y + 1)
      local e1, e2, e3, e4 = p, p, p, p
      if c == a and c ~= d and a ~= b then e1 = a end
      if a == b and a ~= c and b ~= d then e2 = b end
      if d == c and d ~= b and c ~= a then e3 = c end
      if b == d and b ~= a and d ~= c then e4 = d end
      top[#top + 1] = (e1 and "#" or ".") .. (e2 and "#" or ".")
      bot[#bot + 1] = (e3 and "#" or ".") .. (e4 and "#" or ".")
    end
    out[#out + 1] = table.concat(top)
    out[#out + 1] = table.concat(bot)
  end
  return out
end
Bigfont.scale2x = scale2x

local CAPS = {}
for ch, rows in pairs(PixelFont.GLYPHS) do CAPS[ch] = scale2x(rows) end
Bigfont.CAPS_GLYPHS = CAPS
Bigfont.CAPS_HEIGHT = 14

-- Face definitions: glyph table, height, shear (italic offset in px at the top), characters --------
local FACES = {
  num = { glyphs = NUM, h = 11, shear = 0 },
  numi = { glyphs = NUM, h = 11, shear = 2 },
  caps = { glyphs = CAPS, h = 14, shear = 0 },
  capsi = { glyphs = CAPS, h = 14, shear = 3 },
}
local PAD = 1 -- outline ring around every glyph
Bigfont.FACES = FACES

local function glyphWidth(face, ch)
  local g = face.glyphs[ch]
  return g and #g[1] or nil
end

function Bigfont.has(kind, ch)
  return glyphWidth(FACES[kind], ch) ~= nil
end

-- Ink width in pixels of `text` (characters without a glyph are skipped), gap of 1 px between glyphs.
function Bigfont.width(kind, text, scale)
  local face = FACES[kind]
  local w, n = 0, 0
  text = tostring(text):upper()
  for i = 1, #text do
    local gw = glyphWidth(face, text:sub(i, i))
    if gw then
      w = w + gw + 1
      n = n + 1
    end
  end
  if n > 0 then w = w - 1 end
  return (w + face.shear) * (scale or 1)
end

function Bigfont.height(kind, scale)
  return FACES[kind].h * (scale or 1)
end

-- Baking (LOVE) -----------------------------------------------------------------------------------

local baked = {} -- kind -> { fill = Font, line = Font }

local function charset(face)
  local list = {}
  for ch in pairs(face.glyphs) do list[#list + 1] = ch end
  table.sort(list)
  return table.concat(list)
end

local function bakeFace(kind)
  local face = FACES[kind]
  local chars = charset(face)
  local S, h = face.shear, face.h
  local cellH = h + 2 * PAD
  local total = 1
  local cells = {}
  for i = 1, #chars do
    local gw = glyphWidth(face, chars:sub(i, i))
    local cw = gw + S + 2 * PAD
    cells[i] = { x = total, gw = gw, cw = cw }
    total = total + cw + 1
  end
  local fill = love.image.newImageData(total, cellH)
  local line = love.image.newImageData(total, cellH)
  for i = 1, #chars do
    local c = cells[i]
    local rows = face.glyphs[chars:sub(i, i)]
    for y = 0, cellH - 1 do
      fill:setPixel(c.x - 1, y, 1, 0, 1, 1) -- spacer column (magenta)
      line:setPixel(c.x - 1, y, 1, 0, 1, 1)
    end
    for y = 1, h do
      local off = (h > 1) and floor((h - y) * S / (h - 1) + 0.5) or 0
      local row = rows[y]
      -- vertical bevel: bright top, darker bottom, 1 px lit top edge of every stroke
      local v = 1 - 0.34 * (y - 1) / (h - 1)
      for x = 1, c.gw do
        if row:sub(x, x) == "#" then
          local px = c.x + PAD + off + x - 1
          local py = PAD + y - 1
          local above = rows[y - 1] and rows[y - 1]:sub(x, x) == "#"
          local vv = above and v or math.min(1, v + 0.12)
          fill:setPixel(px, py, vv, vv, vv, 1)
          for dy = -1, 1 do
            for dx = -1, 1 do line:setPixel(px + dx, py + dy, 1, 1, 1, 1) end
          end
        end
      end
    end
  end
  fill:setPixel(total - 1, 0, 1, 0, 1, 1)
  local extra = 1 - S - 2 * PAD
  local function mk(data)
    local f = love.graphics.newImageFont(data, chars, extra)
    f:setFilter("nearest", "nearest")
    return f
  end
  baked[kind] = { fill = mk(fill), line = mk(line) }
end

local function ensure(kind)
  if not baked[kind] then bakeFace(kind) end
  return baked[kind]
end

local DEFAULT_OUTLINE = { 0.03, 0.04, 0.09, 1 }

-- Print `text` with its ink starting at x. opts (all optional): outline = colour | false (default dark
-- navy), shadow = true draws a 1 px (x scale) drop shadow under the outline, scale = integer.
function Bigfont.print(kind, text, x, y, color, opts)
  local fonts = ensure(kind)
  opts = opts or {}
  local scale = opts.scale or 1
  text = tostring(text):upper()
  color = color or { 1, 1, 1, 1 }
  local a = color[4] or 1
  x, y = floor(x) - PAD * scale, floor(y) - PAD * scale
  local prev = love.graphics.getFont()
  local oc = opts.outline
  if oc ~= false then
    oc = oc or DEFAULT_OUTLINE
    love.graphics.setFont(fonts.line)
    if opts.shadow ~= false then
      love.graphics.setColor(0, 0, 0, 0.55 * a)
      love.graphics.print(text, x, y + scale * 2, 0, scale, scale)
    end
    love.graphics.setColor(oc[1], oc[2], oc[3], (oc[4] or 1) * a)
    love.graphics.print(text, x, y, 0, scale, scale)
  elseif opts.shadow then
    love.graphics.setFont(fonts.fill)
    love.graphics.setColor(0, 0, 0, 0.7 * a)
    love.graphics.print(text, x, y + scale, 0, scale, scale)
  end
  love.graphics.setFont(fonts.fill)
  love.graphics.setColor(color[1], color[2], color[3], a)
  love.graphics.print(text, x, y, 0, scale, scale)
  love.graphics.setFont(prev)
end

function Bigfont.printCentered(kind, text, cx, y, color, opts)
  local w = Bigfont.width(kind, text, opts and opts.scale)
  Bigfont.print(kind, text, cx - w / 2, y, color, opts)
end

function Bigfont.printRight(kind, text, rx, y, color, opts)
  local w = Bigfont.width(kind, text, opts and opts.scale)
  Bigfont.print(kind, text, rx - w, y, color, opts)
end

return Bigfont
