-- Race setup model of the arcade machine (G3, plan 4.2). Pure Lua 5.1, no LÖVE.
--
--   { competition = "quick" | "mini" | "gp" | "championship" | "custom",
--     heats = 1..15 (used by "custom" only), profile = "arcade" | "simulation",
--     difficulty = "easy" | "medium" | "hard", tieBreak = bool, look = "day" | "night" }
--
-- The seats are not part of the setup (they belong to the machine and to one session). The setup is
-- validated against Competition.PRESETS, so a bad persisted value can never reach Session.new.
local Competition = require("src.comp.competition")

local Setup = {}

Setup.PROFILES = { "arcade", "simulation" }
Setup.DIFFICULTIES = { "easy", "medium", "hard" }
Setup.DIFFICULTY_VALUE = { easy = 0.2, medium = 0.5, hard = 0.85 } -- the same table as main.lua
Setup.LOOKS = { "day", "night" }
Setup.MIN_HEATS, Setup.MAX_HEATS = Competition.MIN_HEATS, Competition.MAX_HEATS

-- Ordered MODE rows. `heats` is nil for custom (taken from setup.heats).
Setup.COMPETITIONS = {
  { id = "quick", label = "QUICK RACE", heats = Competition.PRESETS.quick },
  { id = "mini", label = "MINI CUP", heats = Competition.PRESETS.mini },
  { id = "gp", label = "GRAND PRIX", heats = Competition.PRESETS.gp },
  { id = "championship", label = "CHAMPIONSHIP", heats = Competition.PRESETS.championship },
  { id = "custom", label = "CUSTOM", heats = nil },
}

-- Estimated play time of one heat including the result and standings screens (a 4-lap heat is about
-- 62 to 73 s long, plus the screens). Only used for the duration shown on the MODE rows.
Setup.SECONDS_PER_HEAT = 80

local function indexOf(list, v)
  for i, x in ipairs(list) do if x == v then return i end end
  return nil
end

local function competitionIndex(id)
  for i, c in ipairs(Setup.COMPETITIONS) do if c.id == id then return i end end
  return nil
end
Setup.competitionIndex = competitionIndex

function Setup.default()
  return { competition = "mini", heats = 5, profile = "arcade", difficulty = "medium", tieBreak = false, look = "day" }
end

local function clampHeats(v, fallback)
  local n = tonumber(v)
  if not n or n ~= n then return fallback end
  n = math.floor(n + 0.5)
  if n < Setup.MIN_HEATS then n = Setup.MIN_HEATS end
  if n > Setup.MAX_HEATS then n = Setup.MAX_HEATS end
  return n
end

-- Returns a fresh, always valid setup: bad or missing fields fall back to the defaults.
function Setup.validate(t)
  local d = Setup.default()
  if type(t) ~= "table" then return d end
  local out = {}
  out.competition = competitionIndex(t.competition) and t.competition or d.competition
  out.heats = clampHeats(t.heats, d.heats)
  out.profile = indexOf(Setup.PROFILES, t.profile) and t.profile or d.profile
  out.difficulty = Setup.DIFFICULTY_VALUE[t.difficulty] and t.difficulty or d.difficulty
  out.tieBreak = t.tieBreak == true
  out.look = indexOf(Setup.LOOKS, t.look) and t.look or d.look
  return out
end

-- Number of heats of a setup.
function Setup.heatsOf(setup)
  local i = competitionIndex(setup.competition)
  local c = i and Setup.COMPETITIONS[i]
  if c and c.heats then return c.heats end
  return clampHeats(setup.heats, Setup.default().heats)
end

-- Estimated play time in seconds of a setup (or of a competition id with an optional heat count).
function Setup.estimateSeconds(setup, heats)
  local n
  if type(setup) == "table" then n = Setup.heatsOf(setup)
  else n = heats or Setup.heatsOf({ competition = setup, heats = heats }) end
  return n * Setup.SECONDS_PER_HEAT
end

-- "ABOUT 6 MIN": rounded to the nearest minute, never below 1.
function Setup.estimateText(seconds)
  local min = math.floor(seconds / 60 + 0.5)
  if min < 1 then min = 1 end
  return "ABOUT " .. min .. " MIN"
end

local function step(list, v, dir)
  local i = indexOf(list, v) or 1
  return list[(i - 1 + dir) % #list + 1]
end

-- Change one field by one step (dir = +1 / -1) and return a new, valid setup. Unknown fields change nothing.
-- competition: moves along the MODE rows; heats: 1..15 (wraps); the others cycle their values.
function Setup.cycle(setup, field, dir)
  local out = Setup.validate(setup)
  dir = (dir or 1) >= 0 and 1 or -1
  if field == "profile" then out.profile = step(Setup.PROFILES, out.profile, dir)
  elseif field == "difficulty" or field == "ai" then out.difficulty = step(Setup.DIFFICULTIES, out.difficulty, dir)
  elseif field == "tieBreak" or field == "tiebreak" then out.tieBreak = not out.tieBreak
  elseif field == "look" or field == "time" then out.look = step(Setup.LOOKS, out.look, dir)
  elseif field == "heats" then
    out.heats = (out.heats - Setup.MIN_HEATS + dir) % (Setup.MAX_HEATS - Setup.MIN_HEATS + 1) + Setup.MIN_HEATS
  elseif field == "competition" then
    local i = competitionIndex(out.competition) or 1
    out.competition = Setup.COMPETITIONS[(i - 1 + dir) % #Setup.COMPETITIONS + 1].id
  end
  return out
end

-- Options for Session.new: heats (preset name or the custom number), humans ascending, profile, difficulty number,
-- tieBreak and seed. `seats` is a list of slots (duplicates and out-of-range ones are dropped); `{}` is an AI-only run.
function Setup.sessionOpts(setup, seats, seed)
  local s = Setup.validate(setup)
  local seen, humans = {}, {}
  for _, slot in ipairs(seats or {}) do
    if type(slot) == "number" and slot >= 1 and slot <= 4 and slot == math.floor(slot) and not seen[slot] then
      seen[slot] = true
      humans[#humans + 1] = slot
    end
  end
  table.sort(humans)
  local heats = s.competition == "custom" and s.heats or s.competition
  return {
    heats = heats, humans = humans, profile = s.profile, difficulty = Setup.DIFFICULTY_VALUE[s.difficulty],
    tieBreak = s.tieBreak, seed = seed or 1,
  }
end

-- Seed of the n-th session of a machine whose base seed is `base`. Pure integer arithmetic below 2^53, so it is
-- the same on LuaJIT and Lua 5.1; the machine never reads a clock.
function Setup.seedFor(base, counter)
  local b = math.floor(tonumber(base) or 1)
  local c = math.floor(tonumber(counter) or 0)
  return (b + c * 7919) % 2000000011 + 1
end

return Setup
