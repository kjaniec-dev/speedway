-- Which results may become records. Pure Lua 5.1, no LÖVE; reads a Heat, never changes it.
--
--   local obs = E.observer({ 1, 3 })          -- the human slots of this heat (list or set; nil = every human rider)
--   -- every simulation tick, after Heat.step / Session.step:
--   obs:onEvents(events, heat)                -- events = the list Session.step returned (nil = heat.world.events)
--   -- when heat.phase == "done":
--   E.heatRecord(heat, slot, obs, ctx)  -> nil | { kind = "heat", ms, colour, players }
--   E.lapRecords(heat, slot, obs, ctx)  -> list of { kind = "lap", ms, colour, players, lap }
--   E.collect(heat, obs, ctx)           -> flat list of the above for every observed slot ({ slot = ... })
--   E.check(heat, slot, obs, ctx)       -> ok, reason   (why a slot has no entries: debugging and tests)
--   ctx = { demo = bool, devUsed = bool, handedOver = { [slot] = true }, players = n, humans = { [slot] = true } }
--
-- Rules (docs/g3/RECORDS.md has the long version): a human rider in a real (not demo, not dev-tainted)
-- session; heat outcome "finished"; the rider not excluded and without any time penalty; no seat handed
-- over to the AI during the heat. Best heat: the rider finished, time = entry.rawTime (tape rise to the
-- line of the LAST start). Best lap: a lap of Laps.lapTimes (laps 1..heat.laps) during which the rider
-- had no fall, no repositioning and no referee decision against him, ridden after the last restart.
local World = require("src.sim.world")

local E = {}

local floor = math.floor

-- Observer ------------------------------------------------------------------------------------------------

local Observer = {}
Observer.__index = Observer

local function newState(idx, human)
  return { idx = idx, dirty = false, ok = {}, seenLap = 0, seenLapStart = nil, seenStarted = false, wasHuman = human }
end

local function resetLaps(st)
  st.dirty, st.ok, st.seenLap, st.seenLapStart, st.seenStarted = false, {}, 0, nil, false
end

function E.observer(slots)
  local obs = setmetatable({ riders = {}, order = {}, watchAll = (slots == nil), decisionsSeen = 0,
    lastTick = nil, missed = false, handedOver = false, heat = nil }, Observer)
  obs.wanted = {}
  for k, v in pairs(slots or {}) do
    if v == true then obs.wanted[k] = true elseif type(v) == "number" then obs.wanted[v] = true end
  end
  return obs
end

local function track(obs, slot, idx, human)
  if not obs.riders[slot] then
    obs.riders[slot] = newState(idx, human)
    obs.order[#obs.order + 1] = slot
    table.sort(obs.order)
  end
  return obs.riders[slot]
end

-- The closing lap of a rider whose heat ended before the line was crossed (src/arcade/laptail.lua measured it with the
-- simulation's own stepping). Only a lap that was clean up to the end of the heat can be added.
function Observer:addClosingLap(slot, lap, ticks)
  local st = self.riders[slot]
  if not st or st.dirty or st.ok[lap] ~= nil or type(ticks) ~= "number" or ticks <= 0 then return false end
  st.ok[lap] = true
  self.closing = self.closing or {}
  self.closing[slot] = { lap = lap, ticks = ticks }
  return true
end

function Observer:reset(heat)
  self.heat = heat
  self.closing = nil
  self.riders, self.order = {}, {}
  self.decisionsSeen, self.lastTick, self.missed, self.handedOver = 0, nil, false, false
end

-- Call once per simulation tick. Never throws: on a malformed heat it learns nothing and from then on
-- vouches for no lap (a heat time never depends on the observer).
function Observer:onEvents(events, heat)
  if type(heat) ~= "table" or type(heat.world) ~= "table" or type(heat.riders) ~= "table" then return end
  if not pcall(self.observe, self, events, heat) then self.missed = true end
end

function Observer:observe(events, heat)
  local w = heat.world
  if self.heat ~= heat then self:reset(heat) end

  -- an observer that missed ticks of the race cannot vouch for laps
  local tick = w.tick or 0
  if self.lastTick == nil then
    if heat.raceStartTick and tick - heat.raceStartTick > 1 then self.missed = true end
  elseif tick - self.lastTick > 1 and heat.phase ~= "done" then
    self.missed = true
  end
  self.lastTick = tick

  -- who is watched; hand-over = a watched rider that stops being human during the heat
  local byIndex = {}
  for i, hr in ipairs(heat.riders) do
    local slot = hr.slot or i
    if self.wanted[slot] or (self.watchAll and hr.human) or self.riders[slot] then
      local st = self.riders[slot] or track(self, slot, i, hr.human)
      st.idx = i
      if st.wasHuman and not hr.human then self.handedOver = true end
      st.wasHuman = hr.human
      byIndex[i] = st
    end
  end

  -- decisions: anything decided against a watched rider taints his current lap; a restart discards
  -- everything ridden before it
  local decisions = heat.decisions or {}
  for n = self.decisionsSeen + 1, #decisions do
    local d = decisions[n]
    if d.code == "RESTART" then
      for _, st in pairs(self.riders) do resetLaps(st) end
    elseif d.rider and byIndex[d.rider] then
      byIndex[d.rider].dirty = true
    end
  end
  self.decisionsSeen = #decisions

  -- falls: the event, and (for a missed event) the fallen state itself
  if type(events) ~= "table" then events = w.events end
  for _, ev in ipairs(type(events) == "table" and events or {}) do
    if ev.type == "fall" and byIndex[ev.rider] then byIndex[ev.rider].dirty = true end
  end

  for i, st in pairs(byIndex) do
    local rr = w.riders[i]
    if rr then
      if rr.fall then st.dirty = true end
      local lp = rr.laps
      if lp then
        if lp.lap < st.seenLap then st.seenLap = 0 end -- the Laps object was replaced (restart)
        if lp.lapStart ~= st.seenLapStart or lp.started ~= st.seenStarted then
          -- the start/finish line was crossed since the last tick
          if lp.lap > st.seenLap then
            for k = st.seenLap + 1, lp.lap do st.ok[k] = not st.dirty end
            st.seenLap = lp.lap
            st.dirty = rr.fall ~= nil
          elseif st.seenStarted then
            st.dirty = rr.fall ~= nil -- a crossing that gave no lap (wrong way): that lap is void
          end -- the very first crossing starts timing: whatever happened before it counts for lap 1
          st.seenLapStart, st.seenStarted = lp.lapStart, lp.started
        end
      end
    end
  end
end

-- Eligibility -----------------------------------------------------------------------------------------------

local function anyTrue(t)
  if type(t) ~= "table" then return false end
  for _, v in pairs(t) do if v then return true end end
  return false
end

local function riderIndex(heat, slot)
  for i, hr in ipairs(heat.riders) do
    if (hr.slot or i) == slot then return i, hr end
  end
end

-- ok, reason | ok, nil, riderIndex, entry
function E.check(heat, slot, obs, ctx)
  ctx = ctx or {}
  if ctx.demo then return false, "demo" end
  if ctx.devUsed then return false, "dev" end
  if anyTrue(ctx.handedOver) or (obs and obs.handedOver) then return false, "handed_over" end
  if type(heat) ~= "table" or not heat.result or heat.phase ~= "done" or not heat.riders then
    return false, "not_finished"
  end
  local i, hr = riderIndex(heat, slot)
  if not i then return false, "no_such_slot" end
  if not hr.human then return false, "not_human" end
  if ctx.humans ~= nil and not ctx.humans[slot] then return false, "not_human" end
  local res = heat.result
  if res.outcome == "void" then return false, "void" end
  if res.outcome ~= "finished" then return false, "classified" end
  local entry
  for _, e in ipairs(res.entries or {}) do
    if e.slot == slot then entry = e end
  end
  if not entry then return false, "no_entry" end
  if entry.excluded or hr.excluded then return false, "excluded" end
  if (entry.penalty or 0) > 0 or (hr.penalty or 0) > 0 then return false, "penalty" end
  return true, nil, i, entry
end

local function playersFor(heat, ctx)
  local n = ctx and ctx.players
  if type(n) == "number" and n == floor(n) and n >= 1 and n <= 4 then return n end
  local c = 0
  if ctx and type(ctx.humans) == "table" then
    for _, v in pairs(ctx.humans) do if v then c = c + 1 end end
  else
    for _, hr in ipairs(heat.riders) do if hr.human then c = c + 1 end end
  end
  return math.max(1, math.min(4, c))
end

-- Best heat time candidate for `slot`, or nil.
function E.heatRecord(heat, slot, obs, ctx)
  local ok, _, _, entry = E.check(heat, slot, obs, ctx)
  if not ok then return nil end
  if not entry.finished or type(entry.rawTime) ~= "number" or entry.rawTime ~= entry.rawTime then return nil end
  return { kind = "heat", ms = floor(entry.rawTime * 1000 + 0.5), colour = entry.color,
    players = playersFor(heat, ctx) }
end

-- Clean laps of `slot` (lap numbers 1..heat.laps), possibly empty.
function E.lapRecords(heat, slot, obs, ctx)
  local out = {}
  local ok, _, i = E.check(heat, slot, obs, ctx)
  if not ok or not obs or obs.missed or obs.heat ~= heat then return out end
  local st = obs.riders[slot]
  local rr = heat.world.riders[i]
  if not st or not rr or not rr.laps then return out end
  local times = rr.laps.lapTimes
  local colour = heat.riders[i].color
  local players = playersFor(heat, ctx)
  local closing = obs.closing and obs.closing[slot]
  for k = 1, heat.laps or 0 do
    local ticks = times[k]
    if ticks == nil and closing and closing.lap == k then ticks = closing.ticks end
    if ticks and st.ok[k] then
      out[#out + 1] = { kind = "lap", ms = floor(ticks * 1000 / World.HZ + 0.5), colour = colour,
        players = players, lap = k }
    end
  end
  return out
end

-- Everything a finished heat may record, for all observed slots: list of { slot, kind, ms, colour, players }.
function E.collect(heat, obs, ctx)
  local out = {}
  for _, slot in ipairs(obs and obs.order or {}) do
    local h = E.heatRecord(heat, slot, obs, ctx)
    if h then
      h.slot = slot
      out[#out + 1] = h
    end
    for _, l in ipairs(E.lapRecords(heat, slot, obs, ctx)) do
      l.slot = slot
      out[#out + 1] = l
    end
  end
  return out
end

return E
