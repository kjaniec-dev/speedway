local E = require("src.arcade.eligibility")
local Heat = require("src.sim.heat")
local Crash = require("src.sim.crash")
local Session = require("src.app.session")
local Records = require("src.store.records")
local Memfs = require("src.store.memfs")
local S = require("tests.store.support")

local HZ = 120

-- hand-made heat -------------------------------------------------------------------------------------------
-- A minimal stand-in with exactly the fields the observer and the rules read.
local function fakeHeat(opts)
  opts = opts or {}
  local h = {
    laps = opts.laps or 4, phase = "racing", raceStartTick = 1, decisions = {},
    world = { tick = 0, events = {}, riders = {} }, riders = {},
  }
  for i = 1, opts.riders or 2 do
    h.riders[i] = { slot = i, human = true, color = ({ "red", "blue", "white", "yellow" })[i], penalty = 0,
      excluded = false }
    h.world.riders[i] = { fall = nil, laps = { lap = 0, lapStart = 0, started = false, lapTimes = {} } }
  end
  return h
end

local function tick(h, obs, events)
  h.world.tick = h.world.tick + 1
  h.world.events = events or {}
  obs:onEvents(h.world.events, h)
end

-- the rider crosses the line: finishes lap n if it was started, then starts the next one
local function cross(h, i, lapTicks)
  local L = h.world.riders[i].laps
  if L.started then
    L.lap = L.lap + 1
    L.lapTimes[#L.lapTimes + 1] = lapTicks or 1620
  end
  L.started, L.lapStart = true, h.world.tick
end

local function finishHeat(h, outcome, extra)
  h.phase = "done"
  local entries = {}
  for i, hr in ipairs(h.riders) do
    entries[i] = { slot = hr.slot, color = hr.color, human = hr.human, finished = true, rawTime = 58.25 + i,
      penalty = hr.penalty, excluded = hr.excluded }
  end
  h.result = { outcome = outcome or "finished", entries = entries }
  for k, v in pairs(extra or {}) do h.result[k] = v end
end

local function lapNumbers(list)
  local out = {}
  for i, l in ipairs(list) do out[i] = l.lap end
  return table.concat(out, ",")
end

-- a quiet race of n laps for rider 1 (and nothing for the others); `at` runs on given tick numbers
local function ride(h, obs, laps, at)
  at = at or {}
  local n = 0
  cross(h, 1, nil) -- start line: timing starts
  for lap = 1, laps do
    for _ = 1, 10 do
      n = n + 1
      if at[n] then at[n](lap) end
      tick(h, obs)
    end
    cross(h, 1, 1600 + lap)
    tick(h, obs)
  end
end

-- real sessions ------------------------------------------------------------------------------------------------

local base -- one clean "human" heat shared by several tests
local function cleanRun()
  if not base then
    local s, obs = S.run({ seed = 1, humans = { 2 } })
    base = { s = s, obs = obs }
  end
  return base.s, base.obs
end

local function hasDecision(s, code, rider)
  for _, d in ipairs(s.heat.decisions) do
    if d.code == code and (rider == nil or d.rider == rider) then return true end
  end
  return false
end

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("eligibility: observer on hand-made heats", function()
    it("a quiet heat gives every lap", function()
      local h = fakeHeat()
      local obs = E.observer({ 1 })
      ride(h, obs, 4)
      finishHeat(h)
      local laps = E.lapRecords(h, 1, obs, {})
      expect.eq(lapNumbers(laps), "1,2,3,4")
      expect.eq(laps[1].ms, math.floor(1601 * 1000 / HZ + 0.5))
      expect.eq(laps[1].colour, "red")
      expect.eq(laps[1].kind, "lap")
    end)

    it("a fall taints the lap it happened in and only that lap", function()
      local h = fakeHeat()
      local obs = E.observer({ 1 })
      ride(h, obs, 4, { [15] = function() tick(h, obs, { { type = "fall", rider = 1, tick = 1 } }) end })
      finishHeat(h)
      expect.eq(lapNumbers(E.lapRecords(h, 1, obs, {})), "1,3,4")
    end)

    it("being down across the line taints both laps; a fall of someone else does not matter", function()
      local h = fakeHeat()
      local obs = E.observer({ 1 })
      local rr = h.world.riders[1]
      ride(h, obs, 4, {
        [18] = function() rr.fall = { t = 0 } end,   -- lap 2, still lying when the line is crossed
        [25] = function() rr.fall = nil end,         -- up again in lap 3
        [35] = function() tick(h, obs, { { type = "fall", rider = 2 } }) end,
      })
      finishHeat(h)
      expect.eq(lapNumbers(E.lapRecords(h, 1, obs, {})), "1,4")
    end)

    it("referee decisions against the rider taint the lap; decisions without a rider or against others do not", function()
      local function with(decision, expected)
        local h = fakeHeat()
        local obs = E.observer({ 1 })
        ride(h, obs, 4, { [25] = function() h.decisions[#h.decisions + 1] = decision end })
        finishHeat(h)
        expect.eq(lapNumbers(E.lapRecords(h, 1, obs, {})), expected, decision.code)
      end
      with({ code = "CUTTING", rider = 1 }, "1,2,4")
      with({ code = "TAPE_CONTACT", rider = 1 }, "1,2,4")
      with({ code = "FALSE_START", rider = 1 }, "1,2,4")
      with({ code = "REPOSITION", rider = 1 }, "1,2,4")
      with({ code = "WRONG_WAY", rider = 1 }, "1,2,4")
      with({ code = "WARNING", rider = 1 }, "1,2,4")
      with({ code = "CRASH", rider = 1 }, "1,2,4")
      with({ code = "RACING_INCIDENT" }, "1,2,3,4")
      with({ code = "CUTTING", rider = 2 }, "1,2,3,4")
    end)

    it("what happens before timing starts belongs to lap 1", function()
      local h = fakeHeat()
      local obs = E.observer({ 1 })
      h.decisions[1] = { code = "TAPE_CONTACT", rider = 1 }
      tick(h, obs)
      ride(h, obs, 3)
      finishHeat(h)
      expect.eq(lapNumbers(E.lapRecords(h, 1, obs, {})), "2,3")
    end)

    it("a restart discards the laps ridden before it and whatever went wrong then", function()
      local h = fakeHeat()
      local obs = E.observer({ 1 })
      ride(h, obs, 1)
      for _ = 1, 5 do tick(h, obs) end
      tick(h, obs, { { type = "fall", rider = 1 } }) -- a fall in the middle of lap 2 of the first start
      -- restart: a RESTART decision, and the Laps object is rebuilt
      h.decisions[#h.decisions + 1] = { code = "RESTART" }
      h.world.riders[1].laps = { lap = 0, lapStart = 0, started = false, lapTimes = {} }
      tick(h, obs)
      ride(h, obs, 4)
      finishHeat(h)
      expect.eq(lapNumbers(E.lapRecords(h, 1, obs, {})), "1,2,3,4", "nothing of the first start survives")
      expect.eq(#h.world.riders[1].laps.lapTimes, 4)
    end)

    it("a crossing that did not complete a lap (wrong way round) voids that lap only", function()
      local h = fakeHeat()
      local obs = E.observer({ 1 })
      ride(h, obs, 1)
      for _ = 1, 4 do tick(h, obs) end
      tick(h, obs, { { type = "fall", rider = 1 } }) -- trouble in the lap that will not count
      -- a line crossing without a completed lap: Laps restarts the lap, lapTimes stays
      h.world.riders[1].laps.lapStart = h.world.tick
      tick(h, obs)
      for _ = 1, 5 do tick(h, obs) end
      cross(h, 1, 1700)
      tick(h, obs)
      finishHeat(h)
      -- lap 1 ok; the voided lap took its fall with it; the next clean one is Laps' lap 2
      expect.eq(lapNumbers(E.lapRecords(h, 1, obs, {})), "1,2")
    end)

    it("only laps 1..heat.laps count: riding on after the finish adds nothing", function()
      local h = fakeHeat({ laps = 2 })
      local obs = E.observer({ 1 })
      ride(h, obs, 4)
      finishHeat(h)
      expect.eq(lapNumbers(E.lapRecords(h, 1, obs, {})), "1,2")
    end)

    it("an observer that missed ticks (or started late) vouches for no lap, the heat time is unaffected", function()
      local h = fakeHeat()
      local obs = E.observer({ 1 })
      cross(h, 1)
      tick(h, obs)
      h.world.tick = h.world.tick + 5 -- ticks nobody saw
      tick(h, obs)
      ride(h, obs, 2)
      finishHeat(h)
      expect.eq(obs.missed, true)
      expect.eq(#E.lapRecords(h, 1, obs, {}), 0)
      expect.truthy(E.heatRecord(h, 1, obs, {}))

      local h2 = fakeHeat()
      local late = E.observer({ 1 })
      h2.world.tick = 500
      h2.raceStartTick = 100
      tick(h2, late)
      expect.eq(late.missed, true)
    end)

    it("a different heat object resets the observer; garbage never throws", function()
      local obs = E.observer({ 1 })
      local h1 = fakeHeat()
      ride(h1, obs, 2)
      local h2 = fakeHeat()
      tick(h2, obs)
      expect.eq(obs.heat, h2)
      expect.eq(obs.riders[1].seenLap, 0)
      for _, junk in ipairs({ false, 5, "x", {}, { world = {} }, { world = { riders = {} }, riders = {} } }) do
        expect.truthy(pcall(obs.onEvents, obs, nil, junk))
        expect.truthy(pcall(obs.onEvents, obs, 7, junk))
      end
      expect.truthy(pcall(E.heatRecord, nil, 1, nil, nil))
      expect.truthy(pcall(E.lapRecords, {}, 1, obs, {}))
      expect.eq(E.heatRecord(nil, 1, nil, nil), nil)
      expect.eq(#E.lapRecords(fakeHeat(), 1, nil, nil), 0)
      expect.eq(#E.collect(fakeHeat(), nil, nil), 0)
    end)

    it("the slots to watch can be a list, a set, or nothing (every human rider)", function()
      local function watched(arg)
        local h = fakeHeat({ riders = 3 })
        h.riders[3].human = false
        local obs = E.observer(arg)
        tick(h, obs)
        return table.concat(obs.order, ",")
      end
      expect.eq(watched({ 2 }), "2")
      expect.eq(watched({ [1] = true, [2] = true }), "1,2")
      expect.eq(watched({ 1, 2 }), "1,2")
      expect.eq(watched(nil), "1,2")
    end)
  end)

  describe("eligibility: rules on hand-made results", function()
    local function done(mutate, ctx, obsSlots)
      local h = fakeHeat()
      local obs = E.observer(obsSlots or { 1, 2 })
      ride(h, obs, 4)
      if mutate then mutate(h) end
      finishHeat(h)
      return h, obs, ctx or {}
    end

    it("a clean finished heat gives the heat time from the tape and the clean laps", function()
      local h, obs, ctx = done(nil, { players = 2 })
      local rec = E.heatRecord(h, 1, obs, ctx)
      expect.eq(rec.kind, "heat")
      expect.eq(rec.ms, 59250)
      expect.eq(rec.colour, "red")
      expect.eq(rec.players, 2)
      expect.eq(#E.lapRecords(h, 1, obs, ctx), 4)
      local all = E.collect(h, obs, ctx)
      expect.eq(#all, 5 + 1, "slot 1: heat + 4 laps; slot 2: heat only (it never crossed the line)")
    end)

    it("each disqualifier on its own removes everything", function()
      local cases = {
        { "demo", nil, { demo = true } },
        { "dev", nil, { devUsed = true } },
        { "handed_over", nil, { handedOver = { [2] = true } } },
        { "not_human", function(h) h.riders[1].human = false end, {} },
        { "not_human", nil, { humans = { [2] = true } } },
        { "void", function(h) h.riders[1].x = 1 end, nil, "void" },
        { "classified", nil, nil, "classified" },
        { "excluded", function(h) h.riders[1].excluded = true end, {} },
        { "penalty", function(h) h.riders[1].penalty = 3 end, {} },
      }
      for _, c in ipairs(cases) do
        local h = fakeHeat()
        local obs = E.observer({ 1 })
        ride(h, obs, 4)
        if c[2] then c[2](h) end
        finishHeat(h, c[4])
        local ok, reason = E.check(h, 1, obs, c[3] or {})
        expect.eq(ok, false, c[1])
        expect.eq(reason, c[1])
        expect.eq(E.heatRecord(h, 1, obs, c[3] or {}), nil, c[1])
        expect.eq(#E.lapRecords(h, 1, obs, c[3] or {}), 0, c[1])
      end
    end)

    it("an empty handedOver table changes nothing; any seat handed over voids the heat for everybody", function()
      local h, obs = done()
      expect.truthy(E.heatRecord(h, 1, obs, { handedOver = {} }))
      expect.truthy(E.heatRecord(h, 1, obs, { handedOver = { [3] = false } }))
      expect.eq(E.heatRecord(h, 1, obs, { handedOver = { [3] = true } }), nil)
      expect.eq(E.heatRecord(h, 1, obs, { handedOver = { [1] = true } }), nil)
    end)

    it("a heat that is not finished yet has no records", function()
      local h = fakeHeat()
      local obs = E.observer({ 1 })
      ride(h, obs, 4)
      expect.eq(E.heatRecord(h, 1, obs, {}), nil)
      expect.eq(#E.lapRecords(h, 1, obs, {}), 0)
      local _, reason = E.check(h, 1, obs, {})
      expect.eq(reason, "not_finished")
    end)

    it("a rider who did not finish has no heat time but keeps his clean laps", function()
      local h, obs = done(function() end)
      h.result.entries[1].finished = false
      expect.eq(E.heatRecord(h, 1, obs, {}), nil)
      expect.eq(#E.lapRecords(h, 1, obs, {}), 4)
    end)

    it("ms comes from rawTime with rounding, laps from ticks", function()
      local h, obs = done()
      h.result.entries[1].rawTime = 56.1776
      expect.eq(E.heatRecord(h, 1, obs, {}).ms, 56178)
      expect.eq(E.lapRecords(h, 1, obs, {})[1].ms, 13342) -- 1601 ticks at 120 Hz
    end)

    it("players comes from the context, else from the humans in the heat", function()
      local h, obs = done()
      expect.eq(E.heatRecord(h, 1, obs, { players = 3 }).players, 3)
      expect.eq(E.heatRecord(h, 1, obs, { players = 9 }).players, 2)
      expect.eq(E.heatRecord(h, 1, obs, { players = "x", humans = { [1] = true } }).players, 1)
      expect.eq(E.heatRecord(h, 1, obs, nil).players, 2)
    end)
  end)

  describe("eligibility: real headless sessions", function()
    it("a heat without humans produces no entries at all, whoever is asked about", function()
      local s, obs = S.run({ seed = 5, humans = {}, laps = 1, watchAll = true })
      expect.eq(s.result.outcome, "finished")
      expect.eq(#E.collect(s.heat, obs, {}), 0)
      local watching = E.observer({ 1, 2, 3, 4 }) -- even if somebody asks for AI slots explicitly
      watching:onEvents({}, s.heat)
      for slot = 1, 4 do
        expect.eq(E.heatRecord(s.heat, slot, watching, {}), nil)
        expect.eq(#E.lapRecords(s.heat, slot, watching, {}), 0)
        local _, reason = E.check(s.heat, slot, watching, {})
        expect.eq(reason, "not_human")
      end
    end)

    it("a human slot driven by an action source produces a heat time and clean laps", function()
      local s, obs = cleanRun()
      expect.eq(#s.heat.decisions, 0)
      local e = S.entryOf(s, 2)
      expect.truthy(e.finished and e.penalty == 0)
      local rec = E.heatRecord(s.heat, 2, obs, {})
      expect.eq(rec.ms, math.floor(e.rawTime * 1000 + 0.5))
      expect.eq(rec.colour, "blue")
      expect.eq(rec.players, 1)
      local laps = E.lapRecords(s.heat, 2, obs, {})
      local times = s.heat.world.riders[2].laps.lapTimes
      expect.eq(#laps, math.min(s.heat.laps, #times))
      expect.gt(#laps, 2)
      local sum = 0
      for k, l in ipairs(laps) do
        expect.eq(l.lap, k)
        expect.eq(l.ms, math.floor(times[k] * 1000 / HZ + 0.5))
        sum = sum + l.ms
      end
      expect.between(sum, rec.ms - 6000, rec.ms + 100, "the laps add up to about the heat time")
      -- the AI riders of the very same heat get nothing, even when somebody watches them
      local ai = E.observer({ 1, 3, 4 })
      ai:onEvents({}, s.heat)
      for _, slot in ipairs({ 1, 3, 4 }) do
        expect.eq(E.heatRecord(s.heat, slot, ai, {}), nil)
        expect.eq(E.heatRecord(s.heat, slot, obs, {}), nil)
        expect.eq(#E.lapRecords(s.heat, slot, ai, {}), 0)
      end
    end)

    it("demo, dev-used and handed-over sessions never record, even for a perfect heat", function()
      local s, obs = cleanRun()
      for _, ctx in ipairs({ { demo = true }, { devUsed = true }, { handedOver = { [3] = true } } }) do
        expect.eq(E.heatRecord(s.heat, 2, obs, ctx), nil)
        expect.eq(#E.lapRecords(s.heat, 2, obs, ctx), 0)
        expect.eq(#E.collect(s.heat, obs, ctx), 0)
      end
    end)

    it("an idle human records nothing; an observer that skipped ticks gives no laps but keeps the heat time", function()
      local s, obs = S.run({ seed = 2, humans = { 1, 2 }, laps = 3, skip = function(t) return t >= 3000 and t < 3004 end,
        script = function(_, slot)
          if slot == 1 then return { steer = 0, throttle = false, slide = false } end
        end })
      expect.eq(E.heatRecord(s.heat, 1, obs, {}), nil, "the idle rider never finished")
      expect.eq(#E.lapRecords(s.heat, 1, obs, {}), 0)
      expect.eq(obs.missed, true)
      expect.eq(#E.lapRecords(s.heat, 2, obs, {}), 0, "the observer cannot vouch for laps after missing ticks")
      expect.truthy(E.heatRecord(s.heat, 2, obs, {}), "the heat time does not depend on the observer")
    end)

    it("one heat, four humans: exclusion, penalty, a fall in lap 1, a repositioning in lap 2", function()
      local state = {}
      local function midLap(s, slot, lapDone)
        local rr, len = s.heat.world.riders[slot], s.track.length
        return rr.laps.lap == lapDone and rr.dist > (lapDone + 0.5) * len and s.heat.phase == "racing"
      end
      local s, obs = S.run({ seed = 7, humans = { 1, 2, 3, 4 }, laps = 3, hook = function(s2, _, _)
        if s2.heat.phase ~= "racing" then return end
        if not state.excl and midLap(s2, 1, 1) then
          state.excl = true
          Heat.apply(s2.heat, { code = "EXCLUDED", rider = 1, title = "EXCLUDED", effect = { exclude = true } })
        end
        if not state.pen and midLap(s2, 2, 1) then
          state.pen = true
          Heat.apply(s2.heat, { code = "TIME_PENALTY", rider = 2, title = "TIME PENALTY", effect = { penalty = 3 } })
        end
        if not state.fall and midLap(s2, 3, 0) then
          state.fall = true
          Crash.fall(s2.heat.world, 3, "slide", nil, 10)
        end
        if not state.repo and midLap(s2, 4, 1) then
          state.repo = true
          Heat.apply(s2.heat, { code = "REPOSITION", rider = 4, title = "REPOSITIONED", effect = { reposition = true } })
        end
      end })
      expect.truthy(state.excl and state.pen and state.fall and state.repo)
      local ctx = { players = 4 }
      -- excluded and penalised riders: nothing, with the right reason
      local _, r1 = E.check(s.heat, 1, obs, ctx)
      local _, r2 = E.check(s.heat, 2, obs, ctx)
      expect.eq(r1, "excluded")
      expect.eq(r2, "penalty")
      expect.eq(#E.lapRecords(s.heat, 1, obs, ctx), 0)
      expect.eq(#E.lapRecords(s.heat, 2, obs, ctx), 0)
      expect.eq(E.heatRecord(s.heat, 1, obs, ctx), nil)
      expect.eq(E.heatRecord(s.heat, 2, obs, ctx), nil)
      -- a fall or a repositioning costs the lap it happened in, not the heat time
      local fell, repo = lapNumbers(E.lapRecords(s.heat, 3, obs, ctx)), lapNumbers(E.lapRecords(s.heat, 4, obs, ctx))
      expect.eq(fell:find("1", 1, true), nil, "slot 3 fell in lap 1: " .. fell)
      expect.truthy(fell:find("2", 1, true), "slot 3 lap 2 is clean again: " .. fell)
      expect.truthy(repo:find("1", 1, true), "slot 4 lap 1 is clean: " .. repo)
      expect.eq(repo:find("2", 1, true), nil, "slot 4 was repositioned in lap 2: " .. repo)
      for _, slot in ipairs({ 3, 4 }) do
        local ok, why = E.check(s.heat, slot, obs, ctx)
        expect.truthy(ok, "slot " .. slot .. " " .. tostring(why))
        expect.truthy(E.heatRecord(s.heat, slot, obs, ctx), "a fall does not void the heat time")
        for _, l in ipairs(E.lapRecords(s.heat, slot, obs, ctx)) do expect.eq(l.players, 4) end
      end
      expect.truthy(hasDecision(s, "CRASH", 3))
      expect.truthy(hasDecision(s, "REPOSITION", 4))
    end)

    it("a restart discards the laps before it, including a fall that happened then", function()
      local state = {}
      local s, obs = S.run({ seed = 4, humans = { 2 }, laps = 3, hook = function(s2, _)
        local rr, len = s2.heat.world.riders[2], s2.track.length
        if s2.heat.phase ~= "racing" then return end
        if not state.fall and rr.laps.lap == 1 and rr.dist > 1.3 * len then
          state.fall = true
          Crash.fall(s2.heat.world, 2, "slide", nil, 10) -- a fall in lap 2 ...
        end
        if state.fall and not state.stop and not rr.fall then
          state.stop = true
          state.stopLap = rr.laps.lap
          Heat.stop(s2.heat, "test") -- ... and the heat is stopped while that lap is still being ridden
        end
      end })
      expect.truthy(state.fall and state.stop)
      expect.eq(state.stopLap, 1, "the stop came inside the lap with the fall")
      expect.eq(s.heat.restarts, 1)
      expect.eq(s.result.outcome, "finished")
      local laps = E.lapRecords(s.heat, 2, obs, {})
      local times = s.heat.world.riders[2].laps.lapTimes
      expect.eq(#laps, math.min(s.heat.laps, #times), "every lap of the last start is clean again")
      expect.truthy(#laps >= 2)
      expect.eq(lapNumbers(laps):sub(1, 3), "1,2", "numbered from the last start")
      for k, l in ipairs(laps) do expect.eq(l.ms, math.floor(times[k] * 1000 / HZ + 0.5)) end
      -- the heat time counts from the last start, and the restart itself costs nothing
      local rec = E.heatRecord(s.heat, 2, obs, {})
      expect.truthy(rec)
      expect.eq(rec.ms, math.floor(S.entryOf(s, 2).rawTime * 1000 + 0.5))
      expect.between(rec.ms, 30000, 90000)
    end)

    it("a void heat and a classified-only heat record nothing", function()
      for _, outcome in ipairs({ "void", "classified" }) do
        local done
        local s, obs = S.run({ seed = 6, humans = { 2 }, hook = function(s2, t)
          if t == 1200 and not done then
            done = true
            Heat.finish(s2.heat, outcome, "test")
          end
        end })
        expect.eq(s.result.outcome, outcome)
        local _, reason = E.check(s.heat, 2, obs, {})
        expect.eq(reason, outcome)
        expect.eq(#E.collect(s.heat, obs, {}), 0)
      end
    end)

    it("handing any seat to the AI during the heat voids it for every human", function()
      local done
      local s, obs = S.run({ seed = 9, humans = { 1, 2 }, laps = 1, hook = function(s2, t)
        if t == 200 and not done then
          done = true
          Session.handOverToAI(s2, 2)
        end
      end })
      expect.truthy(obs.handedOver)
      for slot = 1, 2 do
        local _, reason = E.check(s.heat, slot, obs, {})
        expect.eq(reason, "handed_over")
        expect.eq(#E.collect(s.heat, obs, { players = 2 }), 0)
      end
    end)

    it("a real false start (Simulation profile, throttle held from the grid) ends in a penalty or exclusion: no entries", function()
      local s, obs = S.run({ profile = "simulation", seed = 3, humans = { 2 }, laps = 2, maxTicks = 120 * 60 * 8,
        script = function() return { steer = 0, throttle = true, slide = false } end })
      expect.truthy(hasDecision(s, "FALSE_START", 2))
      expect.eq(#E.collect(s.heat, obs, {}), 0)
      local _, reason = E.check(s.heat, 2, obs, {})
      expect.truthy(reason ~= nil)
    end)

    it("entries feed the records by stadium and profile id, from the session itself", function()
      local s, obs = cleanRun()
      local fs = Memfs.new()
      local r = Records.new({ fs = fs, now = function() return 1700000000 end }):load()
      local ctx = { players = 1 }
      local entries = E.collect(s.heat, obs, ctx)
      expect.truthy(#entries >= 3)
      local stadium, profile = s.track.def.id, s.profileId
      local ranks = r:submitMany(stadium, profile, entries)
      expect.eq(#ranks, #entries)
      expect.eq(r:best(stadium, profile, "heat"), E.heatRecord(s.heat, 2, obs, ctx).ms)
      expect.truthy(r:best(stadium, profile, "lap"))
      -- a second (fake) stadium and profile stay empty
      expect.eq(r:best("other_stadium", profile, "lap"), nil)
      expect.eq(r:best(stadium, "other_profile", "heat"), nil)
      expect.eq(r:persistFailed(), false)
    end)
  end)
end
