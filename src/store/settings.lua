-- Player/operator settings (volumes, mute, music in race, last setup, look) in the same text
-- container as the records. Pure Lua 5.1.
--
-- File rows (format version 1), unknown keys are ignored, invalid values fall back to the default:
--   volume_master 8          (also volume_engines / volume_effects / volume_crowd / volume_music, 0..10)
--   muted 0                  (0 or 1)
--   music_in_race 0          (0 or 1)
--   look day                 (day | night)
--   setup competition=mini heats=4 profile=arcade difficulty=medium tiebreak=0 look=day
local Store = require("src.store.store")

local Settings = {}
Settings.__index = Settings

Settings.VERSION = 1
Settings.VOLUME_KEYS = { "volume_master", "volume_engines", "volume_effects", "volume_crowd", "volume_music" }
Settings.DEFAULTS = {
  volume_master = 10, volume_engines = 9, volume_effects = 9, volume_crowd = 7, volume_music = 7,
  muted = false, music_in_race = false, look = "day",
  -- setup = nil until the first one is saved
}
Settings.COMPETITIONS = { quick = true, mini = true, gp = true, championship = true, custom = true }
Settings.DIFFICULTIES = { easy = true, medium = true, hard = true }
Settings.LOOKS = { day = true, night = true }
Settings.DEFAULT_SETUP = { competition = "mini", heats = 4, profile = "arcade", difficulty = "medium",
  tieBreak = false, look = "day" }

local floor = math.floor

local function validId(s)
  return type(s) == "string" and #s >= 1 and #s <= 24 and s:find("^[a-z0-9_]+$") ~= nil
end

local function isInt(v) return type(v) == "number" and v == v and v == floor(v) end

local VALIDATE = {}
for _, k in ipairs(Settings.VOLUME_KEYS) do
  VALIDATE[k] = function(v) return isInt(v) and v >= 0 and v <= 10 end
end
VALIDATE.muted = function(v) return type(v) == "boolean" end
VALIDATE.music_in_race = VALIDATE.muted
VALIDATE.look = function(v) return type(v) == "string" and Settings.LOOKS[v] == true end

local SETUP_VALIDATE = {
  competition = function(v) return type(v) == "string" and Settings.COMPETITIONS[v] == true end,
  heats = function(v) return isInt(v) and v >= 1 and v <= 15 end,
  profile = validId,
  difficulty = function(v) return type(v) == "string" and Settings.DIFFICULTIES[v] == true end,
  tieBreak = function(v) return type(v) == "boolean" end,
  look = VALIDATE.look,
}
local SETUP_FIELDS = { "competition", "heats", "profile", "difficulty", "tieBreak", "look" }

local function copySetup(t)
  local o = {}
  for _, f in ipairs(SETUP_FIELDS) do o[f] = t[f] end
  return o
end

-- Validate a setup table; missing fields come from the defaults. Returns a fresh table or nil, field.
local function normaliseSetup(t)
  if type(t) ~= "table" then return nil, "setup" end
  local out = copySetup(Settings.DEFAULT_SETUP)
  for _, f in ipairs(SETUP_FIELDS) do
    if t[f] ~= nil then
      if not SETUP_VALIDATE[f](t[f]) then return nil, f end
      out[f] = t[f]
    end
  end
  return out
end

-- parsing / serialising ------------------------------------------------------------------------------

local function parseBool(tok)
  if tok == "1" then return true elseif tok == "0" then return false end
  return nil
end

local function newValues()
  local v = {}
  for k, d in pairs(Settings.DEFAULTS) do v[k] = d end
  return v
end

local function parse(rows)
  local v, dropped = newValues(), 0
  local lookRow = false
  for _, tok in ipairs(rows) do
    local key, val = tok[1], tok[2]
    local ok = false
    if VALIDATE[key] and val and #tok == 2 then
      local parsed
      if key == "muted" or key == "music_in_race" then
        parsed = parseBool(val)
      elseif key == "look" then
        parsed = val
      elseif #val <= 2 and val:find("^%d+$") then
        parsed = tonumber(val)
      end
      if parsed ~= nil and VALIDATE[key](parsed) then
        v[key] = parsed
        ok = true
        if key == "look" then lookRow = true end
      end
    elseif key == "setup" then
      local raw = {}
      for i = 2, #tok do
        local k, x = tok[i]:match("^([a-z]+)=(%S*)$")
        if k == "heats" then
          raw.heats = (#x <= 2 and x:find("^%d+$")) and tonumber(x) or "bad"
        elseif k == "tiebreak" then
          local b = parseBool(x)
          if b == nil then raw.tieBreak = "bad" else raw.tieBreak = b end
        elseif k then
          raw[k] = x
        end
      end
      -- invalid fields are dropped one by one, the rest of the line still counts
      local clean = {}
      for _, f in ipairs(SETUP_FIELDS) do
        if raw[f] ~= nil and SETUP_VALIDATE[f](raw[f]) then clean[f] = raw[f] end
      end
      v.setup = normaliseSetup(clean)
      ok = true
    end
    if not ok and VALIDATE[key] ~= nil then dropped = dropped + 1 end
  end
  -- the standalone look and the setup's look are one preference
  if v.setup then
    if lookRow then v.setup.look = v.look else v.look = v.setup.look end
  end
  return v, dropped
end

local function serialize(v)
  local rows = {}
  for _, k in ipairs(Settings.VOLUME_KEYS) do rows[#rows + 1] = { k, v[k] } end
  rows[#rows + 1] = { "muted", v.muted and 1 or 0 }
  rows[#rows + 1] = { "music_in_race", v.music_in_race and 1 or 0 }
  rows[#rows + 1] = { "look", v.look }
  if v.setup then
    local s = v.setup
    rows[#rows + 1] = { "setup", "competition=" .. s.competition, "heats=" .. s.heats, "profile=" .. s.profile,
      "difficulty=" .. s.difficulty, "tiebreak=" .. (s.tieBreak and 1 or 0), "look=" .. s.look }
  end
  return rows
end

-- API ------------------------------------------------------------------------------------------------------

-- opts = { fs = <fs interface>, now = fn (optional), path = "settings.dat", backoff = 30 (tests) }
function Settings.new(opts)
  local s = setmetatable({}, Settings)
  s.store = Store.new({ fs = opts.fs, now = opts.now, path = opts.path or "settings.dat", kind = "settings",
    version = Settings.VERSION, parse = parse, serialize = serialize, backoff = opts.backoff, steps = opts.steps })
  s.v = newValues()
  s.notice = nil
  return s
end

-- Never throws. s.notice as for records ("corrupt_recovered" | "newer_version" | "unreadable" | nil).
function Settings:load()
  local data, info = self.store:load()
  self.v = data or newValues()
  self.notice, self.recovery, self.dropped = info.notice, info.recovery, info.dropped
  return self
end

function Settings:get(key)
  local x = self.v[key]
  if key == "setup" and x then return copySetup(x) end
  return x
end

-- Strict: a value outside its range is refused (false, field), never clamped.
function Settings:set(key, value)
  if key == "setup" then
    local s, bad = normaliseSetup(value)
    if not s then return false, "setup." .. tostring(bad) end
    self.v.setup = s
    self.v.look = s.look
    return true
  end
  local check = VALIDATE[key]
  if not check then return false, "unknown key" end
  if not check(value) then return false, key end
  self.v[key] = value
  if key == "look" and self.v.setup then self.v.setup.look = value end
  return true
end

-- Persist now (subject to the write backoff). Returns true when written.
function Settings:save()
  return self.store:save(self.v)
end

function Settings:flush()
  return self.store:flush()
end

function Settings:persistFailed()
  return self.store:failed()
end

return Settings
