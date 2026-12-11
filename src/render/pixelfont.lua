-- Built-in 5x7 pixel font (uppercase, digits, punctuation), generated at load time.
-- No external font files; crisp at integer scales on the logical canvas.
local PixelFont = {}

local GLYPHS = {
  [" "] = { ".....", ".....", ".....", ".....", ".....", ".....", "....." },
  A = { ".###.", "#...#", "#...#", "#####", "#...#", "#...#", "#...#" },
  B = { "####.", "#...#", "#...#", "####.", "#...#", "#...#", "####." },
  C = { ".###.", "#...#", "#....", "#....", "#....", "#...#", ".###." },
  D = { "####.", "#...#", "#...#", "#...#", "#...#", "#...#", "####." },
  E = { "#####", "#....", "#....", "####.", "#....", "#....", "#####" },
  F = { "#####", "#....", "#....", "####.", "#....", "#....", "#...." },
  G = { ".###.", "#...#", "#....", "#.###", "#...#", "#...#", ".####" },
  H = { "#...#", "#...#", "#...#", "#####", "#...#", "#...#", "#...#" },
  I = { ".###.", "..#..", "..#..", "..#..", "..#..", "..#..", ".###." },
  J = { "..###", "...#.", "...#.", "...#.", "...#.", "#..#.", ".##.." },
  K = { "#...#", "#..#.", "#.#..", "##...", "#.#..", "#..#.", "#...#" },
  L = { "#....", "#....", "#....", "#....", "#....", "#....", "#####" },
  M = { "#...#", "##.##", "#.#.#", "#.#.#", "#...#", "#...#", "#...#" },
  N = { "#...#", "#...#", "##..#", "#.#.#", "#..##", "#...#", "#...#" },
  O = { ".###.", "#...#", "#...#", "#...#", "#...#", "#...#", ".###." },
  P = { "####.", "#...#", "#...#", "####.", "#....", "#....", "#...." },
  Q = { ".###.", "#...#", "#...#", "#...#", "#.#.#", "#..#.", ".##.#" },
  R = { "####.", "#...#", "#...#", "####.", "#.#..", "#..#.", "#...#" },
  S = { ".####", "#....", "#....", ".###.", "....#", "....#", "####." },
  T = { "#####", "..#..", "..#..", "..#..", "..#..", "..#..", "..#.." },
  U = { "#...#", "#...#", "#...#", "#...#", "#...#", "#...#", ".###." },
  V = { "#...#", "#...#", "#...#", "#...#", "#...#", ".#.#.", "..#.." },
  W = { "#...#", "#...#", "#...#", "#.#.#", "#.#.#", "#.#.#", ".#.#." },
  X = { "#...#", "#...#", ".#.#.", "..#..", ".#.#.", "#...#", "#...#" },
  Y = { "#...#", "#...#", ".#.#.", "..#..", "..#..", "..#..", "..#.." },
  Z = { "#####", "....#", "...#.", "..#..", ".#...", "#....", "#####" },
  ["0"] = { ".###.", "#...#", "#..##", "#.#.#", "##..#", "#...#", ".###." },
  ["1"] = { "..#..", ".##..", "..#..", "..#..", "..#..", "..#..", ".###." },
  ["2"] = { ".###.", "#...#", "....#", "...#.", "..#..", ".#...", "#####" },
  ["3"] = { "#####", "...#.", "..#..", "...#.", "....#", "#...#", ".###." },
  ["4"] = { "...#.", "..##.", ".#.#.", "#..#.", "#####", "...#.", "...#." },
  ["5"] = { "#####", "#....", "####.", "....#", "....#", "#...#", ".###." },
  ["6"] = { "..##.", ".#...", "#....", "####.", "#...#", "#...#", ".###." },
  ["7"] = { "#####", "....#", "...#.", "..#..", ".#...", ".#...", ".#..." },
  ["8"] = { ".###.", "#...#", "#...#", ".###.", "#...#", "#...#", ".###." },
  ["9"] = { ".###.", "#...#", "#...#", ".####", "....#", "...#.", ".##.." },
  ["."] = { ".....", ".....", ".....", ".....", ".....", ".##..", ".##.." },
  [","] = { ".....", ".....", ".....", ".....", ".##..", "..#..", ".#..." },
  [":"] = { ".....", ".##..", ".##..", ".....", ".##..", ".##..", "....." },
  ["-"] = { ".....", ".....", ".....", "#####", ".....", ".....", "....." },
  ["+"] = { ".....", "..#..", "..#..", "#####", "..#..", "..#..", "....." },
  ["/"] = { "....#", "....#", "...#.", "..#..", ".#...", "#....", "#...." },
  ["%"] = { "##..#", "##..#", "...#.", "..#..", ".#...", "#..##", "#..##" },
  ["("] = { "...#.", "..#..", ".#...", ".#...", ".#...", "..#..", "...#." },
  [")"] = { ".#...", "..#..", "...#.", "...#.", "...#.", "..#..", ".#..." },
  ["!"] = { "..#..", "..#..", "..#..", "..#..", "..#..", ".....", "..#.." },
  ["?"] = { ".###.", "#...#", "....#", "...#.", "..#..", ".....", "..#.." },
  ["'"] = { "..#..", "..#..", ".#...", ".....", ".....", ".....", "....." },
  ["<"] = { "...#.", "..#..", ".#...", "#....", ".#...", "..#..", "...#." },
  [">"] = { ".#...", "..#..", "...#.", "....#", "...#.", "..#..", ".#..." },
  ["="] = { ".....", ".....", "#####", ".....", "#####", ".....", "....." },
  ["_"] = { ".....", ".....", ".....", ".....", ".....", ".....", "#####" },
  ["*"] = { ".....", "#.#.#", ".###.", "#####", ".###.", "#.#.#", "....." },
  ["#"] = { ".#.#.", ".#.#.", "#####", ".#.#.", "#####", ".#.#.", ".#.#." },
}

local ORDER = " ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.,:-+/%()!?'<>=_*#"

PixelFont.GLYPHS = GLYPHS
PixelFont.ORDER = ORDER
PixelFont.ADVANCE = 6
PixelFont.HEIGHT = 7

local font

function PixelFont.load()
  local n = #ORDER
  local img = love.image.newImageData(1 + n * 6, 7)
  for i = 0, n - 1 do
    local x0 = i * 6
    for y = 0, 6 do img:setPixel(x0, y, 1, 0, 1, 1) end -- separator column
    local g = GLYPHS[ORDER:sub(i + 1, i + 1)]
    for y = 1, 7 do
      local row = g[y]
      for x = 1, 5 do
        if row:sub(x, x) == "#" then img:setPixel(x0 + x, y - 1, 1, 1, 1, 1) end
      end
    end
  end
  for y = 0, 6 do img:setPixel(n * 6, y, 1, 0, 1, 1) end
  font = love.graphics.newImageFont(img, ORDER, 1)
  font:setFilter("nearest", "nearest")
  return font
end

function PixelFont.width(text, scale)
  return #text * PixelFont.ADVANCE * (scale or 1) - (scale or 1)
end

-- Print uppercase text with an optional 1px drop shadow.
function PixelFont.print(text, x, y, color, scale, shadow)
  scale = scale or 1
  text = tostring(text):upper()
  local prev = love.graphics.getFont()
  love.graphics.setFont(font)
  if shadow ~= false then
    love.graphics.setColor(0, 0, 0, 0.75 * (color and color[4] or 1))
    love.graphics.print(text, math.floor(x + scale), math.floor(y + scale), 0, scale, scale)
  end
  love.graphics.setColor(color or { 1, 1, 1, 1 })
  love.graphics.print(text, math.floor(x), math.floor(y), 0, scale, scale)
  love.graphics.setFont(prev)
end

-- Arcade type: text with a solid 1 px (x scale) outline in `outline` (default near-black navy).
local OUTLINE = { 0.04, 0.05, 0.1, 1 }
local OFFSETS = { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 }, { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } }

function PixelFont.outlined(text, x, y, color, scale, outline)
  scale = scale or 1
  text = tostring(text):upper()
  local prev = love.graphics.getFont()
  love.graphics.setFont(font)
  local oc = outline or OUTLINE
  local a = (color and color[4] or 1)
  love.graphics.setColor(oc[1], oc[2], oc[3], (oc[4] or 1) * a)
  x, y = math.floor(x), math.floor(y)
  for _, o in ipairs(OFFSETS) do
    love.graphics.print(text, x + o[1] * scale, y + o[2] * scale, 0, scale, scale)
  end
  -- drop shadow one step further down gives the letters weight
  love.graphics.print(text, x, y + 2 * scale, 0, scale, scale)
  love.graphics.setColor(color or { 1, 1, 1, 1 })
  love.graphics.print(text, x, y, 0, scale, scale)
  love.graphics.setFont(prev)
end

function PixelFont.outlinedCentered(text, cx, y, color, scale, outline)
  PixelFont.outlined(text, cx - PixelFont.width(tostring(text), scale) / 2, y, color, scale, outline)
end

function PixelFont.printCentered(text, cx, y, color, scale, shadow)
  local w = PixelFont.width(tostring(text), scale)
  PixelFont.print(text, cx - w / 2, y, color, scale, shadow)
end

return PixelFont
