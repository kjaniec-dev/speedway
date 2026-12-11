-- Small drawing helpers shared by the stadium modules (LÖVE). Colours are { r, g, b } in 0..1.
local Gfx = {}

local floor, min, max, sqrt = math.floor, math.min, math.max, math.sqrt

function Gfx.hex(s)
  return { tonumber(s:sub(2, 3), 16) / 255, tonumber(s:sub(4, 5), 16) / 255, tonumber(s:sub(6, 7), 16) / 255 }
end

function Gfx.mix(a, b, t)
  return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t }
end

function Gfx.shade(c, f) return { min(1, c[1] * f), min(1, c[2] * f), min(1, c[3] * f) } end

function Gfx.setc(c, a) love.graphics.setColor(c[1], c[2], c[3], a or 1) end

function Gfx.rect(x, y, w, h)
  if w <= 0 or h <= 0 then return end
  love.graphics.rectangle("fill", floor(x), floor(y), floor(w), floor(h))
end

-- Filled rectangle in a colour with optional alpha.
function Gfx.box(x, y, w, h, c, a)
  love.graphics.setColor(c[1], c[2], c[3], a or 1)
  Gfx.rect(x, y, w, h)
end

-- Vertical gradient (top colour/alpha to bottom colour/alpha) as a stack of 1px rows.
function Gfx.vgrad(x, y, w, h, c0, a0, c1, a1)
  for i = 0, h - 1 do
    local t = h > 1 and i / (h - 1) or 0
    love.graphics.setColor(c0[1] + (c1[1] - c0[1]) * t, c0[2] + (c1[2] - c0[2]) * t,
      c0[3] + (c1[3] - c0[3]) * t, a0 + (a1 - a0) * t)
    love.graphics.rectangle("fill", floor(x), floor(y) + i, floor(w), 1)
  end
end

-- Tileable posterised value noise (power-of-two size: WebGL1 cannot repeat other sizes).
function Gfx.noiseTexture(size, rnd, lo, hi, levels, octaves)
  octaves = octaves or { { 32, 0.30 }, { 16, 0.25 }, { 8, 0.20 }, { 4, 0.15 }, { 2, 0.10 } }
  local lat = {}
  for k, o in ipairs(octaves) do
    local n = size / o[1]
    local t = {}
    for i = 0, n * n - 1 do t[i] = rnd:random() end
    lat[k] = { t = t, n = n, cell = o[1], w = o[2] }
  end
  local img = love.image.newImageData(size, size)
  for y = 0, size - 1 do
    for x = 0, size - 1 do
      local v = 0
      for _, l in ipairs(lat) do
        local fx, fy = x / l.cell, y / l.cell
        local x0, y0 = floor(fx), floor(fy)
        local tx, ty = fx - x0, fy - y0
        tx, ty = tx * tx * (3 - 2 * tx), ty * ty * (3 - 2 * ty)
        local n = l.n
        local a = l.t[(y0 % n) * n + (x0 % n)]
        local b = l.t[(y0 % n) * n + ((x0 + 1) % n)]
        local c = l.t[((y0 + 1) % n) * n + (x0 % n)]
        local d = l.t[((y0 + 1) % n) * n + ((x0 + 1) % n)]
        v = v + l.w * ((a + (b - a) * tx) * (1 - ty) + (c + (d - c) * tx) * ty)
      end
      if levels then v = floor(v * levels + 0.5) / levels end
      local g = lo + (hi - lo) * v
      img:setPixel(x, y, g, g, g, 1)
    end
  end
  local tex = love.graphics.newImage(img)
  tex:setFilter("nearest", "nearest")
  tex:setWrap("repeat", "repeat")
  return tex
end

-- Radial light sprite (white, alpha falloff) for pools and glows.
function Gfx.radialSprite(size, power)
  local img = love.image.newImageData(size, size)
  local c = (size - 1) / 2
  for y = 0, size - 1 do
    for x = 0, size - 1 do
      local d = sqrt((x - c) ^ 2 + (y - c) ^ 2) / c
      local a = max(0, 1 - d) ^ (power or 1.6)
      img:setPixel(x, y, 1, 1, 1, a)
    end
  end
  local tex = love.graphics.newImage(img)
  tex:setFilter("linear", "linear")
  return tex
end

-- Mesh strip along the track between two offset functions (d in metres from the kerb centreline).
function Gfx.bandMesh(tr, L, d0f, d1f, colorAt, tex)
  local verts = {}
  local function pt(i, d)
    return L.ox + (tr.x[i] + tr.nx[i] * d) * L.ppm, L.oy - (tr.y[i] + tr.ny[i] * d) * L.ppm
  end
  local tw = tex and tex:getWidth() or 1
  for i = 1, tr.n do
    local j = i % tr.n + 1
    local x1, y1 = pt(i, d0f(i))
    local x2, y2 = pt(i, d1f(i))
    local x3, y3 = pt(j, d1f(j))
    local x4, y4 = pt(j, d0f(j))
    local c1, c2 = colorAt(i, 0), colorAt(i, 1)
    local c3, c4 = colorAt(j, 1), colorAt(j, 0)
    local function v(x, y, c) verts[#verts + 1] = { x, y, x / tw, y / tw, c[1], c[2], c[3], c[4] or 1 } end
    v(x1, y1, c1); v(x2, y2, c2); v(x3, y3, c3)
    v(x1, y1, c1); v(x3, y3, c3); v(x4, y4, c4)
  end
  local mesh = love.graphics.newMesh(verts, "triangles", "static")
  if tex then mesh:setTexture(tex) end
  return mesh
end

function Gfx.offsetPoint(tr, L, i, d)
  local k = (i - 1) % tr.n + 1
  return L.ox + (tr.x[k] + tr.nx[k] * d) * L.ppm, L.oy - (tr.y[k] + tr.ny[k] * d) * L.ppm
end

function Gfx.polyline(tr, L, dfun, from, to)
  local pts = {}
  for i = from or 1, to or (tr.n + 1) do
    local k = (i - 1) % tr.n + 1
    local x, y = Gfx.offsetPoint(tr, L, i, dfun(k))
    pts[#pts + 1], pts[#pts + 2] = x, y
  end
  return pts
end

-- Filled disc made of pixel rows (crisp edge at any size).
function Gfx.disc(cx, cy, r, c, a)
  love.graphics.setColor(c[1], c[2], c[3], a or 1)
  for dy = -r, r do
    local hw = floor(sqrt(max(0, r * r + r * 0.6 - dy * dy)) + 0.5)
    love.graphics.rectangle("fill", floor(cx) - hw, floor(cy) + dy, hw * 2 + 1, 1)
  end
end

return Gfx
