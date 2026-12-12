-- Crowd layer logic (plan 5.3): pure Lua 5.1, no LÖVE, no use of the global random generator. Turns the race state
-- into a small list of
-- playback commands for the mixer; it never touches a sound itself.
--
--   local crowd = Crowd.new{ seed = 7 }
--   local cmds = crowd:update(dt, state)         -- once per rendered frame
--
-- state (all fields optional; unknown fields are ignored):
--   mode       "silent" | "attract" | "menu" | "race" | "result" | "podium"   (Audio ctx.mode)
--   demo       true in the attract demo race (beds at demo level, no reactions)
--   phase      heat.phase: "grid" | "ready" | "tape" | "racing" | "finishing" | "stopped" | "done"
--   tapeState  heat.tape.state: "down" | "rising" | "up"
--   flag       heat.flag: "red" | "green" | "none" | "yellow" | "chequered"
--   lastLap    true while the leader is on the last lap (same predicate as the HUD banner)
--   paused     true while the race is paused: everything fades out, no reactions
--   events     list of this frame's happenings, each a string, a table { kind = <string>, serious = bool,
--              first = bool } or a raw world event ({ type = "fall", serious = bool, ... } / { type = "recover" };
--              other types are ignored):
--                "crash" / "fall"   a rider went down                 -> gasp (serious: louder)
--                "lead_change"      the race leader changed           -> cheer
--                "finish"           a rider crossed the line          -> roar (first = true: the winner, louder)
--                "recover"          a fallen rider is back up         -> small cheer
--              (start release, last lap, chequered and red flag are detected from phase / tapeState / flag / lastLap.)
--
-- commands (a new list per call, at most MAX_COMMANDS entries, in order):
--   { cue = "crowd_bed_a", gain = 0..1, pitch = 0.5..2, loop = true }   start or re-level a looping layer
--   { cue = "crowd_bed_a", stop = true }                                stop a looping layer
--   { cue = "crowd_cheer_2", gain = 0..1, pitch = 0.5..2 }              one-shot (variant already chosen, round-robin)
-- Loop commands are idempotent: the mixer treats "loop = true" for a cue that is already playing as a level change.
local Crowd = {}
Crowd.__index = Crowd

Crowd.MAX_COMMANDS = 8
Crowd.VARIANTS = { gasp = 3, cheer = 3, roar = 3 }
Crowd.COOLDOWN = { gasp = 2.5, cheer = 4.0, roar = 2.5, swell = 20, minorCheer = 6.0 }
Crowd.GLOBAL_GAP = 0.5 -- seconds between any two reactions (finish roars are exempt)

local BED_BASE = { grid = 0.32, ready = 0.36, tape = 0.36, racing = 0.55, finishing = 0.6, stopped = 0.3, done = 0.4 }
local LAST_LAP_BOOST = 0.15
local APPLAUSE_LEVEL = 0.8
local MIN_EMIT_GAP = 0.1
local EPS_GAIN, EPS_PITCH = 0.02, 0.004

-- Small seeded generator (Park-Miller), independent of the simulation and of the global generator.
local function newRng(seed)
  local s = (math.floor(math.abs(seed or 1)) % 2147483646) + 1
  local r = { s = s }
  function r.next()
    r.s = (r.s * 16807) % 2147483647
    return r.s / 2147483647
  end
  for _ = 1, 4 do r.next() end
  return r
end

local function clamp(v, lo, hi)
  if v < lo then return lo elseif v > hi then return hi end
  return v
end

local function approach(cur, target, up, down, dt)
  if target > cur then return math.min(target, cur + up * dt) end
  return math.max(target, cur - down * dt)
end

function Crowd.new(opts)
  opts = opts or {}
  local self = setmetatable({}, Crowd)
  self.rng = newRng(opts.seed or 1)
  self.t = 0
  self.mode = "silent"
  self.phase, self.phaseT = nil, 0
  self.prev = { tape = nil, flag = nil, lastLap = false, mode = nil, phase = nil }
  self.cool = { gasp = 0, cheer = 0, roar = 0, swell = 0, minorCheer = 0 }
  self.gap = 0
  self.rr = {}
  for _, kind in ipairs({ "gasp", "cheer", "roar" }) do -- a random first variant per kind
    self.rr[kind] = self.rng.next() * Crowd.VARIANTS[kind]
  end
  -- looping layers: gain (current, smoothed), emitted level, playing flag
  self.layer = {}
  for _, name in ipairs({ "crowd_bed_a", "crowd_bed_b", "crowd_tension", "crowd_applause" }) do
    self.layer[name] = { gain = 0, pitch = 1, eGain = -1, ePitch = -1, playing = false, last = -10 }
  end
  self.phA, self.phB = self.rng.next() * 6.283, self.rng.next() * 6.283
  self.reactions = 0
  return self
end

local function nextVariant(self, kind)
  local n = Crowd.VARIANTS[kind]
  local i = math.floor(self.rr[kind]) % n + 1
  self.rr[kind] = i % n -- the next call starts from the following variant (0-based internally)
  return kind, i
end

local function normaliseEvent(e)
  if type(e) == "string" then return e, false, false end
  if type(e) == "table" then return e.kind or e.type or e[1], e.serious == true, e.first == true end
  return nil
end

-- queue a one-shot into `out`; returns true when queued
local function reaction(self, out, kind, base, cooldownKey, exempt)
  cooldownKey = cooldownKey or kind
  if self.cool[cooldownKey] > 0 then return false end
  if not exempt and self.gap > 0 then return false end
  if #out >= Crowd.MAX_COMMANDS then return false end
  local k, i = nextVariant(self, kind)
  local gain = clamp(base * (0.9 + 0.2 * self.rng.next()), 0, 1)
  local pitch = 0.96 + 0.08 * self.rng.next()
  out[#out + 1] = { cue = "crowd_" .. k .. "_" .. i, gain = gain, pitch = pitch }
  self.cool[cooldownKey] = Crowd.COOLDOWN[cooldownKey]
  self.gap = Crowd.GLOBAL_GAP
  self.reactions = self.reactions + 1
  return true
end

local function swell(self, out)
  if self.cool.swell > 0 or #out >= Crowd.MAX_COMMANDS then return end
  out[#out + 1] = { cue = "crowd_swell", gain = clamp(0.8 + 0.1 * self.rng.next(), 0, 1), pitch = 1 }
  self.cool.swell = Crowd.COOLDOWN.swell
  self.gap = Crowd.GLOBAL_GAP
  self.reactions = self.reactions + 1
end

-- Emit start / level / stop commands for one looping layer when its smoothed value moved enough.
local function emitLayer(self, out, name, target, up, down, dt, pitchTarget)
  local L = self.layer[name]
  L.gain = approach(L.gain, target, up, down, dt)
  L.pitch = pitchTarget or L.pitch
  if #out >= Crowd.MAX_COMMANDS then return end
  if L.gain <= 0.004 and target <= 0 then
    if L.playing then
      out[#out + 1] = { cue = name, stop = true }
      L.playing, L.eGain = false, -1
    end
    L.gain = 0
    return
  end
  if L.gain <= 0.004 then return end
  local due = self.t - L.last >= MIN_EMIT_GAP
  if not L.playing then
    out[#out + 1] = { cue = name, gain = clamp(L.gain, 0, 1), pitch = L.pitch, loop = true }
    L.playing, L.eGain, L.ePitch, L.last = true, L.gain, L.pitch, self.t
  elseif due and (math.abs(L.gain - L.eGain) > EPS_GAIN or math.abs(L.pitch - L.ePitch) > EPS_PITCH) then
    out[#out + 1] = { cue = name, gain = clamp(L.gain, 0, 1), pitch = L.pitch, loop = true }
    L.eGain, L.ePitch, L.last = L.gain, L.pitch, self.t
  end
end

-- Stop everything that is playing (state changes, abandon). Returns the stop commands.
function Crowd:stopAll()
  local out = {}
  for name, L in pairs(self.layer) do
    if L.playing then out[#out + 1] = { cue = name, stop = true } end
    L.playing, L.gain, L.eGain = false, 0, -1
  end
  table.sort(out, function(a, b) return a.cue < b.cue end)
  return out
end

function Crowd:update(dt, state)
  state = state or {}
  dt = clamp(dt or 0, 0, 0.25)
  self.t = self.t + dt
  for k, v in pairs(self.cool) do if v > 0 then self.cool[k] = math.max(0, v - dt) end end
  if self.gap > 0 then self.gap = math.max(0, self.gap - dt) end

  local mode, prev = state.mode or "silent", self.prev
  local phase = state.phase
  if mode ~= "race" then phase = nil end
  if phase ~= prev.phase then self.phaseT = 0 else self.phaseT = self.phaseT + dt end
  local out = {}
  local paused = state.paused == true

  -- targets ---------------------------------------------------------------------------------------------------
  local bed, tension, applause, tensionPitch = 0, 0, 0, 1
  if not paused then
    if mode == "race" then
      bed = BED_BASE[phase or "grid"] or 0.4
      if state.lastLap and (phase == "racing" or phase == "finishing") then bed = bed + LAST_LAP_BOOST end
      if phase == "ready" then
        tension = clamp(self.phaseT / 4, 0, 1) * 0.55
        tensionPitch = 0.92 + 0.08 * clamp(self.phaseT / 4, 0, 1)
      elseif phase == "tape" then
        tension = 0.55 + 0.45 * clamp(self.phaseT / 4, 0, 1)
        tensionPitch = 1.0 + 0.15 * clamp(self.phaseT / 4, 0, 1)
      end
      if state.demo then bed = bed * 0.6; tension = 0 end
    elseif mode == "attract" and state.demo then
      bed = 0.3
    elseif mode == "result" then
      bed = 0.25
    elseif mode == "podium" then
      bed, applause = 0.25, APPLAUSE_LEVEL
    end
  end

  -- edge detections and reactions -----------------------------------------------------------------------------------
  local racing = mode == "race" and not paused and not state.demo
  if racing then
    local tapeNow = state.tapeState
    local released = (prev.tape == "down" and tapeNow == "rising") or (prev.phase == "tape" and phase == "racing")
    if released then reaction(self, out, "roar", 0.55, "roar", true) end
    if state.lastLap and not prev.lastLap and (phase == "racing" or phase == "finishing") then swell(self, out) end
    if state.flag == "chequered" and prev.flag ~= "chequered" then
      reaction(self, out, "roar", 0.9, "roar", true)
    end
    local live = phase == "racing" or phase == "finishing" or phase == "stopped"
    if state.flag == "red" and prev.flag ~= "red" and live then
      reaction(self, out, "gasp", 0.7)
    end
    local events = state.events
    if events then
      for i = 1, math.min(#events, 8) do
        local kind, serious, first = normaliseEvent(events[i])
        if kind == "crash" or kind == "fall" then
          reaction(self, out, "gasp", serious and 1.0 or 0.75)
        elseif kind == "lead_change" then
          reaction(self, out, "cheer", 0.7)
        elseif kind == "finish" then
          reaction(self, out, "roar", first and 1.0 or 0.75, "roar", first)
        elseif kind == "recover" then
          reaction(self, out, "cheer", 0.35, "minorCheer")
        end
      end
    end
  end
  if mode == "podium" and prev.mode ~= "podium" then
    self.cool.roar = 0
    reaction(self, out, "roar", 0.9, "roar", true)
  end

  -- layers ------------------------------------------------------------------------------------------------------
  -- two beds with different loop lengths, slowly wandering levels and slightly different pitch: they never line up
  local wa = 0.88 + 0.12 * math.sin(self.t * 6.283 / 13.7 + self.phA)
  local wb = 0.88 + 0.12 * math.sin(self.t * 6.283 / 19.3 + self.phB)
  local pa = 0.985 + 0.01 * math.sin(self.t * 6.283 / 41 + self.phB)
  local pb = 1.012 + 0.01 * math.sin(self.t * 6.283 / 53 + self.phA)
  emitLayer(self, out, "crowd_bed_a", bed * wa, 0.5, 0.8, dt, pa)
  emitLayer(self, out, "crowd_bed_b", bed * wb, 0.5, 0.8, dt, pb)
  emitLayer(self, out, "crowd_tension", tension, 1.5, 2.8, dt, tensionPitch)
  emitLayer(self, out, "crowd_applause", applause, 1.4, 1.2, dt, 1)

  prev.tape, prev.flag, prev.lastLap = state.tapeState, state.flag, state.lastLap == true
  prev.mode, prev.phase = mode, phase
  self.mode = mode
  return out
end

return Crowd
