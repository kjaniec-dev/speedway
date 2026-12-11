-- Mixer: five buses (master, engines, effects, crowd, music), mute, window-focus fade, pause fade for the engines,
-- music ducking and the level budget. Pure Lua 5.1, no LÖVE. It computes linear gains; voices.lua multiplies a
-- source's own gain by busGain(bus), and the backend's master volume carries masterGain().
--
-- User volumes are 0..10 steps; the taper is (step / 10)^2 (perceptual-ish: step 5 is -12 dB, step 8 is -4 dB).
-- Level budget (docs/G3-PLAN.md section 5.2, all measured at volume 10 on the bus, content normalised by the
-- baker): engines peak at most -9 dBFS with four bikes at full load, effects -6, crowd -18, music -12 in menus and
-- -20 in a race; NOMINAL holds the per-bus factors that realise it (see docs/g3/AUDIO.md for the measurement).
local Mix = {}
Mix.__index = Mix

local floor, max, min = math.floor, math.max, math.min

Mix.BUSES = { "engines", "effects", "crowd", "music" }

Mix.DEFAULTS = { master = 8, engines = 8, effects = 8, crowd = 6, music = 6, muted = false, music_in_race = false }

-- Per-bus factors applied on top of the user volume (set from the measured budget).
Mix.NOMINAL = { engines = 0.50, effects = 0.55, crowd = 0.40, music = 0.45 }
Mix.MUSIC_RACE = 0.40 -- music is this much quieter during a race (-8 dB) when music_in_race is on

local function taper(step)
  step = max(0, min(10, step or 0))
  local x = step / 10
  return x * x
end
Mix.taper = taper

local function ramp(cur, target, dt, time)
  if time <= 0 then return target end
  local d = dt / time
  if cur < target then return min(target, cur + d) end
  return max(target, cur - d)
end

-- Accepts several shapes of settings: { master=.. } or { volume_master=.. } or an object with :get(key).
function Mix.normaliseSettings(s)
  local out = {}
  for k, v in pairs(Mix.DEFAULTS) do out[k] = v end
  if not s then return out end
  local function read(key)
    if type(s.get) == "function" then
      local ok, v = pcall(s.get, s, key)
      if ok then return v end
      return nil
    end
    return s[key]
  end
  for _, b in ipairs({ "master", "engines", "effects", "crowd", "music" }) do
    local v = read("volume_" .. b)
    if v == nil and type(s.get) ~= "function" then v = s[b] end
    if type(v) == "number" then out[b] = max(0, min(10, v)) end
  end
  local m = read("muted")
  if m == nil and type(s.get) ~= "function" then m = s.muted end
  if type(m) == "boolean" then out.muted = m end
  local mr = read("music_in_race")
  if mr == nil and type(s.get) ~= "function" then mr = s.music_in_race end
  if type(mr) == "boolean" then out.music_in_race = mr end
  return out
end

function Mix.new(opts)
  opts = opts or {}
  local m = setmetatable({
    config = opts.config or {},
    vol = Mix.normaliseSettings(opts.settings),
    focusMul = 1, focusTarget = 1,
    pauseMul = 1, pauseTarget = 1,
    duckMul = 1, duckTarget = 1, duckHold = 0,
    masterCur = nil,
    mode = "silent", demo = false,
  }, Mix)
  m.masterCur = m:masterTarget()
  local self = m
  m.busGain = function(bus) return self:bus(bus) end
  return m
end

function Mix:setVolumes(t)
  if type(t) ~= "table" then return end
  for _, b in ipairs({ "master", "engines", "effects", "crowd", "music" }) do
    if type(t[b]) == "number" then self.vol[b] = max(0, min(10, t[b])) end
  end
  if type(t.muted) == "boolean" then self.vol.muted = t.muted end
  if type(t.music_in_race) == "boolean" then self.vol.music_in_race = t.music_in_race end
end

function Mix:masterTarget()
  if self.vol.muted then return 0 end
  local g = taper(self.vol.master) * self.focusMul
  if self.mode == "attract" or self.demo then g = g * (self.config.attract_volume or 0.5) end
  return g
end

-- Linear gain of the master (what backend.master receives).
function Mix:master() return self.masterCur end

function Mix:bus(bus)
  if self.vol.muted then return 0 end
  local g = Mix.NOMINAL[bus] or 1
  g = g * taper(self.vol[bus] or 0)
  if bus == "engines" then g = g * self.pauseMul end
  if bus == "music" then
    g = g * self.duckMul
    if self.mode == "race" then g = g * Mix.MUSIC_RACE end
  end
  return g
end

-- Ask for music ducking (dB negative) for `hold` seconds; the deepest request wins.
function Mix:duck(db, hold)
  local g = 10 ^ ((db or -6) / 20)
  if g < self.duckTarget or self.duckHold <= 0 then self.duckTarget = g end
  self.duckHold = max(self.duckHold, hold or 1.5)
end

function Mix:setFocus(has) self.focusTarget = has and 1 or 0 end

-- ctx: { mode, demo, paused }
function Mix:update(dt, ctx)
  ctx = ctx or {}
  self.mode = ctx.mode or "silent"
  self.demo = ctx.demo and true or false
  self.pauseTarget = ctx.paused and 0 or 1
  self.focusMul = ramp(self.focusMul, self.focusTarget, dt, 0.25)
  self.pauseMul = ramp(self.pauseMul, self.pauseTarget, dt, 0.25)
  if self.duckHold > 0 then
    self.duckHold = self.duckHold - dt
    self.duckMul = ramp(self.duckMul, self.duckTarget, dt, 0.06)
    if self.duckHold <= 0 then self.duckTarget = 1 end
  else
    self.duckMul = ramp(self.duckMul, 1, dt, 0.60)
  end
  -- master follows its target with a short ramp (no zipper noise, no clicks when a slider moves or mute toggles)
  self.masterCur = ramp(self.masterCur, self:masterTarget(), dt, 0.12)
end

return Mix
