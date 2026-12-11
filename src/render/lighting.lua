-- Stadium lighting (G2-B). Built once per resolution into canvases; per frame it costs a handful of
-- full-screen draws.
--
-- Floodlit look ("night"):
--   light  multiply layer: a cool ambient everywhere, a soft-edged "lit track" band so riders are
--          readable in every bend, and one elongated pool per tower (overlaps saturate to full)
--   glow   additive layer: warm pool highlight (overlaps get brighter than single pools), light
--          cones, lamp bloom, lit windows / boards / screens, and a gentle cool fill over the track
--          that acts as a rim light on the dark rider sprites
-- Daylight: a faint sun-and-depth gradient (multiply) so the scene is not flat.
--
-- Everything uses canvases, alpha / add / premultiplied multiply blending: no shader, so the
-- browser build (WebGL1) is unaffected.
local Gfx = require("src.render.stadium.gfx")
local Plan = require("src.render.stadium.plan")

local Lighting = {}

local floor, ceil, max, min, sqrt, atan2 = math.floor, math.ceil, math.max, math.min, math.sqrt, math.atan2

-- Seats of camera flashes: registered before the animation atlas is baked.
function Lighting.prepare(C)
  if not C.night then return end
  local plan, rnd = C.plan, C.rnd
  local spots = {}
  for _, band in ipairs({ plan.top, plan.bottom }) do
    local seg = band.stand
    local y0 = min(band.frontY, band.backY) + 4
    local y1 = max(band.frontY, band.backY) - (band == plan.top and 20 or 12)
    for _ = 1, C.big and 10 or 6 do
      spots[#spots + 1] = { rnd:random(seg.x0 + 4, seg.x1 - 4), rnd:random(y0, max(y0 + 4, y1)) }
    end
  end
  for i, s in ipairs(spots) do
    local x, y = s[1], s[2]
    C.anim:add(x - 2, y - 2, 5, 5, 0.9 + (i % 4) * 0.25, i * 1.7, function(k)
      if k == 1 then
        love.graphics.setColor(1, 1, 0.95, 1)
        love.graphics.rectangle("fill", x - 1, y, 3, 1)
        love.graphics.rectangle("fill", x, y - 1, 1, 3)
      elseif k == 2 then
        love.graphics.setColor(1, 1, 0.9, 0.5)
        love.graphics.rectangle("fill", x, y, 1, 1)
      end
    end, "glow")
  end
end

-- Draw the lit-track mask (white band of the track surface including apron and boards side) into
-- the currently active canvas using a mesh in the given colour.
local function trackMask(C, d0, d1, colour)
  local tr, L = C.tr, C.L
  local mesh = Gfx.bandMesh(tr, L, function() return d0 end, function(i) return tr.w[i] + d1 end,
    function() return colour end)
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(mesh)
end

local function softMask(C, d0, d1)
  -- render the band at quarter resolution and scale it up with linear filtering: soft shoulders
  local L = C.L
  local q = 4
  local small = love.graphics.newCanvas(floor(L.w / q), floor(L.h / q))
  small:setFilter("linear", "linear")
  love.graphics.push("all")
  love.graphics.setCanvas(small)
  love.graphics.clear(0, 0, 0, 0)
  love.graphics.scale(1 / q, 1 / q)
  trackMask(C, d0, d1, { 1, 1, 1, 1 })
  love.graphics.pop()
  return small, q
end

-- Elongated light pool from a tower, centred towards the track.
local function pool(sprite, tx, ty, cx, cy, rx, ry, r, g, b, a)
  local ang = atan2(cy - ty, cx - tx)
  love.graphics.setColor(r * a, g * a, b * a, 1)
  love.graphics.draw(sprite, cx, cy, ang, rx / 128, ry / 128, 128, 128)
end

local function cone(lamp, cx, cy, spread, a, r, g, b)
  local dx, dy = cx - lamp[1], cy - lamp[2]
  local len = sqrt(dx * dx + dy * dy)
  local nx, ny = -dy / len, dx / len
  local mesh = love.graphics.newMesh({
    { lamp[1], lamp[2], 0, 0, r, g, b, a },
    { cx + nx * spread, cy + ny * spread, 0, 0, r, g, b, 0 },
    { cx - nx * spread, cy - ny * spread, 0, 0, r, g, b, 0 },
  }, "triangles", "static")
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(mesh)
end

-- Night: returns light, glow canvases and the shadow settings.
local function buildNight(C, lamps)
  local L, spec = C.L, C.spec
  local lk = spec.look.night
  local amb, poolC = Gfx.hex(lk.ambient), Gfx.hex(lk.pool)
  local floorLevel = lk.trackFloor or 0.5
  local light = love.graphics.newCanvas(L.w, L.h)
  local glow = love.graphics.newCanvas(L.w, L.h)
  local big = Gfx.radialSprite(256, 1.25)
  local small = Gfx.radialSprite(64, 2.0)
  local mask, q = softMask(C, -0.9, Plan.APRON + 0.2)
  local cxs, cys = L.ox, L.oy
  local reach = lk.reach or { 0.27, 0.24 }
  local reachX, reachY = L.w * reach[1], L.h * reach[2]

  -- multiply layer ---------------------------------------------------------------------------------------
  love.graphics.push("all")
  love.graphics.setCanvas(light)
  love.graphics.clear(amb[1], amb[2], amb[3], 1)
  love.graphics.setBlendMode("add")
  -- lit track band (warm white), softened by the low resolution mask
  love.graphics.setColor(floorLevel * poolC[1], floorLevel * poolC[2] * 0.98, floorLevel * poolC[3] * 0.9, 1)
  love.graphics.draw(mask, 0, 0, 0, q, q)
  -- a lower level of light over the infield and the run-off from the pools
  for _, lp in ipairs(lamps) do
    local px = lp[5] + (cxs - lp[5]) * 0.42
    local py = lp[6] + (cys - lp[6]) * 0.62
    pool(big, lp[5], lp[6], px, py, reachX, reachY, poolC[1], poolC[2], poolC[3], 0.66 * lk.poolStrength)
    love.graphics.setColor(0.9, 0.85, 0.65, 1)
    love.graphics.draw(small, lp[1] - 26, lp[2] - 26, 0, 52 / 64, 52 / 64)
  end
  -- the stands carry their own roof lights: a wash that is brightest at the front rows
  local plan = C.plan
  for _, band in ipairs({ plan.top, plan.bottom }) do
    local seg = band.stand
    local y0, y1 = min(band.frontY, band.backY), max(band.frontY, band.backY)
    local steps = y1 - y0 + 1
    for i = 0, steps - 1 do
      local t = i / max(1, steps - 1)
      local front = band == plan.top and (1 - t) or t
      local k = (lk.standLight or 0.34) * (0.55 + 0.45 * front)
      love.graphics.setColor(k * 0.95, k * 0.92, k * 0.8, 1)
      love.graphics.rectangle("fill", seg.x0, y0 + i, seg.w, 1)
    end
  end
  for _, seg in ipairs({ plan.top.pits, plan.top.plaza, plan.bottom.yard, plan.bottom.plaza }) do
    local band = (seg == plan.top.pits or seg == plan.top.plaza) and plan.top or plan.bottom
    love.graphics.setColor(0.2, 0.19, 0.16, 1)
    love.graphics.rectangle("fill", seg.x0, min(band.frontY, band.backY), seg.w, band.depth + 1)
  end
  -- lit emissive objects (windows, boards, screens) are not darkened
  for _, e in ipairs(C.emissive) do
    love.graphics.setColor(e[8] * 0.9, e[8] * 0.9, e[8] * 0.9, 1)
    love.graphics.rectangle("fill", e[1], e[2], e[3], e[4])
  end
  love.graphics.pop()

  -- additive layer ---------------------------------------------------------------------------------------
  love.graphics.push("all")
  love.graphics.setCanvas(glow)
  love.graphics.clear(0, 0, 0, 1)
  love.graphics.setBlendMode("add")
  -- cool fill over the track: a gentle rim light that lifts the dark sprites
  local fill = lk.fill or { 0.045, 0.055, 0.085 }
  love.graphics.setColor(fill[1], fill[2], fill[3], 1)
  love.graphics.draw(mask, 0, 0, 0, q, q)
  -- warm pool highlights stack where pools overlap
  for _, lp in ipairs(lamps) do
    local px = lp[5] + (cxs - lp[5]) * 0.42
    local py = lp[6] + (cys - lp[6]) * 0.62
    pool(big, lp[5], lp[6], px, py, reachX * 0.85, reachY * 0.8, 1.0, 0.86, 0.6, 0.22)
    -- cone of light
    cone(lp, px, py, reachY * 0.55, 0.07, 1, 0.92, 0.7)
  end
  -- lit emissive objects
  for _, e in ipairs(C.emissive) do
    love.graphics.setColor(e[5] * e[8], e[6] * e[8], e[7] * e[8], 1)
    love.graphics.rectangle("fill", e[1], e[2], e[3], e[4])
  end
  -- lamp banks: halo, core and a small star flare
  for _, lp in ipairs(lamps) do
    love.graphics.setColor(1, 0.9, 0.65, 0.55)
    love.graphics.draw(small, lp[1] - 34, lp[2] - 34, 0, 68 / 64, 68 / 64)
    love.graphics.setColor(1, 1, 0.92, 0.95)
    love.graphics.draw(small, lp[1] - 13, lp[2] - 13, 0, 26 / 64, 26 / 64)
    love.graphics.setColor(1, 0.95, 0.8, 0.5)
    love.graphics.rectangle("fill", lp[1] - 22, lp[2], 44, 1)
    love.graphics.rectangle("fill", lp[1], lp[2] - 14, 1, 28)
  end
  love.graphics.pop()
  return light, glow, lk
end

-- Daylight: very gentle depth: a little darker and cooler towards the bottom of the picture, so the
-- scene is not flat (the sun-side stand shadows are painted into the base canvas).
local function buildDay(C)
  local L = C.L
  local cv = love.graphics.newCanvas(L.w, L.h)
  love.graphics.push("all")
  love.graphics.setCanvas(cv)
  love.graphics.clear(1, 1, 1, 1)
  local steps = 16
  local h = ceil(L.h / steps)
  for i = 0, steps - 1 do
    local t = i / (steps - 1)
    local k = 1.0 - 0.10 * t * t
    love.graphics.setColor(k, k, min(1, k * 1.025), 1)
    love.graphics.rectangle("fill", 0, floor(i * L.h / steps), L.w, h)
  end
  love.graphics.pop()
  return cv
end

-- Sprite shadow settings handed to Bikes.draw: { shadowAlpha, extraShadows = { {dx, dy, alpha}, ... } };
-- the same table is also reachable as .alpha / .extra and every extra has dx / dy / alpha names.
-- Returns the settings table and `at(sx, sy)`, which fills the same (reused) table for a rider at a
-- screen position: by day only the baked sun shadow; at night one extra shadow per floodlight tower,
-- pointing away from that tower, fainter the further the rider is from it. Pure (no LÖVE).
function Lighting.shadow(night, width, lamps, cfg)
  local ctx = { shadowAlpha = 0.42, extraShadows = {} }
  ctx.alpha, ctx.extra = ctx.shadowAlpha, ctx.extraShadows
  if not night then return ctx, function() return ctx end end
  cfg = cfg or {}
  ctx.shadowAlpha = cfg.alpha or 0.30
  ctx.alpha = ctx.shadowAlpha
  local spread = cfg.spread or 3.0
  local extra = {}
  for i = 1, #lamps do extra[i] = { 0, 0, 0, dx = 0, dy = 0, alpha = 0 } end
  ctx.extraShadows, ctx.extra = extra, extra
  local maxD = width * 0.75
  local function at(sx, sy)
    for i, lp in ipairs(lamps) do
      local dx, dy = sx - lp[5], sy - (lp[6] - 24)
      local d = sqrt(dx * dx + dy * dy) + 0.001
      local e = extra[i]
      e[1], e[2] = dx / d * spread, dy / d * spread * 0.8
      e[3] = max(0, 0.26 * (1 - d / maxD))
      e.dx, e.dy, e.alpha = e[1], e[2], e[3]
    end
    return ctx
  end
  return ctx, at
end

-- Public ------------------------------------------------------------------------------------------------------------
-- Returns { light, glow, draw = function(time), shadow = ctx, shadowAt = function(sx, sy) }
function Lighting.build(C, lamps)
  local out = {}
  if C.night then
    local light, glow, lk = buildNight(C, lamps)
    out.light, out.glow = light, glow
    out.shadow, out.shadowAt = Lighting.shadow(true, C.L.w, lamps, lk.shadow)
    function out.draw(anim, time)
      love.graphics.setBlendMode("multiply", "premultiplied")
      love.graphics.setColor(1, 1, 1, 1)
      love.graphics.draw(light, 0, 0)
      love.graphics.setBlendMode("add")
      love.graphics.draw(glow, 0, 0)
      love.graphics.setBlendMode("alpha")
      if anim then anim:draw(time, "glow") end
    end
  else
    out.sun = buildDay(C)
    out.shadow, out.shadowAt = Lighting.shadow(false, C.L.w, lamps)
    function out.draw()
      love.graphics.setBlendMode("multiply", "premultiplied")
      love.graphics.setColor(1, 1, 1, 1)
      love.graphics.draw(out.sun, 0, 0)
      love.graphics.setBlendMode("alpha")
    end
  end
  return out
end

return Lighting
