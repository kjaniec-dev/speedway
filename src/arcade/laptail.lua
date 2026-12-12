-- The closing lap of a finished rider (G3 record correctness). Pure Lua 5.1, no LÖVE; never changes the heat or
-- its world.
--
-- A lap is timed from one crossing of the start line to the next (src/sim/laps.lua). The race ends where it
-- began, a few metres
-- BEFORE the line, so the line crossing that closes the last lap happens a moment after the rider has finished
-- (about 0.05 s).
-- Riders who finish early keep riding in the "finishing" phase and the simulation closes their last lap; the
-- LAST finisher ends
-- the heat on the very tick of the chequered flag, and the simulation stops, so that lap was never closed.
--
-- This module closes it with the simulation's own mechanisms, not with an estimate: it copies the rider state
-- at the end of the
-- heat (the track, rules, parameters and surface are read-only and shared), and steps the COPY with World.step,
-- feeding the rider
-- the controls the player really holds (resolved by Heat.resolveInput exactly as in the finishing phase) until
-- the line is crossed
-- and Laps.update closes the lap. A finished rider is a ghost, which collides with nobody, so the copy needs no
-- other rider.
-- The lap time is therefore the same tick count the unchanged simulation would have produced had the heat gone
-- on for those
-- ticks. A fall, a rider going out, or no crossing within `LIMIT` ticks means no lap (nothing is invented).
--
--   local tail = Tail.new(heat, obs, humans)   -- nil when no observed rider needs it; call once when the heat is done
--   tail:advance(ticks, actionOf)              -- actionOf(slot) -> { steer, throttle, slide }
--   tail:pending() -> bool ; tail:close()      -- close(): hand what was measured to the observer (once)
local Heat = require("src.sim.heat")
local World = require("src.sim.world")
local E = require("src.arcade.eligibility")

local Tail = {}
Tail.__index = Tail

Tail.LIMIT = 2 * World.HZ -- a rider who has not crossed the line within 2 s gets no closing lap

local NEUTRAL = { steer = 0, throttle = false, slide = false }

local SHARED_KEYS = { track = true, surface = true, params = true, rules = true }

local function clone(v, seen)
  if type(v) ~= "table" then return v end
  if seen[v] then return seen[v] end
  local c = {}
  seen[v] = c
  for k, x in pairs(v) do c[clone(k, seen)] = clone(x, seen) end
  local mt = getmetatable(v)
  if mt then setmetatable(c, mt) end
  return c
end

-- A copy of the dynamic part of the world; the read-only data is shared.
local function forkWorld(w)
  local f = {}
  local seen = {}
  for k, v in pairs(w) do
    if SHARED_KEYS[k] then f[k] = v else f[k] = clone(v, seen) end
  end
  f.events, f.pending, f.inStep = {}, {}, false
  return f
end

-- Does `slot` need its closing lap measured? Returns the rider index or nil.
local function needs(heat, obs, slot, ctx)
  local ok, _, i = E.check(heat, slot, obs, ctx)
  if not ok or obs.missed or obs.heat ~= heat then return nil end
  local st, hr, rr = obs.riders[slot], heat.riders[i], heat.world.riders[i]
  local n = heat.laps or 0
  if not st or not rr or not rr.laps or n < 1 then return nil end
  if not hr.finished or rr.out or rr.fall or st.dirty or not rr.laps.started then return nil end
  if rr.laps.lap ~= n - 1 or st.ok[n] ~= nil then return nil end -- exactly the closing lap is missing
  return i
end

function Tail.new(heat, obs, humans, ctx)
  if type(heat) ~= "table" or heat.phase ~= "done" or not heat.world or not obs then return nil end
  ctx = ctx or { humans = humans }
  local want = {}
  for _, slot in ipairs(obs.order or {}) do
    local i = needs(heat, obs, slot, ctx)
    if i then want[#want + 1] = { slot = slot, idx = i, state = "open" } end
  end
  if #want == 0 then return nil end
  return Tail.fork(heat, obs, want)
end

-- Copies the state of the riders in `want` ({ { slot, idx } ... }) NOW. Tail.new calls it for a finished heat;
-- the tests also use it in the middle of a running heat to compare the copy with the real, continuing simulation.
function Tail.fork(heat, obs, want)
  for _, q in ipairs(want) do q.state = "open" end
  local t = setmetatable({ heat = heat, obs = obs, want = want, ticks = 0, closed = false }, Tail)
  t.world = forkWorld(heat.world)

  -- what Heat.resolveInput reads of a heat: the finishing phase, the rules, the start tick, each rider's start state
  t.proxy = { phase = "finishing", rules = heat.rules, raceStartTick = heat.raceStartTick, world = t.world,
    riders = {} }
  local seen = {}
  for i, hr in ipairs(heat.riders) do t.proxy.riders[i] = clone(hr, seen) end
  return t
end

function Tail:pending()
  if self.closed then return false end
  for _, q in ipairs(self.want) do
    if q.state == "open" then return true end
  end
  return false
end

local function step1(self, actionOf)
  local w = self.world
  local inputs = {}
  for i = 1, #w.riders do inputs[i] = NEUTRAL end
  for _, q in ipairs(self.want) do
    if q.state == "open" then
      inputs[q.idx] = Heat.resolveInput(self.proxy, q.idx, actionOf(q.slot) or NEUTRAL)
    end
  end
  local events = World.step(w, inputs)
  self.ticks = self.ticks + 1
  local n = self.heat.laps
  for _, q in ipairs(self.want) do
    if q.state == "open" then
      local rr = w.riders[q.idx]
      local fell = rr.fall or rr.out
      for _, ev in ipairs(events or {}) do
        if ev.type == "fall" and ev.rider == q.idx then fell = true end
      end
      if fell then
        q.state = "void"
      elseif rr.laps.lap >= n and rr.laps.lapTimes[n] then
        q.state, q.lapTicks = "closed", rr.laps.lapTimes[n]
      elseif self.ticks >= Tail.LIMIT then
        q.state = "void"
      end
    end
  end
end

-- Steps the copy by `ticks` (an integer >= 0) or until every wanted rider is settled. Returns true when none is
-- pending.
function Tail:advance(ticks, actionOf)
  actionOf = actionOf or function() return NEUTRAL end
  for _ = 1, ticks do
    if not self:pending() then break end
    step1(self, actionOf)
  end
  return not self:pending()
end

-- Hands the measured laps to the observer (once). Riders still unsettled get nothing.
function Tail:close()
  if self.closed then return end
  self.closed = true
  for _, q in ipairs(self.want) do
    if q.state == "closed" then self.obs:addClosingLap(q.slot, self.heat.laps, q.lapTicks) end
  end
end

return Tail
