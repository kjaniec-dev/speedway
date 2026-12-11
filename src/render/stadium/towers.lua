-- Floodlight towers: lattice mast sheared up the screen with height (same oblique projection as
-- the sprites), a lamp bank of two or three rows, a service platform, a long cast shadow by day.
local Gfx = require("src.render.stadium.gfx")

local Towers = {}

local setc, rect = Gfx.setc, Gfx.rect

-- Returns the lamp description used by the lighting module.
local function drawTower(C, t, rows)
  local P = C.P
  local H = C.plan.mastH
  local bx, by = t.x, t.y
  if not C.night then
    -- long shadow towards the lower right, with the lamp bank's shadow at the end
    setc(P.fence_shadow, 0.26)
    love.graphics.setLineWidth(2)
    love.graphics.line(bx, by, bx + 0.7 * H, by + 0.78 * H)
    rect(bx + 0.7 * H - 8, by + 0.78 * H - 2, 20, 6)
    love.graphics.setLineWidth(1)
  end
  -- footing
  setc(P.concrete_dark)
  rect(bx - 4, by - 2, 9, 5)
  setc(P.concrete_light)
  rect(bx - 4, by - 2, 9, 1)
  -- lattice mast: two rails with diagonal braces
  setc(P.concrete)
  rect(bx - 1, by - H, 3, H)
  setc(P.roof_edge, 0.7)
  rect(bx - 1, by - H, 1, H)
  setc(P.concrete_dark)
  for y = by - H + 3, by - 2, 4 do
    rect(bx - 2, y, 5, 1)
  end
  setc(P.steel_dark)
  for y = by - H + 5, by - 4, 8 do
    rect(bx - 2, y, 1, 3)
    rect(bx + 2, y + 3, 1, 3)
  end
  -- service platform
  setc(P.steel_dark)
  rect(bx - 4, by - H + 6, 9, 2)
  setc(P.hi_vis)
  rect(bx - 4, by - H + 6, 9, 1)
  -- lamp bank
  local lw = C.big and 24 or 20
  local lh = rows * 4 + 2
  local lx, ly = bx - lw / 2, by - H - lh + 2
  setc(P.fence_shadow)
  rect(lx - 1, ly - 1, lw + 2, lh + 2)
  setc(P.concrete_dark)
  rect(lx, ly, lw, lh)
  local cols = math.floor((lw - 1) / 3)
  for i = 0, cols - 1 do
    for j = 0, rows - 1 do
      setc({ 1, 0.96, 0.78 })
      rect(lx + 1 + i * 3, ly + 1 + j * 4, 2, 3)
      setc({ 1, 1, 1 })
      rect(lx + 1 + i * 3, ly + 1 + j * 4, 1, 1)
    end
  end
  return { lx + lw / 2, ly + lh / 2, t.sx, t.sy, bx, by, lw = lw, lh = lh }
end

function Towers.draw(C)
  local lamps = {}
  for i, t in ipairs(C.plan.towers) do
    -- the two towers on the main-stand side carry bigger banks than the two on the terrace side
    lamps[#lamps + 1] = drawTower(C, t, t.sy > 0 and 3 or 2)
    lamps[#lamps].index = i
  end
  return lamps
end

return Towers
