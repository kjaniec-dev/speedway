-- Stadium renderer (G2): builds the static stadium art once per resolution from the track geometry
-- (src/sim/track) and an art specification (stadiums/<id>.lua). The renderer is generic: a new
-- stadium is a new spec. Visible track boundaries come straight from the simulation geometry,
-- nothing here changes how the track behaves. Visual randomness uses its own seeded generator, so
-- a stadium always looks the same.
--
-- The work is split over src/render/stadium/*.lua (plan, surface, stands, crowd, areas, infield,
-- towers, props, anim) and src/render/lighting.lua. See docs/g2b/STADIUM.md.
--
-- Returns an `art` table:
--   base         canvas with everything static (concourse, stands, surface, structures, towers)
--   light, glow  floodlit look only: multiply and additive canvases (nil in daylight)
--   dirt         {r,g,b} surface colour (dust is tinted with it)
--   lamps        floodlight lamp banks { x, y, cornerSignX, cornerSignY, baseX, baseY }
--   shadow       { shadowAlpha, extraShadows } shaped like the ctx Bikes.draw takes
--   shadowAt(sx, sy)   same table, filled for a rider at that screen position (no allocation)
--   drawAnimated(time) crowd, flags, lamps and crew (call after the base canvas, before the riders)
--   drawLighting(time) multiply/add lighting (call last, after tape)
--   buildMs      time the build took (seconds)
local Rng = require("src.render.stadium.rng")
local Gfx = require("src.render.stadium.gfx")
local Spec = require("src.render.stadium.spec")
local Plan = require("src.render.stadium.plan")
local Anim = require("src.render.stadium.anim")
local Areas = require("src.render.stadium.areas")
local Stands = require("src.render.stadium.stands")
local Surface = require("src.render.stadium.surface")
local Infield = require("src.render.stadium.infield")
local Towers = require("src.render.stadium.towers")
local Lighting = require("src.render.lighting")
local Crowd = require("src.render.stadium.crowd")

local Stadium = {}

-- Day: painted shadows of the stands falling on the nearest part of the track (sun upper left).
local function castShadows(C)
  if C.night then return end
  local tr, L, P, plan = C.tr, C.L, C.P, C.plan
  love.graphics.push("all")
  local mesh = Gfx.bandMesh(tr, L, function() return -0.6 end, function(i) return tr.w[i] + 1.5 end,
    function() return { 1, 1, 1, 1 } end)
  love.graphics.stencil(function() love.graphics.draw(mesh) end, "replace", 1)
  love.graphics.setStencilTest("equal", 1)
  local top = plan.top
  local x0, x1 = top.stand.x0 + 6, top.stand.x1 + (C.big and 16 or 12)
  local y0 = top.boardY + top.boardH
  local len = C.big and 50 or 38
  for i = 0, len - 1 do
    local t = i / len
    love.graphics.setColor(P.sky_shadow[1], P.sky_shadow[2], P.sky_shadow[3], 0.52 * (1 - t) ^ 1.5)
    love.graphics.rectangle("fill", x0 + i * 0.6, y0 + i, x1 - x0, 1)
  end
  -- the pit tents and scoreboard throw shorter ones
  for _, seg in ipairs({ top.pits, top.plaza }) do
    for i = 0, 24 do
      love.graphics.setColor(P.sky_shadow[1], P.sky_shadow[2], P.sky_shadow[3], 0.30 * (1 - i / 25) ^ 1.3)
      love.graphics.rectangle("fill", seg.x0 + i * 0.6, y0 + i, seg.w, 1)
    end
  end
  love.graphics.setStencilTest()
  love.graphics.pop()
end

function Stadium.build(tr, L, opts)
  local t0 = love.timer and love.timer.getTime() or 0
  opts = opts or {}
  local spec = opts.spec or require("stadiums." .. tr.def.id)
  local look = opts.look or "day"
  local R = Spec.resolve(spec)
  local plan = Plan.compute(tr, L, spec)
  local S = {}
  for k, v in pairs(spec) do S[k] = v end
  S.crowd, S.pits, S.stands, S.logo = R.crowd, R.pits, R.stands, R.logo
  local C = {
    tr = tr, L = L, spec = S, P = R.P, plan = plan, rnd = Rng.new(spec.seed or 1), night = look == "night",
    big = plan.big, anim = Anim.new(Crowd.FRAMES), sponsorsRGB = R.sponsors, buntColors = R.buntColors,
    crowdClubs = R.crowd.clubsRGB, emissive = {},
  }
  function C.emit(x, y, w, h, r, g, b, a)
    if C.night then C.emissive[#C.emissive + 1] = { x, y, w, h, r, g, b, a or 1 } end
  end

  local base = love.graphics.newCanvas(L.w, L.h)
  base:setFilter("nearest", "nearest")
  love.graphics.push("all")
  love.graphics.setCanvas({ base, stencil = true })
  love.graphics.clear(C.P.concourse)
  love.graphics.setLineStyle("rough")
  love.graphics.setColor(1, 1, 1)

  Areas.concourse(C)
  Areas.wedges(C)
  Areas.pits(C, plan.top)
  Areas.scoreCorner(C, plan.top)
  Areas.yard(C, plan.bottom)
  Areas.plaza(C, plan.bottom)
  Stands.draw(C, plan.top, true)
  Stands.draw(C, plan.bottom, false)
  Stands.drawBoards(C, plan.top, true)
  Stands.drawBoards(C, plan.bottom, false)

  Surface.apron(C)
  Surface.dirt(C)
  Infield.grass(C)
  Infield.logo(C)
  Infield.boards(C)
  love.graphics.setStencilTest()
  Surface.grassEdge(C)
  Surface.kerb(C)
  Surface.occlusion(C)
  Surface.fence(C)
  -- gates in the catch fence: from the pits and from the tunnel on the far side
  local pitG = Surface.nearestEdge(C, plan.top.pits.x0 + plan.top.pits.w / 2, plan.top.frontY)
  Surface.catchFence(C, pitG)
  Surface.gate(C, pitG)
  Surface.startLine(C)
  Infield.timing(C)
  Infield.refTower(C)
  castShadows(C)
  local lamps = Towers.draw(C)
  love.graphics.pop()

  Lighting.prepare(C)
  C.anim:bake()
  local lit = Lighting.build(C, lamps)

  local art = {
    base = base, light = lit.light, glow = lit.glow, lamps = lamps, dirt = C.P.dirt_mid, plan = plan,
    shadow = lit.shadow, shadowAt = lit.shadowAt, anim = C.anim,
  }
  function art.drawAnimated(time)
    C.anim:draw(time, "base")
  end
  function art.drawLighting(time)
    lit.draw(C.anim, time)
  end
  art.buildMs = love.timer and (love.timer.getTime() - t0) * 1000 or 0
  return art
end

return Stadium
