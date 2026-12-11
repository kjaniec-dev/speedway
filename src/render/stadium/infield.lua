-- The infield: mown grass (diagonal stripes plus an edge ring), the SPEEDWAY '96 painting,
-- flower bed, referee tower, timing screen. The middle stays calm: the start gantry and the referee
-- banners of the race overlay are drawn there.
local Gfx = require("src.render.stadium.gfx")
local PixelFont = require("src.render.pixelfont")
local Props = require("src.render.stadium.props")
local Stands = require("src.render.stadium.stands")

local Infield = {}

local floor, max = math.floor, math.max
local setc, rect = Gfx.setc, Gfx.rect

function Infield.grass(C)
  local tr, L, P, rnd = C.tr, C.L, C.P, C.rnd
  local grassTex = Gfx.noiseTexture(128, rnd, 0.88, 1.08, 4)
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
  local mesh = love.graphics.newMesh(fan, "fan", "static")
  mesh:setTexture(grassTex)
  love.graphics.setColor(1, 1, 1)
  love.graphics.draw(mesh)
  love.graphics.stencil(function() love.graphics.draw(mesh) end, "replace", 1)
  love.graphics.setStencilTest("equal", 1)

  -- diagonal mowing stripes
  local stripe = max(9, floor(L.ppm * 2.4))
  local k = 0
  for off = -L.h, L.w, stripe do
    k = k + 1
    setc(k % 2 == 0 and g2 or g3, 0.5)
    love.graphics.polygon("fill", off, L.h, off + stripe, L.h, off + stripe + L.h, 0, off + L.h, 0)
  end
  -- a ring mown parallel to the kerb (a different cut direction, with a light edge)
  love.graphics.setLineStyle("rough")
  love.graphics.setLineWidth(max(3, floor(L.ppm * 1.4)))
  setc(g3, 0.55)
  love.graphics.line(Gfx.polyline(tr, L, function() return -(tr.infield + 0.9) end))
  love.graphics.setLineWidth(1)
  setc(P.grass_light, 0.35)
  love.graphics.line(Gfx.polyline(tr, L, function() return -(tr.infield + 1.65) end))
  setc(g2, 0.7)
  love.graphics.line(Gfx.polyline(tr, L, function() return -(tr.infield + 0.2) end))
  C.infieldStencil = true
end

-- Paint on grass: a darker offset copy under the lettering, both slightly translucent
local function paintText(text, cx, y, scale, fill, ink, a)
  local w = PixelFont.width(text, scale)
  local x = floor(cx - w / 2)
  PixelFont.print(text, x + scale, y + scale, { ink[1], ink[2], ink[3], a * 0.55 }, scale, false)
  PixelFont.print(text, x, y, { fill[1], fill[2], fill[3], a }, scale, false)
end

function Infield.logo(C)
  local L, P = C.L, C.P
  local lg = C.spec.logo
  local big = C.big
  local oy = floor(L.oy)
  local cxL = floor(L.ox - 16.5 * L.ppm)
  local sw, sy = big and 2 or 1, big and 4 or 3
  -- word mark with the year big beneath it, painted semi-opaque on the grass
  local ty = oy - (big and 20 or 15)
  paintText(lg.word, cxL, ty, sw, P.logoWhite, P.logoInk, 0.80)
  paintText(lg.year, cxL, ty + (big and 22 or 12), sy, P.logoGold, P.logoInk, 0.86)
  -- chequered ribbons above and below
  local rw = big and 96 or 70
  for i = 0, rw / 4 - 1 do
    local c = (i % 2 == 0) and P.logoWhite or P.logoInk
    setc(c, 0.55)
    rect(cxL - rw / 2 + i * 4, ty - 6, 4, 2)
    setc(i % 2 == 0 and P.logoInk or P.logoWhite, 0.55)
    rect(cxL - rw / 2 + i * 4, ty - 4, 4, 2)
  end
  -- roundel on the right-hand side of the infield
  local rx, ry = floor(L.ox + 14 * L.ppm), oy + (big and 4 or 3)
  local r = big and 22 or 16
  Gfx.disc(rx, ry, r, P.logoInk, 0.45)
  Gfx.disc(rx, ry, r - 2, P.logoWhite, 0.78)
  Gfx.disc(rx, ry, r - 5, P.logoRed, 0.85)
  Gfx.disc(rx, ry, r - 8, P.logoGold, 0.9)
  PixelFont.outlinedCentered("96", rx, ry - (big and 5 or 4), { P.logoInk[1], P.logoInk[2], P.logoInk[3], 0.95 },
    big and 2 or 1, { 1, 1, 1, 0.0 })
  -- flower bed arrow pointing at the start line
  for i = 0, 12 do
    local col = C.spec.logo.bedRGB[i % #C.spec.logo.bedRGB + 1]
    setc(col, 0.95)
    rect(rx - 30 + i * 4 + (i % 2), ry + r + 6 + (i % 3), 2, 2)
  end
end

-- Low sponsor boards standing on the grass behind the kerb (infield side of both straights)
function Infield.boards(C)
  local list = C.sponsorsRGB
  local k = 3
  for _, b in ipairs(C.plan.infieldBoards) do
    local x = b.x0
    if not C.night then
      setc(C.P.fence_shadow, 0.28)
      rect(b.x0 + 2, b.y + b.h, b.x1 - b.x0, 2)
    end
    while x < b.x1 - 10 do
      k = k % #list + 1
      local s = list[k]
      local w = math.min(PixelFont.width(s.text) + 8, b.x1 - x)
      Stands.drawBoard(C, x, b.y, w, b.h, s, false)
      x = x + w
    end
  end
end

local function tower(C, x, y)
  local P = C.P
  -- long soft shadow towards the lower right (day)
  if not C.night then
    setc(P.fence_shadow, 0.30)
    love.graphics.polygon("fill", x - 6, y + 3, x + 7, y + 3, x + 24, y + 15, x + 8, y + 15)
  end
  -- stilts and stair
  setc(P.steel_dark)
  rect(x - 7, y - 2, 2, 5)
  rect(x + 5, y - 2, 2, 5)
  setc(P.concrete_dark)
  rect(x - 8, y + 2, 16, 2)
  for i = 0, 4 do rect(x + 8 + i, y + 3 - i, 1, 2) end
  -- cabin
  setc({ 0.94, 0.94, 0.9 })
  rect(x - 8, y - 11, 16, 10)
  setc({ 0.74, 0.76, 0.8 })
  rect(x - 8, y - 2, 16, 1)
  setc({ 0.09, 0.14, 0.22 })
  rect(x - 7, y - 9, 14, 5)
  setc(P.glass_sky, 0.55)
  rect(x - 7, y - 9, 14, 1)
  rect(x - 4, y - 8, 1, 4)
  rect(x + 1, y - 8, 1, 4)
  setc({ 0.12, 0.14, 0.18 })
  rect(x - 8, y - 11, 1, 10)
  rect(x + 7, y - 11, 1, 10)
  -- referee silhouette and a monitor
  setc({ 0.9, 0.7, 0.5 })
  rect(x - 3, y - 7, 2, 2)
  setc({ 0.95, 0.95, 0.2 })
  rect(x - 4, y - 5, 4, 2)
  if C.night then C.emit(x - 7, y - 9, 14, 5, 1.0, 0.85, 0.5, 0.7) end
  -- roof slab with overhang, red with a bright front edge
  setc(P.fence_shadow, 0.3)
  rect(x - 8, y - 11, 18, 2)
  setc({ 0.78, 0.18, 0.14 })
  rect(x - 10, y - 17, 20, 6)
  setc({ 0.95, 0.4, 0.3 })
  rect(x - 10, y - 17, 20, 1)
  setc({ 0.5, 0.1, 0.09 })
  rect(x - 10, y - 12, 20, 1)
  setc({ 1, 1, 1 }, 0.6)
  for i = 0, 8 do rect(x - 9 + i * 2, y - 16, 1, 4) end
  -- speaker horns, antenna, animated pennant
  setc({ 0.12, 0.13, 0.17 })
  rect(x - 10, y - 21, 4, 3)
  rect(x + 6, y - 21, 4, 3)
  setc(P.steel_dark)
  rect(x - 9, y - 18, 1, 2)
  rect(x + 7, y - 18, 1, 2)
  setc(P.steel_dark)
  rect(x + 3, y - 28, 1, 11)
  C.anim:add(x + 4, y - 29, 8, 7, 6.0, 0, function(k)
    Props.flagFrame(C, x + 4, y - 28, 7, 4, k, { 0.95, 0.9, 0.2 }, { 0.9, 0.2, 0.15 })
  end)
end

function Infield.refTower(C)
  tower(C, C.plan.refTower.x, C.plan.refTower.y)
  -- flower bed ring round the tower's foot
  local x, y = C.plan.refTower.x, C.plan.refTower.y
  local beds = C.spec.logo.bedRGB
  for i = 0, 11 do
    local a = i / 12 * 6.283
    setc(beds[i % #beds + 1])
    rect(x + math.cos(a) * 15 - 1, y + 6 + math.sin(a) * 4, 2, 2)
  end
end

function Infield.timing(C)
  local P = C.P
  local t = C.plan.timing
  local x, y, w, h = t.x - floor(t.w / 2), t.y - t.h, t.w, t.h
  -- shadow, posts, frame
  if not C.night then
    setc(P.fence_shadow, 0.3)
    rect(x + 3, y + h + 1, w, 3)
  end
  setc(P.steel_dark)
  rect(x + 4, y + h - 2, 2, 7)
  rect(x + w - 6, y + h - 2, 2, 7)
  setc({ 0.14, 0.15, 0.2 })
  rect(x, y, w, h)
  setc(P.steel)
  rect(x, y, w, 1)
  setc({ 0.02, 0.04, 0.08 })
  rect(x + 2, y + 2, w - 4, h - 4)
  setc({ 0.35, 0.95, 0.5 })
  for r = 0, 2 do
    rect(x + 4, y + 4 + r * 5, 4, 3)
    setc({ 1, 0.85, 0.2 })
    rect(x + 10, y + 4 + r * 5, w - 18 - r * 3, 3)
    setc({ 0.35, 0.95, 0.5 })
  end
  setc(P.logoGold)
  rect(x + 2, y + 2, w - 4, 1)
  if C.night then C.emit(x + 2, y + 2, w - 4, h - 4, 0.3, 0.45, 0.4, 1) end
  local px, py = x + w - 6, y + h - 6
  C.anim:add(px, py, 3, 3, 2.2, 1, function(k)
    setc(k % 2 == 1 and { 1, 0.2, 0.1 } or { 0.3, 0.06, 0.05 })
    rect(px, py, 2, 2)
  end)
end

return Infield
