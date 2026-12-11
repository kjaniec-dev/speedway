-- Racing surface and its boundary: run-off apron, textured dirt (ruts, watered line, loose cushion,
-- patches), kerb, air fence, catch fence, ambient occlusion and the cast shadows of the day look.
-- Track geometry is read straight from the simulation's Track; nothing here changes how it behaves.
local Gfx = require("src.render.stadium.gfx")
local Track = require("src.sim.track")
local Layout = require("src.render.layout")
local Plan = require("src.render.stadium.plan")

local Surface = {}

local floor, max, min, sin, sqrt, abs = math.floor, math.max, math.min, math.sin, math.sqrt, math.abs
local setc, rect, shade, mix = Gfx.setc, Gfx.rect, Gfx.shade, Gfx.mix
local offsetPoint, polyline, bandMesh = Gfx.offsetPoint, Gfx.polyline, Gfx.bandMesh

-- value in 0..1 that varies smoothly along the lap (for patchy wear); k is a seed per feature
local function wobble(i, k) return 0.5 + 0.5 * sin(i * 0.037 * (1 + k * 0.31) + k * 2.1) * sin(i * 0.011 + k) end

function Surface.apron(C)
  local tr, L, P = C.tr, C.L, C.P
  local tex = Gfx.noiseTexture(128, C.rnd, 0.82, 1.1, 5)
  local mesh = bandMesh(tr, L, function(i) return tr.w[i] end, function(i) return tr.w[i] + Plan.APRON end,
    function() return P.asphalt end, tex)
  love.graphics.setColor(1, 1, 1)
  love.graphics.draw(mesh)
  setc(P.asphalt_line, 0.55)
  love.graphics.setLineWidth(1)
  love.graphics.line(polyline(tr, L, function(i) return tr.w[i] + Plan.APRON end))
  -- rubber / oil patches on the asphalt
  for _ = 1, 40 do
    local i = C.rnd:random(1, tr.n)
    local x, y = offsetPoint(tr, L, i, tr.w[i] + 0.5 + C.rnd:random() * 0.6)
    setc({ 0.05, 0.05, 0.06 }, 0.22)
    rect(x, y, C.rnd:random(2, 6), C.rnd:random(1, 2))
  end
end

local function dirtColour(P, u)
  if u < 0.5 then return mix(P.dirt_inside, P.dirt_mid, u / 0.5) end
  return mix(P.dirt_mid, P.dirt_outside, (u - 0.5) / 0.5)
end

function Surface.dirt(C)
  local tr, L, P, rnd = C.tr, C.L, C.P, C.rnd
  local dirtTex = Gfx.noiseTexture(256, rnd, 0.80, 1.14, 6)
  local bands = 10
  love.graphics.setColor(1, 1, 1, 1)
  for k = 0, bands - 1 do
    local u0, u1 = k / bands, (k + 1) / bands
    love.graphics.draw(bandMesh(tr, L, function(i) return tr.w[i] * u0 end, function(i) return tr.w[i] * u1 end,
      function(_, side) return dirtColour(P, side == 0 and u0 or u1) end, dirtTex))
  end
  -- coarse clumps break up the texture repeat
  local clumpTex = Gfx.noiseTexture(256, rnd, 0.9, 1.1, 4, { { 64, 0.5 }, { 32, 0.35 }, { 16, 0.15 } })
  love.graphics.setBlendMode("multiply", "premultiplied")
  love.graphics.setColor(1, 1, 1, 1)
  for k = 0, bands - 1 do
    local u0, u1 = k / bands, (k + 1) / bands
    love.graphics.draw(bandMesh(tr, L, function(i) return tr.w[i] * u0 end, function(i) return tr.w[i] * u1 end,
      function() return { 1, 1, 1 } end, clumpTex))
  end
  love.graphics.setBlendMode("alpha")

  -- watered, darker racing line: a soft band whose strength drifts along the lap
  local steps = 6
  for k = 0, steps - 1 do
    local ua, ub = 0.20 + k * 0.035, 0.20 + (k + 1) * 0.035
    local env = 1 - abs((k + 0.5) / steps - 0.5) * 1.6
    love.graphics.draw(bandMesh(tr, L, function(i) return tr.w[i] * ua end, function(i) return tr.w[i] * ub end,
      function(i) return { P.dirt_wet[1], P.dirt_wet[2], P.dirt_wet[3], 0.10 + 0.16 * env * (0.5 + wobble(i, 3)) } end))
  end
  -- loose cushion: a lighter, fluffier band along the fence that fades towards the middle
  love.graphics.draw(bandMesh(tr, L, function(i) return tr.w[i] * 0.66 end, function(i) return tr.w[i] * 0.99 end,
    function(i, side)
      local a = side == 0 and 0.0 or (0.22 + 0.12 * wobble(i, 5))
      return { P.dirt_light[1], P.dirt_light[2], P.dirt_light[3], a }
    end))

  -- harrow rakes: many very faint parallel lines across the whole width
  love.graphics.setLineWidth(1)
  for li = 1, 26 do
    local u = 0.04 + li * 0.036
    local pts = {}
    for i = 1, tr.n + 1 do
      local k = (i - 1) % tr.n + 1
      local x, y = offsetPoint(tr, L, k, tr.w[k] * (u + 0.006 * sin(k * 0.17 + li)))
      pts[#pts + 1], pts[#pts + 2] = x, y
    end
    setc(li % 2 == 0 and P.dirt_dark or P.dirt_light, 0.045)
    love.graphics.line(pts)
  end

  -- ruts: wheel-track pairs that wander, fade in and out and sometimes break
  local ruts = { { 0.13, 1 }, { 0.24, 2 }, { 0.36, 3 }, { 0.47, 4 }, { 0.58, 5 }, { 0.70, 6 }, { 0.82, 7 } }
  for _, rt in ipairs(ruts) do
    local u, seed = rt[1], rt[2]
    local chunk = 14
    for i0 = 1, tr.n, chunk do
      local env = wobble(i0, seed) * 1.5 - 0.35
      if env > 0.05 then
        local dark, light, dark2 = {}, {}, {}
        for i = i0, min(tr.n + 1, i0 + chunk) do
          local k = (i - 1) % tr.n + 1
          local wob = 0.03 * sin(k * 0.05 + seed * 1.7) + 0.015 * sin(k * 0.21 + seed * 3.1)
          local d = tr.w[k] * (u + wob)
          local x, y = offsetPoint(tr, L, k, d)
          local x2, y2 = offsetPoint(tr, L, k, d + 0.42)
          dark[#dark + 1], dark[#dark + 2] = x, y
          dark2[#dark2 + 1], dark2[#dark2 + 2] = x2, y2
          light[#light + 1], light[#light + 2] = (x + x2) / 2 + 1, (y + y2) / 2 - 1
        end
        if #dark >= 4 then
          setc(P.dirt_light, 0.10 * env)
          love.graphics.line(light)
          setc(P.dirt_dark, min(0.30, 0.20 * env))
          love.graphics.line(dark)
          love.graphics.line(dark2)
        end
      end
    end
  end

  -- loose patches and scuffs: soft ellipses stretched along the direction of travel
  for _ = 1, 150 do
    local i = rnd:random(1, tr.n)
    local u = 0.08 + rnd:random() * 0.88
    local x, y = offsetPoint(tr, L, i, tr.w[i] * u)
    local ang = -math.atan2(tr.ty[i], tr.tx[i])
    local len = 4 + rnd:random() * 14
    love.graphics.push()
    love.graphics.translate(x, y)
    love.graphics.rotate(ang)
    local light = rnd:random() < 0.45
    setc(light and P.dirt_light or P.dirt_dark, 0.05 + rnd:random() * 0.07)
    love.graphics.ellipse("fill", 0, 0, len, 1.5 + rnd:random() * 2.5)
    love.graphics.pop()
  end

  -- pebbles and loose grit, thicker near the outside
  for _ = 1, 3400 do
    local i = rnd:random(1, tr.n)
    local u = 0.25 + rnd:random() * 0.75
    if rnd:random() < u * u then
      local x, y = offsetPoint(tr, L, i, tr.w[i] * u)
      local light = rnd:random() < 0.55
      setc(light and P.dirt_light or P.dirt_dark, 0.35 + rnd:random() * 0.25)
      rect(x, y, 1, 1)
      if u > 0.8 and rnd:random() < 0.3 then rect(x + 1, y, 1, 1) end
    end
  end
  -- a few larger stones on the cushion
  for _ = 1, 90 do
    local i = rnd:random(1, tr.n)
    local u = 0.8 + rnd:random() * 0.19
    local x, y = offsetPoint(tr, L, i, tr.w[i] * u)
    setc(P.dirt_dark, 0.5)
    rect(x + 1, y + 1, 2, 1)
    setc(P.dirt_light, 0.7)
    rect(x, y, 2, 1)
  end
end

-- Kerb, grass edge, fence, catch fence -------------------------------------------------------------------

function Surface.grassEdge(C)
  local tr, L, P = C.tr, C.L, C.P
  setc(P.grass_edge)
  love.graphics.setLineWidth(3)
  love.graphics.line(polyline(tr, L, function() return -tr.infield end))
  setc(shade(P.grass_edge, 1.5), 0.9)
  love.graphics.setLineWidth(1)
  love.graphics.line(polyline(tr, L, function() return -tr.infield + 0.2 end))
end

function Surface.kerb(C)
  local tr, L, P = C.tr, C.L, C.P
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

-- Soft contact shadows on the dirt: under the kerb and along the fence. The fence casts a longer
-- shadow where the sun (upper left) throws it inwards (daylight only).
function Surface.occlusion(C)
  local tr, L, P = C.tr, C.L, C.P
  local day = not C.night
  -- fence side: gradient mesh, strength depends on how much the shadow falls inwards
  local function f(i)
    local fa = -(0.6 * tr.nx[i] - 0.8 * tr.ny[i])
    return day and max(0, fa) or 0
  end
  local m = bandMesh(tr, L,
    function(i) return tr.w[i] - 0.35 - 0.75 * f(i) end, function(i) return tr.w[i] end,
    function(i, side)
      local a = side == 0 and 0 or (0.14 + 0.26 * f(i))
      return { P.fence_shadow[1], P.fence_shadow[2], P.fence_shadow[3], a }
    end)
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(m)
  -- kerb side
  love.graphics.draw(bandMesh(tr, L, function() return 0 end, function() return 0.7 end,
    function(_, side) return { 0.1, 0.06, 0.04, side == 0 and 0.30 or 0 } end))
end

function Surface.fence(C)
  local tr, L, P = C.tr, C.L, C.P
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
    local mid = {}
    for q = 1, #pa, 2 do mid[#mid + 1] = (pa[q] + pb[q]) / 2; mid[#mid + 1] = (pa[q + 1] + pb[q + 1]) / 2 end
    setc(c)
    if #mid >= 4 then love.graphics.line(mid) end
    setc(shade(c, 0.55))
    love.graphics.setLineWidth(1)
    if #pa >= 2 then love.graphics.line(pa[1], pa[2], pb[1], pb[2]) end
    -- sun-lit upper edge of every block
    setc(shade(c, 1.12), 0.8)
    if #pa >= 4 then love.graphics.line(pa) end
  end
  setc({ 1, 1, 1 }, 0.55)
  love.graphics.setLineWidth(1)
  love.graphics.line(polyline(tr, L, function(i) return tr.w[i] + 0.10 end))
  setc(P.fence_shadow, 0.5)
  love.graphics.line(polyline(tr, L, function(i) return tr.w[i] + 0.68 end))
end

-- Outer safety fence (posts and wire) along the edge of the apron, plus tyre stacks at the bends.
function Surface.catchFence(C, gateAt)
  local tr, L, P = C.tr, C.L, C.P
  local d = Plan.APRON + 0.15
  setc(P.steel_dark, 0.9)
  love.graphics.setLineWidth(1)
  love.graphics.line(polyline(tr, L, function(i) return tr.w[i] + d end))
  setc(P.steel, 0.35)
  love.graphics.line(polyline(tr, L, function(i) return tr.w[i] + d + 0.18 end))
  local step = max(1, floor(2.4 / (tr.length / tr.n)))
  for i = 1, tr.n, step do
    local x, y = offsetPoint(tr, L, i, tr.w[i] + d)
    if not (gateAt and i >= gateAt - 18 and i <= gateAt + 18) then
      setc(P.steel_dark)
      rect(x, y - 1, 1, 2)
      setc(P.steel, 0.9)
      rect(x, y - 1, 1, 1)
    end
  end
end

-- Index of the track sample whose outer apron edge is closest to a screen point.
function Surface.nearestEdge(C, px, py)
  local tr, L = C.tr, C.L
  local best, bd = 1, math.huge
  for i = 1, tr.n, 2 do
    local x, y = offsetPoint(tr, L, i, tr.w[i] + Plan.APRON)
    local d = (x - px) ^ 2 + (y - py) ^ 2
    if d < bd then best, bd = i, d end
  end
  return best
end

-- Service gate in the catch fence: two posts, one leaf swung open, hazard stripes and a lamp.
function Surface.gate(C, i)
  local tr, L, P = C.tr, C.L, C.P
  local d = tr.w[i] + Plan.APRON + 0.15
  local x, y = offsetPoint(tr, L, i, d)
  local ox, oy = offsetPoint(tr, L, i, d + 1.6) -- outwards
  local tx, ty = tr.tx[i], -tr.ty[i] -- along the track on screen
  local ln = 9
  local ax, ay = x - tx * ln, y - ty * ln
  local bx, by = x + tx * ln, y + ty * ln
  setc(P.fence_shadow, 0.4)
  love.graphics.setLineWidth(3)
  love.graphics.line(ax + 1, ay + 1, bx + 1, by + 1)
  setc(P.steel_dark)
  love.graphics.line(ax, ay, bx, by)
  -- hazard stripes along the closed leaf
  love.graphics.setLineWidth(1)
  for k = 0, 8 do
    local f = k / 8
    local sx, sy = ax + (bx - ax) * f, ay + (by - ay) * f
    setc(k % 2 == 0 and P.hi_vis or P.fence_shadow)
    rect(sx - 1, sy - 1, 2, 2)
  end
  -- open leaf swung outwards
  local lx, ly = ox - x, oy - y
  setc(P.steel)
  love.graphics.line(ax, ay, ax + lx * 0.55, ay + ly * 0.55)
  setc(P.hi_vis)
  rect(ax - 1, ay - 1, 3, 3)
  rect(bx - 1, by - 1, 3, 3)
  setc({ 1, 0.5, 0.1 })
  rect(bx, by - 3, 1, 1)
end

-- Chequered start/finish strip across the surface plus the starting-gate machine
function Surface.startLine(C)
  local tr, L, P = C.tr, C.L, C.P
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
  -- starting-gate machine on the infield side, line post on the fence side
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
  C.startAt = { ax = ax, ay = ay, bx = bx, by = by }
end

return Surface
