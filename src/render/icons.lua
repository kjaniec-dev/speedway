-- Pixel icons for the HUD, referee banners and result screens, defined as small character bitmaps
-- and baked into images on first use (original art). Every icon gets an automatic 1 px dark
-- outline, so drawn sizes are (cols + 2) x (rows + 2). LÖVE-dependent (lazy `bake`).
local Icons = {}

local floor = math.floor

local PAL = {
  r = { 0.95, 0.22, 0.2 }, R = { 0.62, 0.08, 0.1 },
  y = { 1, 0.84, 0.18 }, Y = { 0.78, 0.5, 0.06 },
  o = { 1, 0.55, 0.15 }, O = { 0.75, 0.3, 0.05 },
  c = { 0.45, 0.9, 1 }, C = { 0.15, 0.5, 0.78 },
  w = { 1, 1, 1 }, g = { 0.62, 0.66, 0.76 }, G = { 0.3, 0.33, 0.42 },
  k = { 0.04, 0.05, 0.1 }, b = { 0.25, 0.5, 1 }, n = { 0.35, 0.8, 0.35 }, N = { 0.15, 0.5, 0.2 },
  p = { 1, 0.98, 0.72 },
}

local DEFS = {
  redflag = {
    "kk.........",
    "krrrrrrrk..",
    "krrrrrrrrk.",
    "krrRRrrrrrk",
    "krrrrrrrrk.",
    "krrrrrrrk..",
    "kk.........",
    "kk.........",
    "kk.........",
    "kk.........",
    "kk.........",
  },
  yellowflag = {
    "kk.........",
    "kyyyyyyyk..",
    "kyyyyyyyyk.",
    "kyyYYyyyyyk",
    "kyyyyyyyyk.",
    "kyyyyyyyk..",
    "kk.........",
    "kk.........",
    "kk.........",
    "kk.........",
    "kk.........",
  },
  chequer = {
    "kk.........",
    "kwwkkwwkk..",
    "kwwkkwwkkk.",
    "kkkwwkkwwwk",
    "kkkwwkkwwk.",
    "kwwkkwwkk..",
    "kk.........",
    "kk.........",
    "kk.........",
    "kk.........",
    "kk.........",
  },
  tape = {
    "ggkkkkkkkgg",
    "ggyykkyykgg",
    "ggkyykkyygg",
    "ggkkkkkkkgg",
    "gg.......gg",
    "gg.......gg",
    "gg.......gg",
    "GG.......GG",
  },
  noentry = {
    "...rrrrr...",
    "..rrrrrrr..",
    ".rrrrrrrrr.",
    "rrrrrrrrrrr",
    "rwwwwwwwwwr",
    "rwwwwwwwwwr",
    "rrrrrrrrrrr",
    ".rrrrrrrrr.",
    "..rrrrrrr..",
    "...rrrrr...",
  },
  stopwatch = {
    "....www....",
    "....wGw....",
    "..wwwwwww..",
    ".wwwwGwwww.",
    "wwwwwGwwwww",
    "wwwwwGGGwww",
    "wwwwwwwwwww",
    "wwwwwwwwwww",
    ".wwwwwwwww.",
    "..wwwwwww..",
  },
  warn = {
    ".....y.....",
    "....yyy....",
    "....ykY....",
    "...yykyY...",
    "...yykyY...",
    "..yyykyyY..",
    "..yyykyyY..",
    ".yyyyyyyyY.",
    ".yyyykyyyY.",
    "yyyyyyyyyYY",
  },
  crash = {
    "o....o....o",
    ".o...o...o.",
    "..o.yyy.o..",
    "...yyyyy...",
    "oo.yyyyy.oo",
    "...yyyyy...",
    "..o.yyy.o..",
    ".o...o...o.",
    "o....o....o",
  },
  restart = {
    "...cccc.cc.",
    "..cc..ccccc",
    ".cc.....ccc",
    ".cc......c.",
    "cc.........",
    "cc.........",
    "cc.......cc",
    ".cc.....cc.",
    ".cc....cc..",
    "..cccccc...",
    "...cccc....",
  },
  cut = {
    "...........",
    "..n.....n..",
    "..n..n..n..",
    ".nn..n.nn..",
    ".nNn.nNnN..",
    ".nNnnnNnNn.",
    "nNnNnNnNnNn",
    "NNNNNNNNNNN",
  },
  uturn = {
    "..wwwww....",
    ".wwwwwww...",
    "ww.....ww..",
    "ww.....ww..",
    "ww.....ww..",
    "ww.....ww..",
    "ww...wwwwww",
    ".....wwwww.",
    ".....wwww..",
    "......ww...",
  },
  reposition = {
    ".....c.....",
    "....ccc....",
    "...ccccc...",
    "..ccccccc..",
    ".....c.....",
    ".....c.....",
    ".....c.....",
    "..c..c..c..",
    ".cc.....cc.",
    "ccccccccccc",
  },
  info = {
    "...bbbbb...",
    "..bbbbbbb..",
    ".bbbwwwbbb.",
    "bbbbbbbbbbb",
    "bbbbwwbbbbb",
    "bbbbwwbbbbb",
    "bbbbwwbbbbb",
    ".bbbwwbbbb.",
    "..bbwwbbb..",
    "...bbbbb...",
  },
  bell = {
    ".....y.....",
    "....yyy....",
    "...yyyyy...",
    "...ypyyy...",
    "..yypyyyY..",
    "..yypyyyY..",
    ".yyyyyyyyY.",
    ".yyyyyyyyY.",
    "yyyyyyyyyYY",
    "YYYYYYYYYYY",
    "....YYY....",
  },
  trophy = {
    ".yyyyyyyyyyy.",
    "yyypppyyyyyyy",
    "y.ypppyyyyy.y",
    "y.ypyyyyyyY.y",
    "yy.yyyyyyY.yy",
    ".yy.yyyyyY.yy",
    "...yyyyyyY...",
    "....yyyyY....",
    ".....yyY.....",
    "......yY.....",
    ".....yyyY....",
    "....yyyyyY...",
    "...YYYYYYYY..",
  },
  star = {
    ".....y.....",
    ".....y.....",
    "....yyy....",
    "yyyyyyyyyyy",
    ".yyyyyyyyy.",
    "..yyyyyyy..",
    "..yyyyyyy..",
    ".yyyy.yyyy.",
    ".yyy...yyy.",
    "yy.......yy",
  },
}

Icons.DEFS = DEFS
Icons.NAMES = {}
for name in pairs(DEFS) do Icons.NAMES[#Icons.NAMES + 1] = name end
table.sort(Icons.NAMES)

-- Pixel size (outline included) of an icon, usable without LÖVE.
function Icons.size(name)
  local d = DEFS[name] or DEFS.info
  local w = 0
  for _, row in ipairs(d) do if #row > w then w = #row end end
  return w + 2, #d + 2
end

local baked = {}

local function bake(name)
  local d = DEFS[name] or DEFS.info
  local w, h = Icons.size(name)
  local data = love.image.newImageData(w, h)
  -- outline first (dilated silhouette), then the colours on top
  for y = 1, #d do
    for x = 1, #d[y] do
      if PAL[d[y]:sub(x, x)] then
        for dy = -1, 1 do
          for dx = -1, 1 do
            local px, py = x + dx, y + dy
            if px >= 0 and py >= 0 and px < w and py < h then data:setPixel(px, py, 0.03, 0.04, 0.09, 1) end
          end
        end
      end
    end
  end
  for y = 1, #d do
    for x = 1, #d[y] do
      local c = PAL[d[y]:sub(x, x)]
      if c then data:setPixel(x, y, c[1], c[2], c[3], 1) end
    end
  end
  local img = love.graphics.newImage(data)
  img:setFilter("nearest", "nearest")
  baked[name] = img
  return img
end

-- Draw an icon with its top-left (outline included) at x, y. Returns its drawn width and height.
function Icons.draw(name, x, y, scale, alpha)
  scale = scale or 1
  local img = baked[name] or bake(DEFS[name] and name or "info")
  love.graphics.setColor(1, 1, 1, alpha or 1)
  love.graphics.draw(img, floor(x), floor(y), 0, scale, scale)
  return img:getWidth() * scale, img:getHeight() * scale
end

-- Procedural helmet (side view) in a helmet colour, 13x11 incl. outline at scale 1: used on the
-- podium and next to winners. `col` = { r, g, b }.
function Icons.helmet(x, y, col, scale)
  scale = scale or 1
  x, y = floor(x), floor(y)
  local function r(px, py, w, h, cr, cg, cb, a)
    love.graphics.setColor(cr, cg, cb, a or 1)
    love.graphics.rectangle("fill", x + px * scale, y + py * scale, w * scale, h * scale)
  end
  -- outline silhouette
  r(3, 0, 7, 11, 0.03, 0.04, 0.09)
  r(1, 2, 11, 7, 0.03, 0.04, 0.09)
  r(0, 4, 13, 5, 0.03, 0.04, 0.09)
  -- shell
  r(4, 1, 5, 9, col[1], col[2], col[3])
  r(2, 3, 9, 6, col[1], col[2], col[3])
  r(1, 5, 11, 3, col[1], col[2], col[3])
  -- shading: lit crown, shaded back/bottom
  r(4, 1, 4, 1, 1, 1, 1, 0.45)
  r(3, 3, 3, 1, 1, 1, 1, 0.35)
  r(1, 8, 11, 1, 0, 0, 0, 0.3)
  r(2, 7, 2, 1, 0, 0, 0, 0.25)
  -- visor and chin bar
  r(6, 4, 6, 3, 0.05, 0.1, 0.2)
  r(7, 4, 3, 1, 0.5, 0.8, 1, 0.9)
  r(9, 7, 3, 2, 0.12, 0.13, 0.18)
end

return Icons
