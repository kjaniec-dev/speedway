-- Small pixel-art props shared by the stadium areas: trees, tyre stacks, vehicles, tents, parked
-- bikes, mechanics, flags, lamp posts. Everything is drawn in screen pixels into the current canvas.
local Gfx = require("src.render.stadium.gfx")

local Props = {}

local floor, max = math.floor, math.max
local setc, rect, shade = Gfx.setc, Gfx.rect, Gfx.shade

-- Drop shadow towards the lower right (sun in the upper left)
function Props.shadow(x, y, w, h, a, C)
  setc(C.P.fence_shadow, a or 0.3)
  rect(x + 2, y + 2, w, h)
end

function Props.tree(C, x, y, r)
  local P = C.P
  Gfx.disc(x + 3, y + 3, r, P.fence_shadow, 0.3)
  Gfx.disc(x, y, r, P.tree_c)
  Gfx.disc(x - 1, y - 1, max(2, r - 1), (floor(x + y) % 2 == 0) and P.tree_a or P.tree_b)
  setc(shade(P.tree_b, 1.3), 0.85)
  rect(x - r + 2, y - r + 1, 2, 1)
  rect(x - r + 1, y - r + 2, 1, 2)
  setc(P.tree_c, 0.8)
  rect(x + 1, y + r - 2, 2, 1)
end

-- Two or three stacked tyres seen from above: dark discs with a bright rim; `white` painted stacks
function Props.tyres(C, x, y, white)
  local P = C.P
  setc(P.fence_shadow, 0.35)
  rect(x - 2, y + 1, 7, 4)
  local c = white and { 0.9, 0.9, 0.92 } or P.tyre
  local r = white and { 1, 1, 1 } or P.tyre_light
  Gfx.disc(x, y, 2, c)
  setc(r)
  rect(x - 1, y - 2, 2, 1)
  setc(P.tyre, 1)
  rect(x, y, 1, 1)
  Gfx.disc(x + 3, y + 1, 2, c)
  setc(r)
  rect(x + 2, y - 1, 2, 1)
  setc(P.tyre, 1)
  rect(x + 3, y + 1, 1, 1)
end

-- Vehicle seen from above, heading to the right (+x). kind: van, truck, ambulance, fire, tractor, bowser, car.
function Props.vehicle(C, x, y, w, h, kind, body, accent)
  local P = C.P
  -- shadow, wheels
  setc(P.fence_shadow, 0.35)
  rect(x + 2, y + 2, w, h)
  setc(P.tyre)
  rect(x + floor(w * 0.12), y - 1, 3, 1)
  rect(x + floor(w * 0.12), y + h, 3, 1)
  rect(x + floor(w * 0.70), y - 1, 3, 1)
  rect(x + floor(w * 0.70), y + h, 3, 1)
  setc(body)
  rect(x, y, w, h)
  setc(shade(body, 1.18))
  rect(x, y, w, 1)
  setc(shade(body, 0.7))
  rect(x, y + h - 1, w, 1)
  local cabW = (kind == "car") and floor(w * 0.45) or max(3, floor(w * 0.26))
  local cabX = x + w - cabW
  if kind == "tractor" then
    setc(P.fence_shadow)
    rect(x + 1, y + 1, w - 2, h - 2)
    setc(body)
    rect(x + 3, y + 1, w - 7, h - 2)
    setc(P.glass)
    rect(x + 4, y + 2, 4, h - 4)
    setc(P.glass_sky, 0.4)
    rect(x + 4, y + 2, 4, 1)
  else
    setc(P.glass)
    rect(cabX + 1, y + 1, cabW - 1, h - 2)
    setc(P.glass_sky, 0.45)
    rect(cabX + 1, y + 1, cabW - 1, 1)
    setc(shade(body, 0.8))
    rect(cabX, y, 1, h)
  end
  if kind == "ambulance" or kind == "fire" then
    setc(accent or { 1, 1, 1 })
    rect(x, y + floor(h / 2) - 1, w - cabW, 2)
    setc({ 0.9, 0.1, 0.1 })
    rect(x + floor((w - cabW) / 2) - 1, y + floor(h / 2) - 2, 3, 1)
    rect(x + floor((w - cabW) / 2), y + floor(h / 2) - 3, 1, 3)
    setc({ 0.9, 0.1, 0.1 })
    rect(x, y, 1, 1)
  elseif kind == "bowser" then
    setc({ 0.45, 0.65, 0.9 })
    rect(x + 2, y + 1, w - cabW - 3, h - 2)
    setc({ 0.75, 0.88, 1 })
    rect(x + 3, y + 1, w - cabW - 5, 1)
    setc({ 0.3, 0.45, 0.7 })
    rect(x + 2, y + h - 2, w - cabW - 3, 1)
  elseif kind == "truck" or kind == "van" then
    setc(accent or shade(body, 0.85))
    rect(x + 1, y + 2, w - cabW - 2, 1)
  end
end

-- Mechanic / crew member: head, shirt, trousers; `arm` raises a tool (animation poses 0..2)
function Props.mechanic(_, x, y, shirt, arm)
  setc({ 0.92, 0.72, 0.55 })
  rect(x, y, 2, 2)
  setc(shirt)
  rect(x - 1, y + 2, 4, 3)
  setc({ 0.12, 0.14, 0.2 })
  rect(x - 1, y + 4, 4, 1)
  setc({ 0.95, 0.75, 0.58 })
  if arm == 1 then rect(x + 3, y + 1, 1, 2)
  elseif arm == 2 then rect(x + 3, y - 1, 1, 3) end
  if arm and arm > 0 then
    setc({ 0.78, 0.8, 0.88 })
    rect(x + 3, y - 1 + (arm == 1 and 2 or 0), 2, 1)
  end
end

-- A parked speedway bike seen from above heading right; frame colour = team colour
function Props.bike(C, x, y, team, len)
  local P = C.P
  len = len or 15
  setc(P.fence_shadow, 0.35)
  rect(x + 1, y + 2, len, 4)
  -- wheels
  setc(P.tyre)
  rect(x, y + 1, 3, 3)
  rect(x + len - 3, y + 1, 3, 3)
  setc(P.tyre_light)
  rect(x + 1, y + 2, 1, 1)
  rect(x + len - 2, y + 2, 1, 1)
  -- frame, engine, tank, seat
  setc({ 0.3, 0.32, 0.38 })
  rect(x + 3, y + 2, len - 6, 1)
  setc({ 0.55, 0.58, 0.66 })
  rect(x + floor(len * 0.4), y + 1, 3, 3)
  setc(team)
  rect(x + floor(len * 0.55), y + 1, 4, 2)
  setc({ 0.08, 0.08, 0.1 })
  rect(x + 4, y + 1, 3, 2)
  -- bars
  setc({ 0.8, 0.82, 0.9 })
  rect(x + len - 5, y, 1, 5)
end

-- Tall flag on a pole whose cloth is animated by the caller (see Props.flagFrames)
function Props.flagFrame(_, x, y, w, h, k, c1, c2)
  for col = 0, w - 1 do
    local wave = floor(math.sin(k * 1.05 + col * 0.7) * 1.2 + 0.5)
    for row = 0, h - 1 do
      local c = (row * 2 >= h) and c2 or c1
      setc(col % 4 == 3 and shade(c, 0.88) or c)
      rect(x + col, y + row + wave, 1, 1)
    end
  end
end

function Props.flagPole(C, x, y, h, w, fh, c1, c2, phase)
  setc(C.P.steel_dark)
  rect(x, y, 1, h)
  setc({ 0.9, 0.9, 0.95 })
  rect(x, y, 1, 1)
  C.anim:add(x + 1, y, w, fh + 3, 5.5, phase or 0, function(k) Props.flagFrame(C, x + 1, y + 1, w, fh, k, c1, c2) end)
end

function Props.lampPost(C, x, y, h)
  local P = C.P
  setc(P.fence_shadow, 0.3)
  rect(x + 1, y + 1, 2, 1)
  setc(P.steel_dark)
  rect(x, y - h, 1, h + 1)
  setc(P.steel)
  rect(x - 1, y - h - 1, 3, 1)
  if C.night then C.emit(x - 1, y - h, 3, 2, 1, 0.9, 0.6, 0.8) end
end

return Props
