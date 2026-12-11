-- Cues: turns REAL simulation state and events into audio cue commands (docs/G3-PLAN.md section 5.3). Nothing here
-- has a timer of its own for a game event: the start lamp, tape release and horn follow heat.phase / tape.state /
-- flag; launches follow the clutch edge; impacts, falls and recoveries follow world events; referee sounds follow
-- heat.decisions; the bell follows the same predicate as the HUD banner; finishes follow the riders' own flag.
-- Pure Lua 5.1, no LÖVE, own seeded generator for the small pitch variations.
--
--   local c = Cues.new{ rng = <DSP-style generator with :noise()/:next()> }
--   local out = c:update(dt, snap, events)      -- snap from observe.lua
--   out.n, out.shots[1..n] = { cue, gain, pitch, pan, prioBoost }      one-shots to trigger now
--   out.layers[i] = { slide, slideP, gravel, gravelP, scrape, scrapeP, pan, human }     loop layer targets
--   c:reset()                                   a new heat or an abandoned session: forget all edges
local Cues = {}
Cues.__index = Cues

local max, min, abs = math.max, math.min, math.abs

local function clamp(x, a, b) if x < a then return a elseif x > b then return b end return x end

-- Own bike +3 dB, AI -3 dB in a one-human game; equal otherwise (no human, or several).
local DB3 = 10 ^ (3 / 20)
function Cues.riderGain(snap, r)
  local humans = 0
  for i = 1, snap.nRiders do if snap.riders[i].human then humans = humans + 1 end end
  if humans ~= 1 then return 1 end
  return r.human and DB3 or 1 / DB3
end

function Cues.new(opts)
  local self = setmetatable({
    rng = opts.rng, t = 0,
    heat = nil, startNo = nil,
    out = { n = 0, shots = {}, layers = {} },
    rl = {},
  }, Cues)
  for i = 1, 32 do self.out.shots[i] = { cue = "", gain = 1, pitch = 1, pan = 0, prioBoost = 0 } end
  for i = 1, 4 do
    self.out.layers[i] = { slide = 0, slideP = 1, gravel = 0, gravelP = 1, scrape = 0, scrapeP = 1, pan = 0,
      human = false }
    self.rl[i] = { slide = 0, gravel = 0, scrape = 0, roostT = -9, fenceT = -9, prevClutch = nil, prevRevs = 0,
      prevFinished = false }
  end
  self.pairT = {}
  return self
end

function Cues:reset()
  self.heat, self.startNo = nil, nil
  self.prevPhase, self.prevTape, self.prevFlag = nil, nil, nil
  self.seenDecisions, self.lastLapRung, self.chequeredRung = 0, false, false
  for i = 1, 4 do
    local r = self.rl[i]
    r.slide, r.gravel, r.scrape = 0, 0, 0
    r.prevClutch, r.prevRevs, r.prevFinished = nil, 0, false
    r.roostT, r.fenceT = -9, -9
  end
  for k in pairs(self.pairT) do self.pairT[k] = nil end
end

local function shot(self, cue, gain, pitch, pan, boost)
  local out = self.out
  if out.n >= #out.shots then return end
  out.n = out.n + 1
  local s = out.shots[out.n]
  s.cue, s.gain, s.pitch, s.pan, s.prioBoost = cue, gain, pitch or 1, pan or 0, boost or 0
end

local function follow(cur, target, dt, att, rel)
  return cur + (target - cur) * min(1, dt / (target > cur and att or rel))
end

local function vary(self, amount) return 1 + self.rng:noise() * amount end

-- pan of a world position (same mapping as observe.lua)
local function panOf(snap, x)
  local b = snap.heat and snap.heat.track and snap.heat.track.bounds
  if not b then return 0 end
  local cx, hx = (b.minX + b.maxX) / 2, max(1, (b.maxX - b.minX) / 2)
  return clamp((x - cx) / hx, -1, 1) * 0.8
end

function Cues:update(dt, snap, events)
  local out = self.out
  out.n = 0
  self.t = self.t + dt
  local t = self.t
  if not snap.valid then
    -- no heat on screen: layers decay to silence, edges are forgotten
    if self.heat then self:reset() end
    for i = 1, 4 do
      local L, r = out.layers[i], self.rl[i]
      r.slide, r.gravel, r.scrape = 0, 0, 0
      L.slide, L.gravel, L.scrape = 0, 0, 0
    end
    return out
  end

  local heat = snap.heat
  local first = false
  if heat ~= self.heat or snap.startNo ~= self.startNo then
    -- a new heat (or a restart of this one): edges start from the current state, nothing fires on first sight
    local keepDecisions = heat == self.heat
    local seen = self.seenDecisions
    self:reset()
    self.heat, self.startNo = heat, snap.startNo
    self.seenDecisions = keepDecisions and seen or snap.nDecisions
    first = true
  end

  -- start procedure -----------------------------------------------------------------------------------------------
  local phase, tape, flag = snap.phase, snap.tapeState, snap.flag
  if not first then
    if phase == "ready" and self.prevPhase ~= "ready" then shot(self, "start_lamp", 1, 1, 0) end
    if tape == "rising" and self.prevTape ~= "rising" then shot(self, "start_tape_release", 1, 1, 0) end
    if flag == "green" and self.prevFlag ~= "green" then shot(self, "start_horn", 0.85, 1, 0) end
    if phase == "stopped" and self.prevPhase ~= "stopped" then shot(self, "red_flag", 1, 1, 0) end
    if flag == "chequered" and self.prevFlag ~= "chequered" and (phase == "finishing" or phase == "racing") then
      shot(self, "chequered", 1, 1, 0)
    end
  end
  self.prevPhase, self.prevTape, self.prevFlag = phase, tape, flag

  -- referee decisions --------------------------------------------------------------------------------------------
  local decs = snap.decisions
  for k = self.seenDecisions + 1, snap.nDecisions do
    local d = decs[k]
    local e = d.effect or {}
    if d.code == "RESTART" then shot(self, "restart_horn", 1, 1, 0)
    elseif e.exclude or d.code == "EXCLUDED" then shot(self, "excluded", 1, 1, 0)
    elseif (e.penalty and e.penalty > 0) or d.code == "TIME_PENALTY" then shot(self, "penalty", 1, 1, 0)
    elseif e.warn or d.code == "WARNING" then shot(self, "warning", 1, 1, 0) end
  end
  self.seenDecisions = snap.nDecisions

  -- last lap bell, finishes -------------------------------------------------------------------------------------
  if snap.lastLap and not self.lastLapRung then
    self.lastLapRung = true
    if not first then shot(self, "bell_lastlap", 0.9, 1, 0) end
  end

  -- per rider ----------------------------------------------------------------------------------------------------
  local racing = phase == "racing" or phase == "finishing"
  for i = 1, snap.nRiders do
    local r, st, L = snap.riders[i], self.rl[i], out.layers[i]
    local rule = Cues.riderGain(snap, r)
    local boost = r.human and 1 or 0
    -- launch: the clutch was held and is now released
    if st.prevClutch and not r.clutch and racing and not r.fallen then
      local g = (0.50 + 0.50 * clamp(st.prevRevs, 0, 1)) * min(rule, 1.25)
      shot(self, "launch_bark", g, vary(self, 0.03), r.pan, boost)
    end
    st.prevClutch, st.prevRevs = r.clutch, r.revs
    -- finish
    if r.finished and not st.prevFinished and racing then shot(self, "finish_pass", 0.85, 1, r.pan, boost) end
    st.prevFinished = r.finished
    -- fence rub / hit
    if r.impact and r.impact > 2.0 and t - st.fenceT > 0.30 and not r.out then
      st.fenceT = t
      shot(self, "fence_hit", clamp(0.30 + r.impact / 12, 0.3, 1), vary(self, 0.05), r.pan, boost)
    end
    -- layers
    local sp = r.speed or 0
    local active = racing and not r.out
    local slideT, gravelT, scrapeT = 0, 0, 0
    if active and not r.fallen then
      if r.sliding then slideT = clamp(0.25 + abs(r.beta or 0) * 0.9, 0.25, 1) * clamp(sp / 5, 0, 1) end
      local slip = clamp(max(abs(r.alphaR or 0) / 0.3, (r.spin and r.throttle > 0.6) and 0.6 or 0), 0, 1)
      local surf = clamp((r.loose or 0) * 1.3 + (r.onGrass and 0.7 or 0), 0, 1)
      gravelT = surf * clamp(sp / 8, 0, 1) * (0.30 + 0.70 * slip) * 0.9
      -- roost: a burst of flung dirt under wheelspin at low speed
      if r.spin and r.throttle > 0.8 and sp < 7 and (r.loose or 0) > 0.05 and t - st.roostT > 0.6 and sp > 0.5 then
        st.roostT = t
        shot(self, "roost", 0.5 * clamp(1 - sp / 9, 0.3, 1), vary(self, 0.08), r.pan, 0)
      end
    elseif active and r.fallen and sp > 1.2 then
      scrapeT = clamp(sp / 9, 0.2, 1)
    end
    -- smoothing: quick attack, slower release (state per rider; the layer voices follow these values directly)
    st.slide = follow(st.slide, slideT, dt, 0.05, 0.18)
    st.gravel = follow(st.gravel, gravelT, dt, 0.12, 0.25)
    st.scrape = follow(st.scrape, scrapeT, dt, 0.04, 0.12)
    L.slide, L.slideP = st.slide * min(rule, 1.2), 0.80 + 0.50 * clamp(sp / 16, 0, 1)
    L.gravel, L.gravelP = st.gravel * min(rule, 1.2), 0.85 + 0.35 * clamp(sp / 16, 0, 1)
    L.scrape, L.scrapeP = st.scrape, 0.75 + clamp(sp / 20, 0, 0.4)
    L.pan, L.human = r.pan, r.human
  end

  -- world events ---------------------------------------------------------------------------------------------------
  if events then
    for k = 1, #events do
      local ev = events[k]
      local kind = ev.type or ev.kind
      if kind == "contact" then
        local closing = ev.closing or 0
        if closing >= 1.0 then
          local key = (ev.a or 0) * 8 + (ev.b or 0)
          if t - (self.pairT[key] or -9) > 0.25 then
            self.pairT[key] = t
            local heavy = closing >= 4.0
            shot(self, heavy and "impact_heavy" or "impact_light", clamp(0.30 + closing / 10, 0.3, 1), vary(self, 0.06),
              panOf(snap, ev.x or 0), 0)
          end
        end
      elseif kind == "fall" then
        local r = snap.riders[ev.rider]
        local pan = r and r.pan or 0
        local boost = (r and r.human) and 1 or 0
        shot(self, ev.serious and "crash_heavy" or "crash_light", ev.serious and 1 or 0.85, vary(self, 0.04), pan,
          boost)
        shot(self, "stall", 0.55, vary(self, 0.05), pan, 0)
      elseif kind == "recover" then
        local r = snap.riders[ev.rider]
        local pan = r and r.pan or 0
        shot(self, "recover", 0.6, 1, pan, 0)
        shot(self, "restart_bark", 0.85, vary(self, 0.03), pan, (r and r.human) and 1 or 0)
      end
    end
  end
  return out
end

return Cues
