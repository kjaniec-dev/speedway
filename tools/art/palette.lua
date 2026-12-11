-- Colour ramps of the sprite baker. Every ramp is 6 tones: 1 darkest .. 5 lightest, 6 = specular
-- highlight. One shared palette family keeps bikes, riders, stadium and HUD visually coherent.
local Palette = {}

local function hex(s)
  return { tonumber(s:sub(2, 3), 16), tonumber(s:sub(4, 5), 16), tonumber(s:sub(6, 7), 16) }
end

local function ramp(list)
  local out = {}
  for i, h in ipairs(list) do out[i] = hex(h) end
  return out
end

Palette.RAMPS = {
  tire = ramp { "#0a0a0f", "#15151c", "#22222c", "#33333f", "#4b4b5a", "#8a8a9c" },
  rim = ramp { "#2f3446", "#58607a", "#8d98b4", "#bcc7e0", "#e6eeff", "#ffffff" },
  spokes = ramp { "#14172a", "#222740", "#323a58", "#46506e", "#5e6a8c", "#8a96b8" },
  frame = ramp { "#10131e", "#1c2132", "#2c334a", "#414b6a", "#6b78a0", "#b4c2e4" },
  engine = ramp { "#1a1e2e", "#323a54", "#566282", "#8896b8", "#c0cde8", "#ffffff" },
  engine_dark = ramp { "#080a12", "#10131e", "#1a1f30", "#283048", "#3c4666", "#6a7898" },
  chrome = ramp { "#1c2236", "#3a4666", "#667699", "#9aaace", "#cdd8f0", "#ffffff" },
  seat = ramp { "#0a0a0f", "#15151c", "#22222c", "#33333f", "#4b4b5a", "#8a8a9c" },
  -- leathers: dark, but with enough range to show the knee and thigh shape
  suit = ramp { "#090b14", "#131829", "#1f2740", "#2f3a5a", "#46557e", "#7686b2" },
  boot = ramp { "#0d0a08", "#1e1712", "#33261e", "#4e3a2e", "#70584a", "#a88c78" },
  steel = ramp { "#2a3046", "#566080", "#96a2c0", "#d0daf0", "#f4f8ff", "#ffffff" },
  visor = ramp { "#04060e", "#0a1226", "#142642", "#245080", "#4a88c0", "#d4f2ff" },
  glove = ramp { "#0c0c12", "#18181f", "#262630", "#3a3a48", "#54546a", "#8888a4" },
  chain = ramp { "#2c2c34", "#48484f", "#6c6c76", "#92929c", "#b8b8c4", "#e0e0ea" },
  grip = ramp { "#0a0a0f", "#15151c", "#22222c", "#33333f", "#4b4b5a", "#8a8a9c" },
  tank = ramp { "#0e1120", "#181e36", "#262f52", "#3a4676", "#5a6aa0", "#b4c6f0" },
  -- the shared kevlar jacket: a light cool grey, so rider torso, dark leathers and coloured
  -- helmet read as three separate masses (the team colour lives on helmet, yoke, mudguard)
  jacket = ramp { "#3a4262", "#5e6a94", "#8d9ac4", "#bac6e8", "#e0e8fa", "#ffffff" },
  bib = ramp { "#58608a", "#8a94bc", "#bcc6e4", "#e2e8f8", "#ffffff", "#ffffff" },
  collar = ramp { "#07080e", "#0e1020", "#181c34", "#262c4c", "#383f68", "#566090" },
}

-- Team (helmet) colours: red, blue, white, yellow.
Palette.TEAMS = {
  red = {
    main = ramp { "#3a0814", "#8a1424", "#d42a34", "#ff5440", "#ff9478", "#fff0e0" },
    accent = ramp { "#4a5072", "#8a92b4", "#cdd3ea", "#f4f6fc", "#ffffff", "#ffffff" },
  },
  blue = {
    main = ramp { "#0a1438", "#1a3a94", "#2e70e6", "#5eaaff", "#a4d8ff", "#eaf8ff" },
    accent = ramp { "#4a5072", "#8a92b4", "#cdd3ea", "#f4f6fc", "#ffffff", "#ffffff" },
  },
  white = {
    main = ramp { "#4a5072", "#8a92b4", "#cdd3ea", "#f2f4fc", "#ffffff", "#ffffff" },
    accent = ramp { "#0a1438", "#1a3a94", "#2e70e6", "#2e70e6", "#5eaaff", "#a4d8ff" },
    -- a white helmet needs a dark jacket behind it to stay a separate shape
    jacket = ramp { "#0e1018", "#1c202c", "#2e3446", "#454d66", "#646e8e", "#939ec0" },
  },
  yellow = {
    main = ramp { "#523c00", "#a87800", "#f4b800", "#ffe030", "#fff68a", "#ffffe8" },
    accent = ramp { "#0a0a12", "#16161f", "#262632", "#3a3a4c", "#54546a", "#8888a4" },
  },
}

Palette.TEAM_ORDER = { "red", "blue", "white", "yellow" }

-- material name -> { ramp name | "main" | "accent", glossy = bool }
Palette.MATERIALS = {
  tire = { "tire" }, rim = { "rim", glossy = true }, spokes = { "spokes" }, frame = { "frame", glossy = true },
  engine = { "engine" }, engine_dark = { "engine_dark" }, chrome = { "chrome", glossy = true },
  seat = { "seat" }, team = { "main", glossy = true }, suit = { "suit" }, boot = { "boot" },
  steel = { "steel", glossy = true }, helmet = { "main", glossy = true }, visor = { "visor", glossy = true },
  stripe = { "accent" }, glove = { "glove" }, chain = { "chain" }, jacket = { "jacket" },
  yoke = { "main" }, grip = { "grip" }, tank = { "tank", glossy = true }, bib = { "bib" }, collar = { "collar" },
}

-- Selective outline groups: where two different groups meet, the pixel that lies BEHIND gets a
-- dark edge, which separates rider / helmet / jacket / bike without a global outline.
Palette.GROUP = {
  helmet = "head", visor = "head", stripe = "head",
  jacket = "torso", yoke = "torso", bib = "torso", collar = "torso", glove = "arm",
  suit = "legs", boot = "legs", steel = "legs",
  tire = "wheel", rim = "wheel", spokes = "wheel",
}

function Palette.colour(matName, team, tone)
  local m = Palette.MATERIALS[matName]
  local r = m[1]
  local ramp_
  if r == "main" or r == "accent" then ramp_ = Palette.TEAMS[team][r]
  else ramp_ = Palette.TEAMS[team] and Palette.TEAMS[team][r] or Palette.RAMPS[r] end
  return ramp_[tone]
end

return Palette
