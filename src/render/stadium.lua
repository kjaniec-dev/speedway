-- Stadium renderer (G2): builds the static stadium art once per resolution from the track geometry
-- (src/sim/track) and an art specification (stadiums/<id>.lua). The renderer is generic: a new
-- stadium is a new spec. Visible track boundaries come straight from the simulation geometry,
-- nothing here changes how the track behaves. Visual randomness uses its own seeded generator.
--
-- Returns an `art` table: { base = canvas, light = canvas|nil, glow = canvas|nil }.
--   base  everything static (concourse, stands, dirt, kerb, fence, structures, floodlight masts)
--   light multiply layer for the floodlit look (ambient + light pools); nil in daylight
--   glow  additive layer (lamp glow, lit boards); nil in daylight
local Track = require("src.sim.track")
local Layout = require("src.render.layout")
local PixelFont = require("src.render.pixelfont")

local Stadium = {}

local floor, ceil, max, min, sin, sqrt, abs =
  math.floor, math.ceil, math.max, math.min, math.sin, math.sqrt, math.abs

-- Colour helpers ---------------------------------------------------------------------------------

local function hex(s)
  return { tonumber(s:sub(2, 3), 16) / 255, tonumber(s:sub(4, 5), 16) / 255, tonumber(s:sub(6, 7), 16) / 255 }
end

local function mix(a, b, t)
  return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t }
end

local function shade(c, f) return { min(1, c[1] * f), min(1, c[2] * f), min(1, c[3] * f) } end

local function setc(c, a) love.graphics.setColor(c[1], c[2], c[3], a or 1) end

local function rect(x, y, w, h) love.graphics.rectangle("fill", floor(x), floor(y), floor(w), floor(h)) end

-- Tileable posterised value noise (power-of-two size: WebGL1 cannot repeat other sizes).
local function noiseTexture(size, rnd, lo, hi, levels, octaves)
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
local function radialSprite(size, power)
  local img = love.image.newImageData(size, size)
  local c = (size - 1) / 2
  for y = 0, size - 1 do
    for x = 0, size - 1 do
      local d = sqrt((x - c) ^ 2 + (y - c) ^ 2) / c
      local a = max(0, 1 - d)
      a = a ^ (power or 1.6)
      img:setPixel(x, y, 1, 1, 1, a)
    end
  end
  local tex = love.graphics.newImage(img)
  tex:setFilter("linear", "linear")
  return tex
end

-- Track-space geometry helpers --------------------------------------------------------------------

local function bandMesh(tr, L, d0f, d1f, colorAt, tex)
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
    local function v(x, y, c) verts[#verts + 1] = { x, y, x / tw, y / tw, c[1], c[2], c[3], 1 } end
    v(x1, y1, c1); v(x2, y2, c2); v(x3, y3, c3)
    v(x1, y1, c1); v(x3, y3, c3); v(x4, y4, c4)
  end
  local mesh = love.graphics.newMesh(verts, "triangles", "static")
  if tex then mesh:setTexture(tex) end
  return mesh
end

local function offsetPoint(tr, L, i, d)
  local k = (i - 1) % tr.n + 1
  return L.ox + (tr.x[k] + tr.nx[k] * d) * L.ppm, L.oy - (tr.y[k] + tr.ny[k] * d) * L.ppm
end

local function polyline(tr, L, dfun, from, to)
  local pts = {}
  for i = from or 1, to or (tr.n + 1) do
    local k = (i - 1) % tr.n + 1
    local x, y = offsetPoint(tr, L, i, dfun(k))
    pts[#pts + 1], pts[#pts + 2] = x, y
  end
  return pts
end

-- Surroundings -------------------------------------------------------------------------------------

local function drawConcourse(P, L, rnd)
  setc(P.concourse)
  rect(0, 0, L.w, L.h)
  local tex = noiseTexture(128, rnd, 0.9, 1.06, 5)
  setc(P.concourse)
  love.graphics.draw(tex, love.graphics.newQuad(0, 0, L.w, L.h, 128, 128), 0, 0)
  -- paving tiles
  setc(P.concourse_tile, 0.35)
  for y = 0, L.h, 16 do rect(0, y, L.w, 1) end
  for x = 0, L.w, 16 do rect(x, 0, 1, L.h) end
  -- stains / patches
  for _ = 1, 60 do
    setc(shade(P.concourse, 0.85 + rnd:random() * 0.1), 0.5)
    rect(rnd:random(0, L.w), rnd:random(0, L.h), rnd:random(2, 7), rnd:random(1, 3))
  end
end

local function drawPerson(rnd, crowd, x, y)
  local shirt = crowd.shirtsRGB[rnd:random(1, #crowd.shirtsRGB)]
  local roll = rnd:random()
  setc(shade(shirt, 0.78))
  rect(x - 1, y + 2, 4, 2)
  setc(shirt)
  rect(x - 1, y + 2, 3, 1)
  if roll < 0.14 then -- cap / hat in a shirt colour
    setc(crowd.shirtsRGB[rnd:random(1, #crowd.shirtsRGB)])
    rect(x, y, 2, 2)
  else
    local skin, hair = crowd.skinRGB, crowd.hairRGB
    setc(rnd:random() < 0.55 and skin[rnd:random(1, #skin)] or hair[rnd:random(1, #hair)])
    rect(x, y, 2, 2)
    if roll > 0.8 then setc(crowd.hairRGB[rnd:random(1, #crowd.hairRGB)]); rect(x, y, 2, 1) end
  end
end

-- One grandstand + its advertising boards. `top` = true: the front (track side) is its lower edge.
local function drawStand(spec, L, rnd, top)
  local P = spec.palette
  local cfg = top and spec.stands.top or spec.stands.bottom
  local x0, x1 = cfg.margin, L.w - cfg.margin
  local frontY, backY, boardY
  if top then
    boardY = floor(L.trackTop) - 9
    frontY = boardY - 1
    backY = L.hudTop + 3
  else
    boardY = ceil(L.trackBottom) + 1
    frontY = boardY + 9 + 1
    backY = L.h - L.hudBottom - 3
  end
  local depth = abs(frontY - backY)
  if depth < 10 then return end
  -- depth coordinate d: 0 at the front edge, growing towards the back wall
  local function Y(d) return top and (frontY - d) or (frontY + d) end
  local function drect(x, d0, w, d1)
    local ya, yb = Y(d0), Y(d1)
    rect(x, min(ya, yb), w, abs(yb - ya))
  end
  local rowH = depth > 40 and 6 or 5
  local roofD = max(6, floor(depth * cfg.roofDepth))
  local seatD = depth - roofD

  setc(P.concrete_dark)
  drect(x0, 0, x1 - x0, depth)
  -- seating tiers
  local rows = max(2, floor(seatD / rowH))
  local aisles = {}
  for ax = x0 + 46, x1 - 30, 92 do aisles[#aisles + 1] = ax end
  for r = 0, rows - 1 do
    local d0 = r * rowH
    local shadeF = 1.0 - 0.07 * (r / rows)
    setc(shade(P.concrete, shadeF))
    drect(x0, d0, x1 - x0, d0 + rowH)
    setc(P.concrete_light)
    drect(x0, d0 + rowH - 1, x1 - x0, d0 + rowH) -- step edge highlight (towards the back)
    setc(P.concrete_dark)
    drect(x0, d0, x1 - x0, d0 + 1)
    for px = x0 + 2 + rnd:random(0, 2), x1 - 4, 4 do
      local inAisle = false
      for _, ax in ipairs(aisles) do if abs(px - ax) < 5 then inAisle = true end end
      if not inAisle and rnd:random() < spec.crowd.density then
        drawPerson(rnd, spec.crowd, px, Y(d0 + rowH - 1) - (top and 0 or rowH - 3))
      end
    end
  end
  -- aisle stairs
  for _, ax in ipairs(aisles) do
    setc(P.concrete_light)
    drect(ax - 3, 0, 6, seatD)
    setc(P.concrete_dark, 0.7)
    for d = 1, seatD, 2 do drect(ax - 3, d, 6, d + 1) end
    setc(P.roof_edge, 0.85)
    drect(ax - 3, 0, 1, seatD)
    drect(ax + 2, 0, 1, seatD)
  end
  -- front barrier
  setc(P.concrete_light)
  drect(x0, 0, x1 - x0, 1)
  setc(P.concrete_dark)
  drect(x0, 1, x1 - x0, 2)
  -- roof canopy (covers the rear of the stand) with a bright lip and the shadow it casts forward
  local lipD = seatD
  setc(P.sky_shadow, 0.42)
  drect(x0, lipD - 7, x1 - x0, lipD)
  setc(P.sky_shadow, 0.25)
  drect(x0, lipD - 12, x1 - x0, lipD - 7)
  setc(P.roof)
  drect(x0, lipD, x1 - x0, depth)
  setc(P.roof_dark)
  for x = x0 + 12, x1 - 4, 24 do drect(x, lipD + 1, 1, depth) end
  setc(shade(P.roof, 1.06))
  drect(x0, lipD + 2, x1 - x0, lipD + 3)
  setc(P.roof_edge)
  drect(x0, lipD, x1 - x0, lipD + 1)
  setc(P.roof_dark)
  drect(x0, lipD + 1, x1 - x0, lipD + 2)
  -- fascia band along the lip: navy with a white stripe, plus a soft gradient toward the back wall
  setc({ 0.12, 0.17, 0.33 })
  drect(x0, lipD + 3, x1 - x0, lipD + 6)
  setc({ 0.9, 0.2, 0.16 })
  drect(x0, lipD + 5, x1 - x0, lipD + 6)
  for k = 0, 3 do
    setc(P.roof_dark, 0.10 + 0.05 * k)
    drect(x0, depth - 4 + k, x1 - x0, depth - 3 + k)
  end
  -- roof support struts at the lip
  setc(P.concrete_dark)
  for x = x0 + 12, x1 - 4, 24 do drect(x - 1, lipD - 2, 3, lipD) end
  -- stand end walls
  setc(P.concrete_dark)
  drect(x0 - 2, 0, 2, depth)
  drect(x1, 0, 2, depth)

  -- advertising boards in front of the stand
  local bx = x0
  local si = 1
  local sp = spec.sponsors
  while bx < x1 do
    local s = sp[(si - 1) % #sp + 1]
    local w = min(PixelFont.width(s.text) + 14, x1 - bx)
    local bg, fg = hex(s.bg), hex(s.fg)
    setc(bg)
    rect(bx, boardY, w, 9)
    setc(shade(bg, 1.25))
    rect(bx, boardY, w, 1)
    setc(shade(bg, 0.6))
    rect(bx, boardY + 8, w, 1)
    setc(P.fence_shadow, 0.9)
    rect(bx + w - 1, boardY, 1, 9)
    if w >= PixelFont.width(s.text) + 10 then
      PixelFont.print(s.text, bx + floor((w - PixelFont.width(s.text)) / 2), boardY + 1, fg, 1, false)
    end
    bx = bx + w
    si = si + 1
  end
  -- shadow of the boards on the ground in front of them
  setc(P.fence_shadow, 0.35)
  rect(x0, top and boardY + 9 or boardY - 1, x1 - x0, 1)
end

-- Floodlight tower: mast shears up the screen with height (same oblique projection as the sprites).
local function drawTower(P, bx, by)
  local H = 34
  -- long shadow towards the lower right
  setc(P.fence_shadow, 0.28)
  love.graphics.setLineWidth(2)
  love.graphics.line(bx, by, bx + 0.6 * H, by + 0.67 * H)
  rect(bx + 0.6 * H - 8, by + 0.67 * H - 2, 18, 6)
  -- base
  setc(P.concrete_dark)
  rect(bx - 4, by - 2, 9, 5)
  setc(P.concrete_light)
  rect(bx - 4, by - 2, 9, 1)
  -- mast
  setc(P.concrete)
  rect(bx - 1, by - H, 3, H)
  setc(P.roof_edge, 0.7)
  rect(bx - 1, by - H, 1, H)
  setc(P.concrete_dark)
  for y = by - H + 4, by - 2, 6 do rect(bx - 2, y, 5, 1) end
  -- lamp bank
  local lx, ly = bx - 10, by - H - 8
  setc(P.fence_shadow)
  rect(lx - 1, ly - 1, 22, 10)
  setc(P.concrete_dark)
  rect(lx, ly, 20, 8)
  for i = 0, 5 do
    for j = 0, 1 do
      setc({ 1, 0.96, 0.78 })
      rect(lx + 1 + i * 3, ly + 1 + j * 4, 2, 3)
      setc({ 1, 1, 1 })
      rect(lx + 1 + i * 3, ly + 1 + j * 4, 1, 1)
    end
  end
  return lx + 10, ly + 4
end

local function drawRefTower(P, x, y)
  -- shadow
  setc(P.fence_shadow, 0.3)
  love.graphics.polygon("fill", x - 7, y + 3, x + 7, y + 3, x + 19, y + 14, x + 5, y + 14)
  -- legs / base platform
  setc(P.concrete_dark)
  rect(x - 7, y - 1, 14, 4)
  setc(P.concrete_light)
  rect(x - 7, y - 1, 14, 1)
  -- cabin front wall
  setc({ 0.94, 0.94, 0.9 })
  rect(x - 7, y - 10, 14, 9)
  setc({ 0.74, 0.76, 0.8 })
  rect(x - 7, y - 2, 14, 1)
  -- window band
  setc({ 0.09, 0.14, 0.22 })
  rect(x - 6, y - 8, 12, 4)
  setc({ 0.45, 0.7, 0.95 }, 0.6)
  rect(x - 6, y - 8, 12, 1)
  rect(x - 3, y - 7, 1, 3)
  setc({ 0.12, 0.14, 0.18 })
  rect(x - 7, y - 10, 1, 9)
  rect(x + 6, y - 10, 1, 9)
  -- roof slab (sheared up)
  setc({ 0.78, 0.18, 0.14 })
  rect(x - 9, y - 16, 18, 6)
  setc({ 0.95, 0.4, 0.3 })
  rect(x - 9, y - 16, 18, 1)
  setc({ 0.5, 0.1, 0.09 })
  rect(x - 9, y - 11, 18, 1)
  -- antenna + flag
  setc(P.concrete_dark)
  rect(x + 6, y - 26, 1, 10)
  setc({ 0.95, 0.95, 0.2 })
  rect(x + 7, y - 26, 5, 3)
end

-- Public: build ------------------------------------------------------------------------------------

function Stadium.build(tr, L, opts)
  opts = opts or {}
  local spec = opts.spec or require("stadiums." .. tr.def.id)
  local look = opts.look or "day"
  local rnd = love.math.newRandomGenerator(spec.seed or 1)
  local P = {}
  for k, v in pairs(spec.palette) do
    if type(v) == "string" then P[k] = hex(v)
    else P[k] = {}; for i, s in ipairs(v) do P[k][i] = hex(s) end end
  end
  spec.palette_ = P
  local crowd = spec.crowd
  crowd.shirtsRGB, crowd.skinRGB, crowd.hairRGB = {}, {}, {}
  for _, s in ipairs(crowd.shirts) do crowd.shirtsRGB[#crowd.shirtsRGB + 1] = hex(s) end
  for _, s in ipairs(crowd.skin) do crowd.skinRGB[#crowd.skinRGB + 1] = hex(s) end
  for _, s in ipairs(crowd.hair) do crowd.hairRGB[#crowd.hairRGB + 1] = hex(s) end
  local sp2 = { palette = P, sponsors = spec.sponsors, stands = spec.stands, crowd = crowd }

  local base = love.graphics.newCanvas(L.w, L.h)
  base:setFilter("nearest", "nearest")
  love.graphics.push("all")
  love.graphics.setCanvas({ base, stencil = true })
  love.graphics.clear(P.concourse)
  love.graphics.setLineStyle("rough")
  love.graphics.setColor(1, 1, 1)

  drawConcourse(P, L, rnd)
  drawStand(sp2, L, rnd, true)
  drawStand(sp2, L, rnd, false)

  -- run-off apron around the track (rubberised asphalt) with a painted edge line
  local asphaltTex = noiseTexture(128, rnd, 0.82, 1.1, 5)
  local apron = bandMesh(tr, L, function(i) return tr.w[i] end, function(i) return tr.w[i] + 1.4 end,
    function() return P.asphalt end, asphaltTex)
  love.graphics.setColor(1, 1, 1)
  love.graphics.draw(apron)
  setc(P.asphalt_line, 0.55)
  love.graphics.setLineWidth(1)
  love.graphics.line(polyline(tr, L, function(i) return tr.w[i] + 1.4 end))

  -- racing surface ---------------------------------------------------------------------------------
  local dirtTex = noiseTexture(256, rnd, 0.80, 1.14, 6)
  local cIn, cMid, cOut = P.dirt_inside, P.dirt_mid, P.dirt_outside
  local function dirtColour(u)
    if u < 0.5 then return mix(cIn, cMid, u / 0.5) end
    return mix(cMid, cOut, (u - 0.5) / 0.5)
  end
  local bands = 10
  love.graphics.setColor(1, 1, 1, 1)
  for k = 0, bands - 1 do
    local u0, u1 = k / bands, (k + 1) / bands
    local mesh = bandMesh(tr, L, function(i) return tr.w[i] * u0 end, function(i) return tr.w[i] * u1 end,
      function(_, side) return dirtColour(side == 0 and u0 or u1) end, dirtTex)
    love.graphics.draw(mesh)
  end
  -- second, coarser texture layer: large clumps (breaks up the repeat)
  local clumpTex = noiseTexture(256, rnd, 0.9, 1.1, 4, { { 64, 0.5 }, { 32, 0.35 }, { 16, 0.15 } })
  love.graphics.setBlendMode("multiply", "premultiplied")
  love.graphics.setColor(1, 1, 1, 1)
  for k = 0, bands - 1 do
    local u0, u1 = k / bands, (k + 1) / bands
    local m = bandMesh(tr, L, function(i) return tr.w[i] * u0 end, function(i) return tr.w[i] * u1 end,
      function() return { 1, 1, 1 } end, clumpTex)
    love.graphics.draw(m)
  end
  love.graphics.setBlendMode("alpha")
  -- raked grooves (visual wear only): thin dark lines with a light ridge beside them
  love.graphics.setLineWidth(1)
  local lanes = { 0.10, 0.19, 0.28, 0.37, 0.46, 0.56, 0.66, 0.76, 0.86 }
  for li, u in ipairs(lanes) do
    local phase = li * 1.7
    local darkPts, lightPts = {}, {}
    for i = 1, tr.n + 1 do
      local k = (i - 1) % tr.n + 1
      local wob = 0.012 * sin(k * 0.09 + phase) + 0.008 * sin(k * 0.23 + phase * 2)
      local d = tr.w[k] * (u + wob)
      local x, y = offsetPoint(tr, L, k, d)
      darkPts[#darkPts + 1], darkPts[#darkPts + 2] = x, y
      lightPts[#lightPts + 1], lightPts[#lightPts + 2] = x + 1, y - 1
    end
    setc(P.dirt_light, 0.10 + 0.04 * (li % 2))
    love.graphics.line(lightPts)
    setc(P.dirt_dark, 0.16 + 0.05 * (li % 3))
    love.graphics.line(darkPts)
  end
  -- polished racing line (inside lanes get a smooth, darker sheen)
  do
    local pts = {}
    for i = 1, tr.n + 1 do
      local x, y = offsetPoint(tr, L, i, tr.w[(i - 1) % tr.n + 1] * 0.22)
      pts[#pts + 1], pts[#pts + 2] = x, y
    end
    setc(P.dirt_dark, 0.12)
    love.graphics.setLineWidth(max(3, floor(L.ppm * 0.9)))
    love.graphics.line(pts)
  end
  -- pebbles and loose cushion near the outside
  for _ = 1, 2600 do
    local i = rnd:random(1, tr.n)
    local u = 0.55 + rnd:random() * 0.45
    if rnd:random() < u then
      local x, y = offsetPoint(tr, L, i, tr.w[i] * u)
      local light = rnd:random() < 0.55
      setc(light and P.dirt_light or P.dirt_dark, 0.35 + rnd:random() * 0.25)
      rect(x, y, 1, 1)
    end
  end

  -- infield -----------------------------------------------------------------------------------------
  local grassTex = noiseTexture(128, rnd, 0.88, 1.08, 4)
  local cx, cy = 0, 0
  for i = 1, tr.n do cx, cy = cx + tr.x[i], cy + tr.y[i] end
  cx, cy = cx / tr.n, cy / tr.n
  local g1, g2, g3 = P.grass[1], P.grass[2], P.grass[3]
  local fan = { { L.ox + cx * L.ppm, L.oy - cy * L.ppm, 0, 0, g1[1], g1[2], g1[3], 1 } }
  for i = 1, tr.n + 1 do
    local k = (i - 1) % tr.n + 1
    local x, y = L.ox + tr.x[k] * L.ppm, L.oy - tr.y[k] * L.ppm
    fan[#fan + 1] = { x, y, x / 128, y / 128, g1[1], g1[2], g1[3], 1 }
  end
  fan[1][3], fan[1][4] = fan[1][1] / 128, fan[1][2] / 128
  local grassMesh = love.graphics.newMesh(fan, "fan", "static")
  grassMesh:setTexture(grassTex)
  love.graphics.setColor(1, 1, 1)
  love.graphics.draw(grassMesh)
  love.graphics.stencil(function() love.graphics.draw(grassMesh) end, "replace", 1)
  love.graphics.setStencilTest("equal", 1)
  -- mowing stripes (along the long axis), alternating light and dark with a soft highlight
  local stripe = max(8, floor(L.ppm * 2.6))
  local sy0 = floor(L.oy - 20 * L.ppm)
  local n = 0
  for y = sy0, sy0 + 40 * L.ppm, stripe do
    n = n + 1
    setc(n % 2 == 0 and g2 or g3, 0.55)
    rect(0, y, L.w, stripe)
  end
  setc(g3, 0.18)
  for y = sy0, sy0 + 40 * L.ppm, stripe * 2 do rect(0, y, L.w, 1) end
  -- infield painted text
  local words = {}
  for w in (tr.def.name or ""):upper():gmatch("%S+") do words[#words + 1] = w end
  local right = table.remove(words) or ""
  local left = table.concat(words, " ")
  PixelFont.printCentered(left, floor(L.ox - 20 * L.ppm), floor(L.oy) - 7, { 1, 1, 1, 0.20 }, 2, false)
  PixelFont.printCentered(right, floor(L.ox + 20 * L.ppm), floor(L.oy) - 7, { 1, 1, 1, 0.20 }, 2, false)
  love.graphics.setStencilTest()

  -- inner grass edge: darker strip + kerb --------------------------------------------------------------
  setc(P.grass_edge)
  love.graphics.setLineWidth(3)
  love.graphics.line(polyline(tr, L, function() return -tr.infield end))
  setc(shade(P.grass_edge, 1.5), 0.9)
  love.graphics.setLineWidth(1)
  love.graphics.line(polyline(tr, L, function() return -tr.infield + 0.2 end))
  -- kerb: alternating blocks (white / red) on the infield side of the surface edge
  do
    local seg = max(1, floor(3.2 / (tr.length / tr.n)))
    love.graphics.setLineWidth(max(3, floor(L.ppm * 0.45)))
    local idx = 0
    for i = 1, tr.n, seg do
      local pts = {}
      for k = i, min(i + seg, tr.n + 1) do
        local x, y = offsetPoint(tr, L, k, -0.28)
        pts[#pts + 1], pts[#pts + 2] = x, y
      end
      idx = idx + 1
      setc(idx % 2 == 0 and P.kerb_b or P.kerb_a)
      if #pts >= 4 then love.graphics.line(pts) end
    end
    setc(P.fence_shadow, 0.35)
    love.graphics.setLineWidth(1)
    love.graphics.line(polyline(tr, L, function() return -0.62 end))
    setc({ 1, 1, 1 }, 0.55)
    love.graphics.line(polyline(tr, L, function() return -0.02 end))
  end

  -- air fence: inflatable blocks in two colours with a bright top edge and a cast shadow ------------
  do
    local seg = max(1, floor(3.0 / (tr.length / tr.n)))
    local idx = 0
    setc(P.fence_shadow, 0.40)
    love.graphics.setLineWidth(3)
    love.graphics.line(polyline(tr, L, function(i) return tr.w[i] + 0.78 end))
    for i = 1, tr.n, seg do
      local pa, pb = {}, {}
      for k = i, min(i + seg, tr.n + 1) do
        local kk = (k - 1) % tr.n + 1
        local x, y = offsetPoint(tr, L, k, tr.w[kk] + 0.10)
        local x2, y2 = offsetPoint(tr, L, k, tr.w[kk] + 0.62)
        pa[#pa + 1], pa[#pa + 2] = x, y
        pb[#pb + 1], pb[#pb + 2] = x2, y2
      end
      idx = idx + 1
      local c = (idx % 3 == 0) and P.fence_b or P.fence_a
      love.graphics.setLineWidth(max(3, floor(L.ppm * 0.62)))
      -- the block: fat line along the centre of the pa/pb pair
      local mid = {}
      for q = 1, #pa, 2 do mid[#mid + 1] = (pa[q] + pb[q]) / 2; mid[#mid + 1] = (pa[q + 1] + pb[q + 1]) / 2 end
      setc(c)
      if #mid >= 4 then love.graphics.line(mid) end
      -- block seam
      setc(shade(c, 0.55))
      love.graphics.setLineWidth(1)
      if #pa >= 2 then love.graphics.line(pa[1], pa[2], pb[1], pb[2]) end
    end
    setc({ 1, 1, 1 }, 0.55)
    love.graphics.setLineWidth(1)
    love.graphics.line(polyline(tr, L, function(i) return tr.w[i] + 0.10 end))
    setc(P.fence_shadow, 0.5)
    love.graphics.line(polyline(tr, L, function(i) return tr.w[i] + 0.68 end))
  end

  -- start / finish line: chequered strip across the surface -------------------------------------------
  do
    local x0, y0 = Track.pointAt(tr, 0, 0)
    local x1, y1 = Track.pointAt(tr, 0, tr.w[1])
    local ax, ay = Layout.toScreen(L, x0, y0)
    local bx, by = Layout.toScreen(L, x1, y1)
    local len = sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
    local steps = floor(len / 2)
    for i = 0, steps do
      local t = i / steps
      local px, py = ax + (bx - ax) * t, ay + (by - ay) * t
      for r = 0, 1 do
        setc(((i + r) % 2 == 0) and { 0.96, 0.96, 0.96 } or { 0.08, 0.08, 0.1 }, 0.92)
        rect(px - 1 + r * 2, py, 2, 2)
      end
    end
    -- starting-gate machine on the infield side and a post on the fence side
    setc(P.fence_shadow, 0.35)
    rect(ax - 3, ay - 5, 11, 8)
    setc({ 0.2, 0.22, 0.27 })
    rect(ax - 5, ay - 8, 10, 7)
    setc({ 0.95, 0.72, 0.1 })
    rect(ax - 5, ay - 8, 10, 2)
    setc({ 0.1, 0.1, 0.12 })
    for k = 0, 4 do rect(ax - 5 + k * 2, ay - 8, 1, 2) end
    setc({ 0.62, 0.66, 0.74 })
    rect(ax - 4, ay - 5, 8, 1)
    setc(P.fence_shadow, 0.3)
    rect(bx - 1, by - 2, 4, 4)
    setc({ 0.85, 0.85, 0.9 })
    rect(bx - 2, by - 3, 3, 5)
  end

  -- infield structures: referee tower, pits -----------------------------------------------------------
  do
    local tx, ty = Layout.toScreen(L, spec.tower.x, spec.tower.y)
    drawRefTower(P, floor(tx), floor(ty))
  end

  -- floodlight towers (drawn last: tall objects overlap what is behind them) ------------------------
  local lamps = {}
  local b = tr.bounds
  local ins = spec.floodlights.inset
  for _, c in ipairs({ { -1, 1 }, { 1, 1 }, { -1, -1 }, { 1, -1 } }) do
    local sx, sy = Layout.toScreen(L, c[1] * (b.maxX + ins), c[2] * (b.maxY + ins))
    sx = max(14, min(L.w - 14, sx))
    local gx, gy = drawTower(P, floor(sx), floor(sy))
    lamps[#lamps + 1] = { gx, gy, c[1], c[2], floor(sx), floor(sy) }
  end
  love.graphics.pop()

  -- lighting layers ---------------------------------------------------------------------------------
  local light, glow
  if look == "night" then
    local lk = spec.look.night
    local amb, pool = hex(lk.ambient), hex(lk.pool)
    light = love.graphics.newCanvas(L.w, L.h)
    glow = love.graphics.newCanvas(L.w, L.h)
    local sprite = radialSprite(256, 1.15)
    local small = radialSprite(64, 2.0)
    love.graphics.push("all")
    love.graphics.setCanvas(light)
    love.graphics.clear(amb[1], amb[2], amb[3], 1)
    love.graphics.setBlendMode("add")
    for _, lp in ipairs(lamps) do
      -- each tower lights the track from its corner; the pool is centred towards the track
      local px = lp[5] - lp[3] * 160
      local py = lp[6] + lp[4] * -60
      local k = lk.poolStrength * 0.62
      love.graphics.setColor(pool[1] * k, pool[2] * k, pool[3] * k, 1)
      love.graphics.draw(sprite, px - 330, py - 330, 0, 330 / 128, 330 / 128)
      -- the bank's own bright spot
      love.graphics.setColor(0.8, 0.75, 0.55, 1)
      love.graphics.draw(small, lp[1] - 28, lp[2] - 28, 0, 56 / 64, 56 / 64)
    end
    love.graphics.pop()
    love.graphics.push("all")
    love.graphics.setCanvas(glow)
    love.graphics.clear(0, 0, 0, 1)
    love.graphics.setBlendMode("add")
    for _, lp in ipairs(lamps) do
      love.graphics.setColor(1, 0.92, 0.7, 0.55)
      love.graphics.draw(small, lp[1] - 30, lp[2] - 30, 0, 60 / 64, 60 / 64)
      love.graphics.setColor(1, 1, 0.9, 0.9)
      love.graphics.draw(small, lp[1] - 11, lp[2] - 11, 0, 22 / 64, 22 / 64)
    end
    love.graphics.pop()
  end
  return { base = base, light = light, glow = glow, lamps = lamps, dirt = P.dirt_mid }
end

return Stadium
