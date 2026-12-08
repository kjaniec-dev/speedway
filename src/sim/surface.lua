-- Spatial surface model in track space: a grid of cells along s (CELL metres) and
-- across the normalized width u (0 = inner kerb, 1 = outer fence).
--
-- Each cell stores:
--   grip  - multiplier on tyre friction (1 = reference surface)
--   loose - amount of loose dirt (0..1): adds rolling drag
--
-- G0 initializes the grid from the track's static cross-section profile. The grid is
-- plain data, so later milestones can evolve it (wear, grooves, dirt displacement) and
-- persist it between heats per stadium. Pure Lua 5.1.
local mathx = require("src.core.mathx")

local floor = math.floor

local Surface = {}

local CELL = 2.0  -- metres along s
local NU = 16     -- cells across the width

local DEFAULT = {
  grip = { { 0.0, 0.85 }, { 0.3, 1.0 }, { 0.7, 1.03 }, { 1.0, 1.1 } },
  loose = { { 0.0, 0.0 }, { 0.5, 0.15 }, { 1.0, 0.8 } },
  grass = { grip = 0.55, drag = 0.25 },
}

function Surface.new(track)
  local prof = track.def.surface or DEFAULT
  local gripCurve = prof.grip or DEFAULT.grip
  local looseCurve = prof.loose or DEFAULT.loose
  local grass = prof.grass or DEFAULT.grass
  local ns = math.max(1, floor(track.length / CELL + 0.5))
  local sf = {
    ns = ns, nu = NU, cell = track.length / ns,
    grip = {}, loose = {},
    grassGrip = grass.grip, grassDrag = grass.drag,
  }
  for i = 1, ns do
    for j = 1, NU do
      local u = (j - 0.5) / NU
      local k = (i - 1) * NU + j
      sf.grip[k] = mathx.curve(gripCurve, u)
      sf.loose[k] = mathx.curve(looseCurve, u)
    end
  end
  return sf
end

-- Returns grip multiplier, loose-dirt amount and extra grass drag at track coords.
function Surface.sample(sf, s, u)
  if u < 0 then
    return sf.grassGrip, 0, sf.grassDrag
  end
  local fi = mathx.wrap(s, sf.ns * sf.cell) / sf.cell
  local i = floor(fi) % sf.ns + 1
  -- linear interpolation across u (cells are coarse); nearest along s
  local fu = mathx.clamp(u, 0, 1) * sf.nu - 0.5
  local j0 = floor(fu)
  local t = fu - j0
  if j0 < 0 then j0, t = 0, 0 end
  local j1 = j0 + 1
  if j1 > sf.nu - 1 then j1 = sf.nu - 1 end
  if j0 > sf.nu - 1 then j0 = sf.nu - 1 end
  local base = (i - 1) * sf.nu + 1
  local g = sf.grip[base + j0] + (sf.grip[base + j1] - sf.grip[base + j0]) * t
  local l = sf.loose[base + j0] + (sf.loose[base + j1] - sf.loose[base + j0]) * t
  return g, l, 0
end

return Surface
