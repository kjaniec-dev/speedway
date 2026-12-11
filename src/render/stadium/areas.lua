-- The areas around the racing oval: concourse and service road, rider pits (paddock), scoreboard
-- corner, maintenance yard, entrance plaza, tyre barriers, trees. Each area paints inside the
-- rectangle the plan gives it.
local Gfx = require("src.render.stadium.gfx")
local Props = require("src.render.stadium.props")
local PixelFont = require("src.render.pixelfont")
local Crowd = require("src.render.stadium.crowd")
local Track = require("src.sim.track")
local Plan = require("src.render.stadium.plan")

local Areas = {}

local floor, max, min = math.floor, math.max, math.min
local setc, rect, shade = Gfx.setc, Gfx.rect, Gfx.shade

-- Concourse and service road ---------------------------------------------------------------------------------

function Areas.concourse(C)
  local P, L, rnd, tr = C.P, C.L, C.rnd, C.tr
  setc(P.concourse)
  rect(0, 0, L.w, L.h)
  local tex = Gfx.noiseTexture(128, rnd, 0.9, 1.06, 5)
  setc(P.concourse)
  love.graphics.draw(tex, love.graphics.newQuad(0, 0, L.w, L.h, 128, 128), 0, 0)
  setc(P.concourse_tile, 0.35)
  for y = 0, L.h, 16 do rect(0, y, L.w, 1) end
  for x = 0, L.w, 16 do rect(x, 0, 1, L.h) end
  for _ = 1, 70 do
    setc(shade(P.concourse, 0.82 + rnd:random() * 0.1), 0.5)
    rect(rnd:random(0, L.w), rnd:random(0, L.h), rnd:random(2, 8), rnd:random(1, 3))
  end
  -- service road ring beyond the apron (only visible where no building covers it)
  local dMid = Plan.APRON + 3.6
  local width = max(8, floor(L.ppm * 3.0))
  love.graphics.setLineStyle("smooth")
  love.graphics.setLineWidth(width + 2)
  setc(shade(P.road, 1.5), 0.9)
  love.graphics.line(Gfx.polyline(tr, L, function(i) return tr.w[i] + dMid end))
  love.graphics.setLineWidth(width)
  setc(P.road)
  love.graphics.line(Gfx.polyline(tr, L, function(i) return tr.w[i] + dMid end))
  love.graphics.setLineStyle("rough")
  love.graphics.setLineWidth(1)
  setc(P.road_line, 0.6)
  for i = 1, tr.n, 20 do
    local pts = {}
    for k = i, min(i + 9, tr.n + 1) do
      local x, y = Gfx.offsetPoint(tr, L, k, tr.w[(k - 1) % tr.n + 1] + dMid)
      pts[#pts + 1], pts[#pts + 2] = x, y
    end
    if #pts >= 4 then love.graphics.line(pts) end
  end
end

-- Helpers --------------------------------------------------------------------------------------------------------

local function rectOf(band, seg)
  local y0 = min(band.frontY, band.backY)
  local y1 = max(band.frontY, band.backY)
  return seg.x0, y0, seg.w, y1 - y0 + 1
end

local function hazard(x, y, w, h, P)
  for i = 0, w - 1, 4 do
    setc(((i / 4) % 2 == 0) and P.hi_vis or P.fence_shadow)
    rect(x + i, y, min(4, w - i), h)
  end
end

local function groundFill(C, x, y, w, h, base)
  local P = C.P
  setc(base or shade(P.asphalt, 1.25))
  rect(x, y, w, h)
  for _ = 1, floor(w * h / 18) do
    setc(C.rnd:random() < 0.5 and shade(P.asphalt, 1.55) or shade(P.asphalt, 0.8), 0.45)
    rect(x + C.rnd:random(0, w - 1), y + C.rnd:random(0, h - 1), 1, 1)
  end
end

local function fenceV(C, x, y, h)
  local P = C.P
  setc(P.steel_dark, 0.8)
  rect(x, y, 1, h)
  for yy = y, y + h - 1, 4 do
    setc(P.steel)
    rect(x - 1, yy, 3, 1)
  end
  setc(P.steel, 0.25)
  rect(x + 1, y, 1, h)
end

-- Rider pits (paddock) ----------------------------------------------------------------------------------------------

function Areas.pits(C, band)
  local P = C.P
  local x0, y0, w, h = rectOf(band, band.pits)
  local big = C.big
  groundFill(C, x0, y0, w, h)
  -- bay paint: faint lane lines between the bays
  setc(P.road_line, 0.22)
  for bx = x0 + 2, x0 + w - 2, floor(w / 4) do rect(bx, y0 + (big and 36 or 17), 1, big and 14 or 8) end
  -- rear row: team truck and van, generator, fuel drums
  if big then
    Props.vehicle(C, x0 + 4, y0 + 2, 30, 9, "truck", { 0.92, 0.93, 0.96 }, { 0.12, 0.3, 0.75 })
    Props.vehicle(C, x0 + 44, y0 + 2, 20, 9, "van", { 0.82, 0.18, 0.15 }, { 1, 1, 1 })
    setc({ 0.25, 0.4, 0.3 })
    rect(x0 + 70, y0 + 2, 9, 6)
    setc({ 0.9, 0.8, 0.2 })
    rect(x0 + 71, y0 + 3, 3, 1)
    for i = 0, 2 do Gfx.disc(x0 + 84 + i * 3, y0 + 5, 1, { 0.85, 0.15, 0.12 }) end
    -- cable run from the generator along the tents, with two crossing ramps
    setc(P.cable)
    rect(x0 + 74, y0 + 9, 1, 3)
    rect(x0 + 6, y0 + 12, 69, 1)
    for _, rx in ipairs({ 26, 52 }) do
      setc(P.fence_shadow)
      rect(x0 + rx, y0 + 11, 5, 3)
      setc(P.hi_vis)
      rect(x0 + rx + 1, y0 + 11, 1, 3)
      rect(x0 + rx + 3, y0 + 11, 1, 3)
    end
  end
  -- tents: striped canopy over a workbench, bike and crew in the yard in front of every bay
  local bays = big and 4 or 3
  local bw = floor((w - 6) / bays)
  local ch = big and 9 or 6
  local oh = big and 7 or 4
  local ty = y0 + (big and 14 or 2)
  local tents = C.spec.pits.tentsRGB
  local crew = C.spec.pits.crewRGB
  C.pitSpots = {}
  for i = 1, bays do
    local tx = x0 + 3 + (i - 1) * bw
    local tw = bw - 2
    local col = tents[(i - 1) % #tents + 1]
    local team = crew[(i - 1) % #crew + 1]
    -- shadow and dark interior with a workbench
    setc(P.fence_shadow, 0.35)
    rect(tx + 2, ty + 2, tw, ch + oh)
    setc({ 0.07, 0.08, 0.1 })
    rect(tx + 1, ty + ch, tw - 2, oh)
    setc(P.wood)
    rect(tx + 2, ty + ch + 1, tw - 4, 2)
    setc(shade(P.wood, 1.3))
    rect(tx + 2, ty + ch + 1, tw - 4, 1)
    setc({ 0.8, 0.82, 0.9 })
    rect(tx + 4, ty + ch + 1, 2, 1)
    rect(tx + tw - 7, ty + ch + 1, 3, 1)
    -- canopy with stripes, ridge and scalloped valance
    setc(col)
    rect(tx, ty, tw, ch)
    setc(shade(col, 1.25))
    rect(tx, ty, tw, 1)
    setc({ 1, 1, 1 }, 0.35)
    for sx = tx + 2, tx + tw - 3, 5 do rect(sx, ty + 1, 2, ch - 1) end
    setc(shade(col, 0.65))
    rect(tx, ty + ch - 1, tw, 1)
    for sx = tx, tx + tw - 1, 2 do
      setc(((sx - tx) / 2) % 2 == 0 and { 0.95, 0.95, 0.98 } or shade(col, 0.8))
      rect(sx, ty + ch, 2, 1)
    end
    setc(P.steel)
    rect(tx, ty + ch, 1, oh)
    rect(tx + tw - 1, ty + ch, 1, oh)
    if big then PixelFont.print(tostring(i), tx + floor((tw - 5) / 2), ty + 1, { 1, 1, 1 }, 1, true) end
    if C.night then C.emit(tx + 1, ty + ch + 1, tw - 2, oh - 1, 1.0, 0.75, 0.4, 0.3) end
    C.pitSpots[i] = { x = tx, y = ty, w = tw }
    -- parked bike in front of the tent, crew beside it
    local by = ty + ch + oh + (big and 3 or 2)
    Props.bike(C, tx + 1, by, team, big and 15 or 12)
    local mx, my = tx + (big and 18 or 14), by - 2
    if i % 2 == 1 then
      C.anim:add(mx - 1, my - 2, 8, 9, 3.5, i, function(k)
        Props.mechanic(C, mx, my, team, ({ 0, 1, 2, 1, 0, 0 })[k])
      end)
    else
      Props.mechanic(C, mx, my, team, 0)
    end
    if big then
      setc({ 0.75, 0.15, 0.12 })
      rect(tx + 1, by + 8, 5, 3)
      setc({ 0.95, 0.4, 0.3 })
      rect(tx + 1, by + 8, 5, 1)
      Props.tyres(C, tx + tw - 7, by + 9, i % 2 == 0)
    end
  end
  -- front: low hazard barrier with a gate gap
  local fy = y0 + h - 3
  hazard(x0 + 1, fy, floor(w * 0.36), 2, P)
  hazard(x0 + floor(w * 0.64), fy, w - floor(w * 0.64) - 1, 2, P)
  setc(P.steel)
  rect(x0 + floor(w * 0.36), fy - 1, 1, 4)
  rect(x0 + floor(w * 0.64) - 1, fy - 1, 1, 4)
  if big then
    setc(P.steel_dark)
    rect(x0 + floor(w * 0.5) - 11, fy - 8, 22, 7)
    setc({ 0.15, 0.55, 0.3 })
    rect(x0 + floor(w * 0.5) - 10, fy - 7, 20, 5)
    PixelFont.print("PITS", x0 + floor(w * 0.5) - 11, fy - 8, { 1, 1, 1 }, 1, false)
  end
  fenceV(C, x0 + w - 1, y0, h)
end

-- Scoreboard / timing screen corner (top right) -----------------------------------------------------------------------

function Areas.scoreCorner(C, band)
  local P = C.P
  local x0, y0, w, h = rectOf(band, band.plaza)
  local big = C.big
  groundFill(C, x0, y0, w, h, shade(P.concourse, 1.12))
  -- bushes at the back
  for tx = x0 + 6, x0 + w - 4, 12 do Props.tree(C, tx, y0 + 4 + (tx % 3), 4) end
  -- the board on two legs
  local bw = min(w - 8, big and 82 or 62)
  local bh = big and 30 or 22
  local bx = x0 + floor((w - bw) / 2)
  local by = y0 + (big and 14 or 8)
  setc(P.fence_shadow, 0.35)
  rect(bx + 5, by + bh + 3, bw, 3)
  setc(P.steel_dark)
  rect(bx + 6, by + bh, 3, big and 14 or 10)
  rect(bx + bw - 9, by + bh, 3, big and 14 or 10)
  setc(P.steel)
  rect(bx + 6, by + bh, 1, big and 14 or 10)
  rect(bx + bw - 9, by + bh, 1, big and 14 or 10)
  setc(P.fence_shadow, 0.4)
  rect(bx + 3, by + 3, bw, bh)
  setc({ 0.16, 0.17, 0.22 })
  rect(bx, by, bw, bh)
  setc(P.steel)
  rect(bx, by, bw, 1)
  setc({ 0.02, 0.03, 0.06 })
  rect(bx + 2, by + 2, bw - 4, bh - 4)
  -- header
  setc(P.logoGold)
  rect(bx + 2, by + 2, bw - 4, big and 9 or 7)
  if big then
    PixelFont.print("SPEEDWAY '96", bx + floor((bw - 71) / 2), by + 3, { 0.06, 0.06, 0.1 }, 1, false)
  else
    PixelFont.print("SPEEDWAY", bx + floor((bw - 47) / 2), by + 2, { 0.06, 0.06, 0.1 }, 1, false)
  end
  -- four timing rows with helmet chips and time bars
  local colours = { { 0.95, 0.96, 0.98 }, { 0.2, 0.45, 0.95 }, { 1, 0.86, 0.14 }, { 0.93, 0.25, 0.2 } }
  local rows = big and 4 or 3
  local rowH = big and 4 or 3
  for r = 1, rows do
    local ry = by + (big and 12 or 10) + (r - 1) * rowH
    setc(colours[r])
    rect(bx + 4, ry, 3, rowH - 1)
    setc({ 0.35, 1, 0.45 })
    rect(bx + 10, ry, 10 + (rows - r) * 6, rowH - 2)
    setc({ 1, 0.7, 0.2 })
    rect(bx + bw - 20, ry, 14 - r * 2, rowH - 2)
  end
  if C.night then C.emit(bx + 2, by + 2, bw - 4, bh - 4, 0.35, 0.4, 0.5, 1) end
  -- blinking "live" lamp
  local lx, ly = bx + bw - 8, by + 3
  C.anim:add(lx - 1, ly - 1, 5, 5, 1.8, 0, function(k)
    setc(k % 2 == 1 and { 1, 0.15, 0.1 } or { 0.35, 0.06, 0.05 })
    rect(lx, ly, 3, 3)
  end)
  if big then
    Props.flagPole(C, x0 + w - 12, y0 + h - 24, 22, 9, 6, { 0.95, 0.85, 0.1 }, { 0.1, 0.1, 0.12 }, 2)
  end
end

-- Maintenance yard (bottom left) ------------------------------------------------------------------------

function Areas.yard(C, band)
  local P = C.P
  local x0, y0, w, h = rectOf(band, band.yard)
  local big = C.big
  groundFill(C, x0, y0, w, h, shade(P.concourse, 1.05))
  setc(P.road_line, 0.35)
  rect(x0, y0 + floor(h * 0.55), w, 1)
  -- shed with corrugated roof at the back
  local sx, sy = x0 + 3, y0 + h - (big and 17 or 12)
  setc(P.fence_shadow, 0.35)
  rect(sx + 2, sy + 2, big and 26 or 20, big and 14 or 10)
  for i = 0, (big and 25 or 19) do
    setc((i % 2 == 0) and P.roof or shade(P.roof, 0.85))
    rect(sx + i, sy, 1, big and 12 or 9)
  end
  setc(P.roof_edge)
  rect(sx, sy, big and 26 or 20, 1)
  setc(P.roof_dark)
  rect(sx, sy + (big and 12 or 9), big and 26 or 20, 1)
  setc({ 0.07, 0.08, 0.1 })
  rect(sx + 3, sy + (big and 9 or 6), big and 8 or 6, 3)
  -- track maintenance: tractor with harrow and the water bowser
  Props.vehicle(C, x0 + (big and 34 or 26), y0 + 3, big and 14 or 11, big and 8 or 6, "tractor", { 0.8, 0.62, 0.1 })
  setc({ 0.3, 0.32, 0.38 })
  rect(x0 + (big and 30 or 23), y0 + 2, 2, big and 11 or 8)
  setc(P.steel)
  rect(x0 + (big and 30 or 23), y0 + 2, 1, big and 11 or 8)
  if big then
    Props.vehicle(C, x0 + 36, y0 + 17, 28, 10, "bowser", { 0.9, 0.92, 0.95 }, { 0.2, 0.4, 0.8 })
    -- fuel drums, tool cart, tyres
    for i = 0, 3 do Gfx.disc(x0 + 5 + i * 3, y0 + 4, 1, i % 2 == 0 and { 0.85, 0.15, 0.12 } or { 0.15, 0.3, 0.7 }) end
    setc({ 0.12, 0.35, 0.7 })
    rect(x0 + 6, y0 + 10, 8, 4)
    setc({ 0.4, 0.6, 0.9 })
    rect(x0 + 6, y0 + 10, 8, 1)
    Props.tyres(C, x0 + 20, y0 + 5, true)
    Props.tyres(C, x0 + 20, y0 + 10, false)
    -- cable drum
    Gfx.disc(x0 + w - 8, y0 + h - 8, 4, P.wood)
    Gfx.disc(x0 + w - 8, y0 + h - 8, 2, P.cable)
    Gfx.disc(x0 + w - 8, y0 + h - 8, 1, P.wood)
  else
    Props.tyres(C, x0 + 8, y0 + 4, true)
  end
  fenceV(C, x0 + w - 1, y0, h)
  -- hazard cones
  for i = 0, 2 do
    setc({ 1, 0.4, 0.1 })
    rect(x0 + 6 + i * 6, y0 + floor(h * 0.55) + 2, 2, 2)
  end
end

-- Entrance plaza (bottom right) --------------------------------------------------------------------------

function Areas.plaza(C, band)
  local P = C.P
  local x0, y0, w, h = rectOf(band, band.plaza)
  local big = C.big
  groundFill(C, x0, y0, w, h, shade(P.concourse, 1.14))
  -- hedges / trees along the back
  for tx = x0 + 6, x0 + w - 6, 11 do Props.tree(C, tx, y0 + h - 5 - (tx % 2), 4) end
  -- paved walkway with an arch
  local ax = x0 + floor(w * 0.30)
  local aw = big and 40 or 30
  setc(shade(P.concrete_tile or P.concourse_tile, 1.25))
  rect(ax, y0, aw, h)
  setc(P.road_line, 0.25)
  for yy = y0, y0 + h, 6 do rect(ax, yy, aw, 1) end
  -- turnstile booths either side
  local booth = function(bx, by, c)
    setc(P.fence_shadow, 0.35)
    rect(bx + 2, by + 2, 11, 8)
    setc({ 0.92, 0.92, 0.9 })
    rect(bx, by, 11, 8)
    setc(c)
    rect(bx - 1, by - 1, 13, 3)
    setc({ 1, 1, 1 }, 0.5)
    for sx = bx, bx + 10, 4 do rect(sx, by - 1, 2, 3) end
    setc(P.glass)
    rect(bx + 2, by + 4, 7, 3)
    if C.night then C.emit(bx + 2, by + 4, 7, 3, 1, 0.85, 0.5, 0.8) end
  end
  booth(ax - 14, y0 + 6, { 0.85, 0.2, 0.15 })
  booth(ax + aw + 3, y0 + 6, { 0.15, 0.35, 0.8 })
  -- arch gate
  setc(P.fence_shadow, 0.35)
  rect(ax + 3, y0 + 3, aw, 4)
  setc(P.steel_dark)
  rect(ax, y0, 3, 9)
  rect(ax + aw - 3, y0, 3, 9)
  setc({ 0.12, 0.2, 0.45 })
  rect(ax, y0, aw, big and 9 or 6)
  setc(P.logoGold)
  rect(ax, y0 + (big and 8 or 5), aw, 1)
  if big then PixelFont.print("ENTRANCE", ax + floor((aw - 47) / 2), y0 + 1, { 1, 1, 1 }, 1, false) end
  if C.night then C.emit(ax, y0, aw, big and 9 or 6, 0.3, 0.35, 0.6, 0.7) end
  -- visitors queueing between the barriers
  local cr = C.spec.crowd
  for qy = y0 + 13, y0 + h - 14, 5 do
    for _, off in ipairs({ 8, 14, 20, 26 }) do
      if C.rnd:random() < 0.55 and off < aw - 6 then
        Crowd.person({
          shirt = cr.shirtsRGB[C.rnd:random(1, #cr.shirtsRGB)], skin = cr.skinRGB[C.rnd:random(1, #cr.skinRGB)],
          hair = (C.rnd:random() < 0.6) and cr.hairRGB[C.rnd:random(1, #cr.hairRGB)] or nil,
        }, ax + off, qy, 0)
      end
    end
  end
  -- queue barriers
  setc(P.cable)
  for qy = y0 + 14, y0 + h - 10, 5 do
    rect(ax + 4, qy, 1, 3)
    rect(ax + aw - 5, qy, 1, 3)
  end
  setc(P.cable, 0.7)
  rect(ax + 4, y0 + 14, 1, max(0, h - 24))
  rect(ax + aw - 5, y0 + 14, 1, max(0, h - 24))
  -- emergency vehicles along the front right
  local vx = ax + aw + (big and 20 or 12)
  if vx + 24 < x0 + w then
    local vy = y0 + h - (big and 14 or 11)
    Props.vehicle(C, vx, vy, big and 24 or 18, big and 9 or 7, "ambulance", { 0.95, 0.95, 0.96 }, { 0.9, 0.15, 0.12 })
    if big and vx + 30 + 28 < x0 + w + 4 then
      Props.vehicle(C, vx + 30, vy - 1, 28, 10, "fire", { 0.78, 0.1, 0.08 }, { 1, 1, 1 })
    end
    -- animated beacons (blue / red) in the glow layer too
    local bx, by = vx + 1, vy + 1
    C.anim:add(bx - 1, by - 1, 5, 5, 3.0, 0, function(k)
      setc(k % 2 == 1 and { 0.25, 0.5, 1 } or { 0.1, 0.15, 0.3 })
      rect(bx, by, 2, 2)
    end)
    C.anim:add(bx - 3, by - 3, 9, 9, 3.0, 0, function(k)
      if k % 2 == 1 then
        setc({ 0.25, 0.5, 1 }, 0.8)
        rect(bx - 2, by - 2, 6, 6)
      end
    end, "glow")
  end
  -- kiosk with striped awning at the far left of the plaza
  local kx, ky = x0 + 4, y0 + 6
  setc(P.fence_shadow, 0.35)
  rect(kx + 2, ky + 2, 14, 9)
  setc({ 0.9, 0.85, 0.7 })
  rect(kx, ky, 14, 9)
  for i = 0, 13, 2 do
    setc((i / 2) % 2 == 0 and { 0.9, 0.2, 0.15 } or { 0.95, 0.95, 0.95 })
    rect(kx + i, ky, 2, 4)
  end
  if C.night then C.emit(kx, ky + 5, 14, 3, 1.0, 0.8, 0.45, 0.5) end
  -- flags by the arch
  if big then
    Props.flagPole(C, ax - 2, y0 + h - 22, 20, 10, 6, { 0.85, 0.15, 0.12 }, { 0.95, 0.95, 0.95 }, 1)
    Props.flagPole(C, ax + aw + 1, y0 + h - 22, 20, 10, 6, { 0.15, 0.35, 0.8 }, { 0.95, 0.85, 0.2 }, 3)
  end
end

-- Tyre barriers and trees in the free ground around the bends -------------------------------------------

local function insideAny(rects, x, y, pad)
  for _, r in ipairs(rects) do
    if x >= r.x - pad and x <= r.x + r.w + pad and y >= r.y - pad and y <= r.y + r.h + pad then return true end
  end
  return false
end

function Areas.wedges(C)
  local tr, L, rnd = C.tr, C.L, C.rnd
  local rects = C.plan.rects
  -- tyre barriers just beyond the apron at the bends
  local d = Plan.APRON + 0.55
  local last = -100
  local idx = 0
  for i = 1, tr.n, 3 do
    local x, y = Gfx.offsetPoint(tr, L, i, tr.w[i] + d)
    if x > 3 and x < L.w - 3 and y > L.hudTop + 3 and y < L.h - L.hudBottom - 3 and not insideAny(rects, x, y, 3)
      and (x - last) ^ 2 + (y - (C.lastTy or -100)) ^ 2 > 36 then
      idx = idx + 1
      Props.tyres(C, floor(x), floor(y), idx % 3 == 0)
      last, C.lastTy = x, y
    end
  end
  -- trees and lamp posts in the free corners
  local tries = 0
  local placed = 0
  while placed < (C.big and 26 or 14) and tries < 500 do
    tries = tries + 1
    local x = rnd:random(4, L.w - 4)
    local y = rnd:random(L.hudTop + 6, L.h - L.hudBottom - 6)
    if not insideAny(rects, x, y, 8) then
      local _, dd, _, w = Track.project(tr, (x - L.ox) / L.ppm, (L.oy - y) / L.ppm)
      if dd > w + Plan.APRON + 7.0 then
        Props.tree(C, x, y, 4 + rnd:random(0, 1))
        placed = placed + 1
      end
    end
  end
end

return Areas
