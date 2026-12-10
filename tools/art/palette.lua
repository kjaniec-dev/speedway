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
  tire = ramp { "#07070a", "#101015", "#1a1a21", "#27272f", "#383842", "#6a6a7a" },
  rim = ramp { "#2a2e3c", "#4a5064", "#7a839a", "#aab4cc", "#dde6f6", "#ffffff" },
  spokes = ramp { "#0e1018", "#181b26", "#242836", "#323849", "#454c60", "#6a7490" },
  frame = ramp { "#0c0e16", "#161a26", "#252b3c", "#38405a", "#525c7e", "#8a96bc" },
  engine = ramp { "#1c1f2c", "#3a4056", "#6a728e", "#9ea7c2", "#d0d8ee", "#ffffff" },
  engine_dark = ramp { "#08090e", "#10121a", "#1b1e2b", "#2a2e40", "#3e4460", "#6a7498" },
  chrome = ramp { "#161a2a", "#2e3650", "#58648a", "#8996b8", "#c0cce8", "#f4f8ff" },
  seat = ramp { "#07070a", "#101015", "#1a1a21", "#27272f", "#383842", "#6a6a7a" },
  suit = ramp { "#07080e", "#0e1220", "#161c34", "#222b4c", "#34416c", "#5a6a9c" },
  boot = ramp { "#0a0806", "#1a130e", "#2c2018", "#44322a", "#665044", "#9c8070" },
  steel = ramp { "#1a1e2e", "#3c4660", "#76829e", "#b4c0d8", "#e8f0ff", "#ffffff" },
  visor = ramp { "#04060c", "#0a1020", "#122038", "#1e3a5c", "#3a6a96", "#bfe8ff" },
  glove = ramp { "#0a0a0e", "#14141a", "#20202a", "#30303c", "#46465a", "#76768e" },
  chain = ramp { "#2a2a30", "#44444c", "#66666e", "#8a8a94", "#b0b0ba", "#d8d8e0" },
  yoke = ramp { "#08080e", "#12121c", "#1e1e2c", "#2c2c40", "#404058", "#707090" },
  tank = ramp { "#07080e", "#0e1018", "#171a28", "#262b40", "#3a4260", "#9aa6cc" },
  grip = ramp { "#07070a", "#101015", "#1a1a21", "#27272f", "#383842", "#6a6a7a" },
}

-- Team (helmet) colours: red, blue, white, yellow.
Palette.TEAMS = {
  red = {
    main = ramp { "#2a0610", "#6e0f1c", "#b8202c", "#ec4a3c", "#ff8a72", "#ffe0d0" },
    accent = ramp { "#3c4262", "#7a82a6", "#c4cade", "#eef1fa", "#ffffff", "#ffffff" },
  },
  blue = {
    main = ramp { "#0a1236", "#173488", "#2762d6", "#58a0ff", "#9cd0ff", "#e4f4ff" },
    accent = ramp { "#3c4262", "#7a82a6", "#c4cade", "#eef1fa", "#ffffff", "#ffffff" },
  },
  white = {
    main = ramp { "#3c4262", "#7a82a6", "#c4cade", "#eef1fa", "#ffffff", "#ffffff" },
    accent = ramp { "#0a1236", "#173488", "#2762d6", "#2762d6", "#58a0ff", "#9cd0ff" },
  },
  yellow = {
    main = ramp { "#4a3600", "#9a6c00", "#eeb200", "#ffdc2a", "#fff27a", "#ffffe0" },
    accent = ramp { "#08080e", "#12121c", "#1e1e2c", "#2c2c40", "#404058", "#707090" },
  },
}

Palette.TEAM_ORDER = { "red", "blue", "white", "yellow" }

-- material name -> { ramp name | "main" | "accent", glossy = bool }
Palette.MATERIALS = {
  tire = { "tire" }, rim = { "rim", glossy = true }, spokes = { "spokes" }, frame = { "frame" },
  engine = { "engine" }, engine_dark = { "engine_dark" }, chrome = { "chrome", glossy = true },
  seat = { "seat" }, team = { "main", glossy = true }, suit = { "suit" }, boot = { "boot" },
  steel = { "steel", glossy = true }, helmet = { "main", glossy = true }, visor = { "visor", glossy = true },
  stripe = { "accent" }, glove = { "glove" }, chain = { "chain" }, jacket = { "main" },
  yoke = { "yoke" }, grip = { "grip" }, tank = { "tank", glossy = true },
}

function Palette.colour(matName, team, tone)
  local m = Palette.MATERIALS[matName]
  local r = m[1]
  local ramp_
  if r == "main" or r == "accent" then ramp_ = Palette.TEAMS[team][r] else ramp_ = Palette.RAMPS[r] end
  return ramp_[tone]
end

return Palette
