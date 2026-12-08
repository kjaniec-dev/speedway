-- One heat (race): grid -> ready -> random delay -> tape rises -> racing -> finish ->
-- result, with stoppages and restarts. Owns the World (physics) and the Referee's
-- bookkeeping; deterministic for the same seed and inputs. Pure Lua 5.1.
--
-- Button B is context dependent here (input resolution in resolveInput):
--   before the tape rises : clutch (hold B + A to rev; legal, the bike does not move)
--   racing                : slide / weight shift, but only after the clutch has been
--                           released and the launch lockout has passed
--
-- Records that survive restarts of the same heat (warnings, penalties, exclusions, false
-- starts) live in heat.riders[i]; positions and bikes are rebuilt on every (re)start.
local Track = require("src.sim.track")
local World = require("src.sim.world")
local Referee = require("src.sim.referee")
local Rules = require("src.sim.rules")
local rng = require("src.core.rng")

local floor, max = math.floor, math.max
local HZ = World.HZ

local Heat = {}

local NEUTRAL = { steer = 0, throttle = false, slide = false }

local function ticks(sec) return floor(sec * HZ + 0.5) end

-- opts = { track | trackDef, params, rules, seed,
--          riders = { { id, color, slot, gate (1..4), human, name }, ... } }
function Heat.new(opts)
  local track = opts.track or Track.build(opts.trackDef)
  local rules = opts.rules or Rules.build(nil)
  local wr = {}
  for i, r in ipairs(opts.riders) do wr[i] = { id = r.id, color = r.color, slot = r.slot or i } end
  local h = {
    track = track, rules = rules, params = opts.params,
    world = World.new({ track = track, params = opts.params, rules = rules, seed = opts.seed or 1, riders = wr }),
    rng = rng.new((opts.seed or 1) * 7919 + 13),
    laps = rules.laps,
    phase = "grid", phaseTick = 0,
    restarts = 0, startNo = 0,
    riders = {},
    decisions = {},
    flag = "red",
    tape = { state = "down", t = 0 },
    raceStartTick = nil,
    result = nil,
    ref = Referee.new(),
  }
  for i, r in ipairs(opts.riders) do
    h.riders[i] = {
      id = r.id, color = r.color, slot = r.slot or i, gate = r.gate or i, human = r.human or false,
      name = r.name or (r.color or "?"):upper(),
      warnings = 0, falseStarts = 0, penalty = 0, excluded = false, exclReason = nil,
      finished = false, finishTime = nil, finishTick = nil, finishOrder = nil,
    }
  end
  Heat.startSequence(h)
  return h
end

-- Place every rider that is still in the heat at its gate and begin the start sequence.
function Heat.startSequence(h)
  local w, rules = h.world, h.rules
  local track = h.track
  local p = h.params
  local s0 = track.length - (rules.start.tape_clear + p.contact_radius + p.cg_front)
  local width = Track.widthAt(track, s0)
  local stagger = (track.def.start and track.def.start.stagger) or 0
  h.startNo = h.startNo + 1
  for i, hr in ipairs(h.riders) do
    local rr = w.riders[i]
    if hr.excluded then
      rr.out = true
    else
      rr.out = false
      -- the tape is angled: the inside gates start further back (gate_stagger per gate)
      hr.tapeDist = -(4 - hr.gate) * stagger
      World.placeRider(w, i, s0 + hr.tapeDist, width * (hr.gate - 0.5) / 4)
      local b = rr.bike
      b.clutch = false
      hr.released, hr.releaseTick, hr.bLock, hr.auto = false, nil, false, false
      hr.startFlagged, hr.usedB = false, false
      hr.dist0 = rr.dist
      hr.finished, hr.finishTime, hr.finishTick = false, nil, nil
      hr.onGrass, hr.wrongT, hr.grassM = false, 0, 0
      hr.fellAt = nil
    end
  end
  h.phase, h.phaseTick = "grid", 0
  h.flag = "red"
  h.tape = { state = "down", t = 0 }
  h.raceStartTick = nil
  h.firstFinishTick = nil
  h.stopReason = nil
  h.finishOrderCount = 0
end

local function setPhase(h, phase)
  h.phase, h.phaseTick = phase, 0
end

function Heat.seconds(h)
  if not h.raceStartTick then return 0 end
  return (h.world.tick - h.raceStartTick) / HZ
end

-- Eligible = still in the heat.
function Heat.eligible(h, i)
  return not h.riders[i].excluded
end

function Heat.eligibleCount(h)
  local n = 0
  for i = 1, #h.riders do if Heat.eligible(h, i) then n = n + 1 end end
  return n
end

-- Laps completed by rider i (0..laps) and the lap being ridden (1..laps).
function Heat.lapsDone(h, i)
  local d = h.world.riders[i].dist
  if d <= 0 then return 0 end
  return math.min(h.laps, floor(d / h.track.length))
end

function Heat.lapOf(h, i)
  return math.min(h.laps, Heat.lapsDone(h, i) + 1)
end

-- Live order (indices, first place first): finishers by crossing order, then by
-- distance; excluded riders are not listed.
function Heat.order(h)
  local idx = {}
  for i = 1, #h.riders do if Heat.eligible(h, i) then idx[#idx + 1] = i end end
  local w = h.world
  table.sort(idx, function(a, b)
    local ha, hb = h.riders[a], h.riders[b]
    if ha.finished ~= hb.finished then return ha.finished end
    if ha.finished then
      if ha.finishTime ~= hb.finishTime then return ha.finishTime < hb.finishTime end
      return a < b
    end
    local da, db = w.riders[a].dist, w.riders[b].dist
    if da ~= db then return da > db end
    return a < b
  end)
  return idx
end

function Heat.positionOf(h, i)
  for pos, idx in ipairs(Heat.order(h)) do if idx == i then return pos end end
  return nil
end

-- Distance between the leading tyre edge and the tape (negative = past it).
function Heat.tapeClearance(h, i)
  return (h.riders[i].tapeDist or 0) - (h.world.riders[i].dist + h.params.contact_radius)
end

-- True while the tape is a barrier.
function Heat.tapeBlocking(h)
  local t = h.tape
  if t.state == "down" then return true end
  return t.state == "rising" and t.t < h.rules.start.tape_rise * 0.5
end

-- Turn a rider's raw action into bike controls for the current phase (see header).
local function resolveInput(h, i, a)
  local w = h.world
  local rr, hr = w.riders[i], h.riders[i]
  if rr.out then return NEUTRAL end
  local st = h.rules.start
  if h.phase == "stopped" or h.phase == "done" then
    return { steer = 0, throttle = false, slide = false }
  end
  if h.phase == "grid" or h.phase == "ready" or h.phase == "tape" then
    -- Simulation: only B holds the bike; A alone drives it forward (a false start).
    -- Arcade: A alone is an automatic clutch (average launch at the tape).
    -- A rider who touches B has chosen the manual clutch: letting go early moves the bike.
    if a.slide and h.phase ~= "grid" then hr.usedB = true end
    local auto = st.auto_launch and not hr.usedB
    local held = a.slide or h.phase == "grid" or not a.throttle or auto
    hr.auto = auto
    return { steer = a.steer, throttle = a.throttle, slide = false, clutch = held, auto = hr.auto }
  end
  -- racing / finishing
  if rr.fall then return NEUTRAL end
  local since = hr.releaseTick and (w.tick - hr.releaseTick) or 0
  if not hr.released then
    local sinceTape = w.tick - h.raceStartTick
    local forced = st.auto_release and sinceTape >= ticks(st.auto_release)
    if a.slide and not forced then
      return { steer = a.steer, throttle = a.throttle, slide = false, clutch = true, auto = false }
    end
    hr.released, hr.releaseTick = true, w.tick
    hr.bLock = a.slide -- still holding B: it must be let go before it can slide
    since = 0
  end
  if hr.bLock and not a.slide and since >= ticks(st.slide_lockout) then hr.bLock = false end
  local slide = a.slide and not hr.bLock and since >= ticks(st.slide_lockout)
  return { steer = a.steer, throttle = a.throttle, slide = slide, clutch = false, auto = hr.auto }
end
Heat.resolveInput = resolveInput

-- Decisions -----------------------------------------------------------------------

function Heat.apply(h, d)
  d.tick = h.world.tick
  d.heatTime = Heat.seconds(h)
  local hr = d.rider and h.riders[d.rider]
  local e = d.effect or {}
  if hr then
    if e.warn then hr.warnings = hr.warnings + 1 end
    if e.falseStart then hr.falseStarts = hr.falseStarts + 1 end
    if e.penalty then hr.penalty = hr.penalty + e.penalty end
    if e.exclude and not hr.excluded then
      hr.excluded, hr.exclReason = true, d.code
      h.world.riders[d.rider].out = true
    end
    if e.reposition then Heat.reposition(h, d.rider) end
  end
  h.decisions[#h.decisions + 1] = d
  if e.stop then Heat.stop(h, e.stop) end
  if e.endHeat then Heat.finish(h, "classified", e.endHeat) end
end

-- Put a rider back on the track, stopped and facing the right way (safe re-entry).
function Heat.reposition(h, i)
  local rr = h.world.riders[i]
  local Bike = require("src.sim.bike")
  Bike.remount(rr.bike, h.track, 1.2)
  rr.fall = nil
  rr.ghost = { t = 0 }
  rr.grace = floor(h.rules.crash.grace * HZ)
  rr.invMass = 1
end

-- Stop the heat (red flag). kind: "start" (before the tape) or "race".
function Heat.stop(h, reason)
  if h.phase == "stopped" or h.phase == "done" then return end
  h.stopReason = reason
  h.stopKind = (h.phase == "racing" or h.phase == "finishing") and "race" or "start"
  h.flag = "red"
  setPhase(h, "stopped")
end

local function pauseTicks(h)
  return ticks(h.stopKind == "start" and 1.6 or h.rules.race.stop_pause)
end

-- Results ---------------------------------------------------------------------------

-- Build the classification. outcome: "finished" | "classified" | "void".
function Heat.finish(h, outcome, reason)
  if h.phase == "done" then return end
  local w = h.world
  local len = h.track.length
  local entries = {}
  local eligible = 0
  for i, hr in ipairs(h.riders) do
    local rr = w.riders[i]
    local e = {
      rider = i, id = hr.id, slot = hr.slot, color = hr.color, gate = hr.gate, name = hr.name,
      human = hr.human,
      excluded = hr.excluded, reason = hr.exclReason,
      finished = hr.finished and not hr.excluded,
      rawTime = hr.finishTime, penalty = hr.penalty, warnings = hr.warnings,
      dist = rr.dist, laps = math.min(h.laps, max(0, floor(rr.dist / len))),
      points = 0,
    }
    e.total = e.finished and (e.rawTime + e.penalty) or nil
    if not hr.excluded then eligible = eligible + 1 end
    entries[i] = e
  end
  local anyFinished = false
  for _, e in ipairs(entries) do if e.finished then anyFinished = true end end
  if eligible == 0 then
    outcome, reason = "void", reason or "no eligible rider"
  elseif outcome == "finished" and not anyFinished then
    outcome = "classified"
  end
  if outcome == "classified" and reason == "timeout" and not anyFinished then
    outcome, reason = "void", "timeout, nobody finished"
  end
  table.sort(entries, function(a, b)
    if a.excluded ~= b.excluded then return not a.excluded end
    if a.excluded then return a.slot < b.slot end
    if a.finished ~= b.finished then return a.finished end
    if a.finished then
      if a.total ~= b.total then return a.total < b.total end
      if a.rawTime ~= b.rawTime then return a.rawTime < b.rawTime end
      return a.slot < b.slot -- fallback for an exact dead heat: lower slot first
    end
    if a.dist ~= b.dist then return a.dist > b.dist end
    return a.slot < b.slot
  end)
  local scoring = h.rules.scoring
  local pos = 0
  for _, e in ipairs(entries) do
    if e.excluded then
      e.position = nil
    else
      pos = pos + 1
      e.position = pos
      e.points = (outcome ~= "void") and (scoring[pos] or 0) or 0
    end
  end
  h.result = {
    outcome = outcome, reason = reason, restarts = h.restarts, entries = entries,
    time = Heat.seconds(h), decisions = h.decisions, laps = h.laps,
  }
  h.flag = (outcome == "void") and "red" or "chequered"
  setPhase(h, "done")
end

-- Stepping --------------------------------------------------------------------------

local function checkFinish(h)
  local w = h.world
  local target = h.laps * h.track.length
  for i, hr in ipairs(h.riders) do
    local rr = w.riders[i]
    if not rr.out and not hr.finished and rr.dist >= target then
      local span = rr.dist - rr.prevDist
      local frac = span > 0 and (target - rr.prevDist) / span or 1
      if frac < 0 then frac = 0 elseif frac > 1 then frac = 1 end
      hr.finished = true
      hr.finishTick = w.tick
      hr.finishTime = (w.tick - 1 + frac - h.raceStartTick) / HZ -- sub-tick accuracy
      h.finishOrderCount = h.finishOrderCount + 1
      hr.finishOrder = h.finishOrderCount
      rr.ghost = { t = 0, hold = true } -- rides on without obstructing the others
      if not h.firstFinishTick then
        h.firstFinishTick = w.tick
        h.flag = "chequered"
        setPhase(h, "finishing")
      end
    end
  end
end

local function allFinished(h)
  for _, hr in ipairs(h.riders) do
    if not hr.excluded and not hr.finished then return false end
  end
  return true
end

-- Advance the heat by one tick. actions[i] = { steer, throttle, slide } per rider.
function Heat.step(h, actions)
  local w = h.world
  if h.phase == "done" then
    World.step(w, nil)
    return
  end
  local inputs = {}
  for i = 1, #h.riders do inputs[i] = resolveInput(h, i, actions and actions[i] or NEUTRAL) end
  local events = World.step(w, inputs)
  h.phaseTick = h.phaseTick + 1
  local st, race = h.rules.start, h.rules

  local phase = h.phase
  if phase == "grid" then
    if h.phaseTick >= ticks(st.grid_time) then
      for i, hr in ipairs(h.riders) do hr.dist0 = w.riders[i].dist end
      h.delayTicks = ticks(st.delay_min + (st.delay_max - st.delay_min) * rng.next(h.rng))
      setPhase(h, "ready")
    end
  elseif phase == "ready" or phase == "tape" then
    Referee.judgeStart(h)
    if h.phase == "ready" and h.phaseTick >= ticks(st.ready_time) then
      setPhase(h, "tape")
    elseif h.phase == "tape" and h.phaseTick >= h.delayTicks then
      h.tape = { state = "rising", t = 0 }
      h.raceStartTick = w.tick
      h.flag = "green"
      setPhase(h, "racing")
    end
  elseif phase == "racing" or phase == "finishing" then
    local t = h.tape
    if t.state == "rising" then
      t.t = t.t + 1 / HZ
      if t.t >= st.tape_rise then t.state = "up" end
    end
    checkFinish(h)
    if h.phase ~= "done" then
      Referee.judgeRace(h, events)
    end
    if h.phase == "racing" or h.phase == "finishing" then
      local sec = Heat.seconds(h)
      if h.flag == "green" and sec > st.green_time and h.firstFinishTick == nil then h.flag = "none" end
      if h.phase == "racing" and h.flag ~= "red" then
        local lead = 0
        for i = 1, #h.riders do if Heat.eligible(h, i) then lead = max(lead, w.riders[i].dist) end end
        if lead >= (h.laps - 1) * h.track.length and h.flag == "none" then h.flag = "yellow" end
      end
      if Heat.eligibleCount(h) == 0 then
        Heat.finish(h, "void", "no eligible rider")
      elseif allFinished(h) then
        Heat.finish(h, "finished")
      elseif h.firstFinishTick and (w.tick - h.firstFinishTick) >= ticks(race.race.finish_grace) then
        Heat.finish(h, "finished", "finish grace over")
      elseif sec >= race.race.timeout then
        Heat.finish(h, "classified", "timeout")
      end
    end
  elseif phase == "stopped" then
    if h.phaseTick >= pauseTicks(h) then
      if Heat.eligibleCount(h) == 0 then
        Heat.finish(h, "void", "no eligible rider")
      else
        h.restarts = h.restarts + 1
        Heat.apply(h, { code = "RESTART", title = "RESTART " .. h.restarts .. "/" .. race.race.max_restarts,
          detail = h.stopReason })
        Heat.startSequence(h)
      end
    end
  end
  return events
end

Referee.bind(Heat)

return Heat
