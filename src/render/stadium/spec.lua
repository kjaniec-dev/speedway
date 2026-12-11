-- Resolves a stadium art specification (stadiums/<id>.lua, hex strings) into render-ready colour
-- tables, validating it on the way (pure Lua: also used by the unit tests). The spec itself is never
-- modified.
local Spec = {}

local function hex(s)
  assert(type(s) == "string" and s:match("^#%x%x%x%x%x%x$"), "bad colour " .. tostring(s))
  return { tonumber(s:sub(2, 3), 16) / 255, tonumber(s:sub(4, 5), 16) / 255, tonumber(s:sub(6, 7), 16) / 255 }
end
Spec.hex = hex

local function list(l)
  local out = {}
  for i, s in ipairs(l) do out[i] = hex(s) end
  return out
end

local REQUIRED_PALETTE = {
  "concourse", "asphalt", "dirt_inside", "dirt_mid", "dirt_outside", "dirt_dark", "dirt_light",
  "kerb_a", "kerb_b", "fence_a", "fence_b", "fence_shadow", "concrete", "concrete_dark", "concrete_light",
  "roof", "roof_dark", "roof_edge", "sky_shadow",
}

-- Returns { P = palette, crowd = {...}, sponsors = {...}, ... } or raises an error with the offending key.
function Spec.resolve(spec)
  assert(type(spec) == "table", "stadium spec must be a table")
  local P = {}
  for k, v in pairs(spec.palette or {}) do
    if type(v) == "string" then P[k] = hex(v) else P[k] = list(v) end
  end
  for _, k in ipairs(REQUIRED_PALETTE) do assert(P[k], "palette." .. k .. " is required") end
  assert(P.grass and #P.grass >= 3, "palette.grass needs three greens")
  local logo = spec.logo or { word = "SPEEDWAY", year = "'96", ink = "#10131c", gold = "#f2b320", red = "#d62c20",
    white = "#f4f4ec", bed = { "#d62c20", "#f2b320" } }
  P.logoInk, P.logoGold, P.logoRed, P.logoWhite = hex(logo.ink), hex(logo.gold), hex(logo.red), hex(logo.white)
  local R = { P = P, logo = { word = logo.word, year = logo.year, bedRGB = list(logo.bed or { "#d62c20" }) } }
  local cr = spec.crowd
  assert(cr and cr.shirts and cr.skin and cr.hair, "crowd needs shirts, skin and hair")
  R.crowd = {
    shirtsRGB = list(cr.shirts), skinRGB = list(cr.skin), hairRGB = list(cr.hair), density = cr.density or 0.85,
    clubsRGB = {},
  }
  for i, c in ipairs(cr.clubs or { { cr.shirts[1], cr.shirts[3] } }) do R.crowd.clubsRGB[i] = list(c) end
  R.sponsors = {}
  assert(spec.sponsors and #spec.sponsors > 0, "sponsors are required")
  for i, s in ipairs(spec.sponsors) do
    assert(type(s.text) == "string" and #s.text > 0, "sponsor " .. i .. " needs text")
    R.sponsors[i] = { text = s.text, bgRGB = hex(s.bg), fgRGB = hex(s.fg), style = s.style }
  end
  local pits = spec.pits or { tents = { "#d62c20" }, crew = { "#d62c20" } }
  R.pits = { tentsRGB = list(pits.tents), crewRGB = list(pits.crew) }
  R.stands = { top = {}, bottom = {} }
  for side, cfg in pairs(spec.stands or {}) do
    local c = {}
    for k, v in pairs(cfg) do c[k] = v end
    c.seatsRGB = list(cfg.seats or { "#2b4ea0", "#e9eaf0" })
    R.stands[side] = c
  end
  R.buntColors = { hex("#d62c20"), hex("#f4f4ec"), hex("#1f4fb8"), hex("#f2b320") }
  return R
end

return Spec
