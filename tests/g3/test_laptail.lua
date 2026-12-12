-- The closing lap of the last finisher (src/arcade/laptail.lua, src/arcade/recorder.lua): real sessions, the real stepping.
local Session = require("src.app.session")
local World = require("src.sim.world")
local Racer = require("src.ai.racer")
local Crash = require("src.sim.crash")
local Actions = require("src.input.actions")
local E = require("src.arcade.eligibility")
local Tail = require("src.arcade.laptail")
local Recorder = require("src.arcade.recorder")
local App = require("src.arcade.app")
local Game = require("src.game")
local Records = require("src.store.records")
local Memfs = require("src.store.memfs")
local S = require("tests.store.support")

local HZ = World.HZ

local function serialise(v, seen, out)
  seen = seen or {}
  out = out or {}
  if type(v) ~= "table" then
    out[#out + 1] = tostring(v)
  elseif not seen[v] then
    seen[v] = true
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for _, k in ipairs(keys) do
      out[#out + 1] = tostring(k) .. "="
      serialise(v[k], seen, out)
    end
  end
  return out
end

local function dump(w) return table.concat(serialise(w.riders), ",") .. "|" .. w.rng.state .. "|" .. w.tick end

-- A session whose slot `slot` is a human driven by the AI's action source; `shape(tick, act, rider)` may change its action.
local function newRun(seed, humans, shape, laps)
  local s = Session.new({ profile = "arcade", heats = 1, seed = seed, humans = humans,
    rulesOverride = laps and { laps = laps } or nil })
  local drivers = {}
  for _, slot in ipairs(humans) do drivers[slot] = S.aiAsHuman(s, slot) end
  local run = { s = s, tick = 0, obs = E.observer(humans), humans = humans, last = {} }
  function run.step()
    run.tick = run.tick + 1
    local acts = {}
    for _, slot in ipairs(humans) do
      local a = Racer.act(drivers[slot], s.heat, slot) or Actions.neutral()
      if shape then a = shape(run.tick, a, s.heat.world.riders[slot], s.heat) or a end
      acts[slot] = a
    end
    run.last = acts
    local events = Session.step(s, acts)
    run.obs:onEvents(events, s.heat)
    return events
  end
  return run
end

-- Human slot 4 slowed down (the throttle is lifted on every `drop`th tick of the first two laps) so that it finishes last
-- (seed 4); on the later laps, the closing one included, it rides at full pace and so sets its best lap there.
local function slowThenFast(drop)
  return function(tick, a, rider)
    if rider.laps.lap < 2 and tick % drop == 0 then return { steer = a.steer, throttle = false, slide = false } end
  end
end

local function newRecorder(run, fs)
  local records = Records.new({ fs = fs or Memfs.new(), now = function() return 1700000000 end }):load()
  local rec = Recorder.new({ records = records, stadiumId = run.s.track.def.id,
    actionOf = function(slot) return run.last[slot] end,
    ctx = function() return { demo = false, devUsed = false, handedOver = {}, humans = { [4] = true }, players = 1 } end })
  rec:begin(run.obs, { [4] = true })
  return rec, records
end

local function run_closing_ok(obs, slot, lap)
  return obs.closing and obs.closing[slot] and obs.closing[slot].lap == lap
end

local function runToResult(run, limit)
  local n = 0
  while run.s.state == "heat" do
    run.step()
    n = n + 1
    if n > (limit or 120 * 60 * 6) then error("heat did not finish") end
  end
end

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("closing lap: the copy equals the real simulation", function()
    it("a copy taken when a rider finishes closes the lap on exactly the tick the real, continuing heat does", function()
      local run = newRun(1, { 1, 2, 3, 4 })
      local s, tail = run.s, nil
      local checked = false
      for _ = 1, 120 * 60 * 6 do
        run.step()
        local h = s.heat
        if tail then
          tail:advance(1, function(slot) return run.last[slot] end)
          local rr = h.world.riders[1]
          if not checked and rr.laps.lap >= h.laps then
            checked = true
            expect.eq(tail.want[1].state, "closed")
            expect.eq(tail.want[1].lapTicks, rr.laps.lapTimes[h.laps], "same lap time in ticks")
            expect.eq(tail.world.riders[1].laps.lapStart, rr.laps.lapStart, "closed on the same tick")
          end
        elseif h.riders[1].finished and s.state == "heat" then
          tail = Tail.fork(h, run.obs, { { slot = 1, idx = 1 } })
        end
        if s.state ~= "heat" then break end
      end
      expect.truthy(checked, "the rider closed the lap before the heat ended")
    end)

    it("stepping the copy never touches the real heat, world, rng or observer", function()
      local run = newRun(4, { 4 }, slowThenFast(4))
      runToResult(run)
      local h = run.s.heat
      expect.eq(h.riders[4].finishOrder, 4)
      local before = dump(h.world)
      local resultBefore = serialise(h.result)
      local tail = Tail.new(h, run.obs, { [4] = true }, { humans = { [4] = true } })
      expect.truthy(tail, "the last finisher needs its closing lap")
      tail:advance(300, function(slot) return run.last[slot] end)
      expect.eq(dump(h.world), before)
      expect.eq(table.concat(serialise(h.result), ","), table.concat(resultBefore, ","))
      expect.eq(run.obs.closing, nil)
      tail:close()
      expect.eq(run.obs.closing[4].lap, h.laps)
    end)
  end)

  describe("closing lap: a human who finishes last sets the best lap on the final lap", function()
    it("the lap enters the records once, with the simulation's time, and nothing is submitted twice", function()
      local run = newRun(4, { 4 }, slowThenFast(4))
      runToResult(run)
      local h, s = run.s.heat, run.s
      expect.eq(h.riders[4].finishOrder, 4, "the human finished last")
      expect.eq(h.result.outcome, "finished")
      expect.eq(h.riders[4].penalty, 0)
      -- what the unfixed collection gives: laps 1..n-1 only
      local plain = E.lapRecords(h, 4, run.obs, { players = 1 })
      expect.eq(#plain, h.laps - 1)

      local rec, records = newRecorder(run)
      local frames = 0
      repeat
        rec:update(1 / 60, s, false)
        frames = frames + 1
      until rec.resultHeat == nil or frames > 600
      expect.truthy(frames < 60, "settled within a second")
      expect.eq(rec.submissions, 1)
      local closing = run.obs.closing and run.obs.closing[4]
      expect.truthy(closing, "the final lap was measured")
      expect.eq(closing.lap, h.laps)
      local ms = math.floor(closing.ticks * 1000 / HZ + 0.5)
      local top = records:top(s.track.def.id, s.profileId, "lap", 5)
      expect.eq(#top, h.laps, "all laps are in the table, the closing one too")
      -- the final lap was ridden at full pace: it is the best lap of the heat and the first row of the table
      expect.eq(top[1].ms, ms)
      for k = 1, h.laps - 1 do
        expect.truthy(top[1].ms < math.floor(h.world.riders[4].laps.lapTimes[k] * 1000 / HZ + 0.5))
      end
      expect.eq(records:best(s.track.def.id, s.profileId, "heat"), E.heatRecord(h, 4, run.obs, { players = 1 }).ms)
      -- exactly once: more frames, a flush, a second flush and a stray begin() with the same heat change nothing
      local before = #records:top(s.track.def.id, s.profileId, "lap", 5)
      for _ = 1, 120 do rec:update(1 / 60, s, false) end
      rec:flush(s)
      rec:flush(s)
      expect.eq(rec.submissions, 1)
      expect.eq(#records:top(s.track.def.id, s.profileId, "lap", 5), before)
      expect.eq(#records:top(s.track.def.id, s.profileId, "heat", 5), 1)
    end)

    it("a flush before the lap is measured (session ends at once) still submits the heat and laps 1..n-1, once", function()
      local run = newRun(4, { 4 }, slowThenFast(4))
      runToResult(run)
      local s = run.s
      local rec, records = newRecorder(run)
      rec:update(1 / 60, s, false) -- first frame of the result: the copy is created, 2 of ~7 ticks are done
      expect.truthy(rec.resultHeat ~= nil)
      rec:flush(s)
      expect.eq(rec.submissions, 1)
      expect.eq(#records:top(s.track.def.id, s.profileId, "lap", 5), s.heat.laps - 1)
      expect.eq(#records:top(s.track.def.id, s.profileId, "heat", 5), 1)
      rec:flush(s)
      rec:update(1, s, false)
      expect.eq(rec.submissions, 1)
    end)
  end)

  describe("closing lap: every other eligibility rule still applies", function()
    local function lastFinisherRun(hook)
      local run
      run = newRun(4, { 4 }, function(tick, a, rider, heat)
        if hook then hook(run, tick, rider, heat) end
        return slowThenFast(4)(tick, a, rider, heat)
      end)
      return run
    end

    it("a fall in the last lap, before the flag, gives no closing lap (and nothing invented)", function()
      local run = lastFinisherRun(function(r, _, rider, heat)
        local late = rider.laps.lapStart and heat.world.tick > rider.laps.lapStart + 300
        if rider.laps.lap == heat.laps - 1 and not r.fell and late then
          r.fell = true
          Crash.fall(heat.world, 4, "slide", nil, 10)
        end
      end)
      runToResult(run)
      expect.truthy(run.fell, "the scripted fall happened")
      local rec, records = newRecorder(run)
      for _ = 1, 120 do rec:update(1 / 60, run.s, false) end
      expect.eq(run.obs.closing, nil)
      for _, e in ipairs(records:top(run.s.track.def.id, run.s.profileId, "lap", 5)) do
        expect.truthy(e.ms > 0)
      end
      expect.truthy(#records:top(run.s.track.def.id, run.s.profileId, "lap", 5) <= run.s.heat.laps - 1)
    end)

    it("demo, developer use and a hand-over never record the closing lap", function()
      for _, case in ipairs({ { demo = true }, { devUsed = true }, { handedOver = { [4] = true } } }) do
        local run = newRun(4, { 4 }, slowThenFast(4))
        runToResult(run)
        local rec, records = newRecorder(run)
        rec.ctx = function()
          return { demo = case.demo or false, devUsed = case.devUsed or false, handedOver = case.handedOver or {},
            humans = { [4] = true }, players = 1 }
        end
        for _ = 1, 120 do rec:update(1 / 60, run.s, false) end
        rec:flush(run.s)
        expect.eq(rec.submissions, 0)
        expect.eq(#records:top(run.s.track.def.id, run.s.profileId, "lap", 5), 0)
        expect.eq(#records:top(run.s.track.def.id, run.s.profileId, "heat", 5), 0)
      end
    end)

    it("a penalty, an exclusion or a rider who did not finish never gets the closing lap", function()
      local run = newRun(4, { 4 }, slowThenFast(4))
      runToResult(run)
      local h = run.s.heat
      local ctx = { humans = { [4] = true } }
      expect.truthy(Tail.new(h, run.obs, { [4] = true }, ctx))
      h.riders[4].penalty = 5
      expect.eq(Tail.new(h, run.obs, { [4] = true }, ctx), nil)
      h.riders[4].penalty = 0
      h.riders[4].excluded = true
      expect.eq(Tail.new(h, run.obs, { [4] = true }, ctx), nil)
      h.riders[4].excluded = false
      h.riders[4].finished = false
      expect.eq(Tail.new(h, run.obs, { [4] = true }, ctx), nil)
    end)

    it("a heat whose riders all had their final lap closed by the simulation needs no closing lap", function()
      local run = newRun(1, { 1 }, nil)
      runToResult(run)
      local h = run.s.heat
      if h.world.riders[1].laps.lap >= h.laps then
        expect.eq(Tail.new(h, run.obs, { [1] = true }, { humans = { [1] = true } }), nil)
      end
    end)

    it("a rider who stays put never crosses the line: the copy gives up after its limit and records nothing", function()
      local run = newRun(4, { 4 }, slowThenFast(4))
      runToResult(run)
      local tail = Tail.new(run.s.heat, run.obs, { [4] = true }, { humans = { [4] = true } })
      -- stopped brake-free but without any throttle the bike keeps rolling; hold the slide to be sure it slows
      tail:advance(Tail.LIMIT + 5, function() return { steer = 0, throttle = false, slide = true } end)
      tail:close()
      if tail.want[1].state ~= "closed" then expect.eq(run.obs.closing, nil) end
      expect.truthy(tail.ticks <= Tail.LIMIT)
    end)
  end)

  -- The terminal tick: Session.step moves the session to "result" BEFORE the step hook runs. These tests drive the REAL
  -- Game:simStep (with Session.step inside) and the REAL App:onStep as its hook; only the LÖVE-bound parts of Game and App
  -- (graphics, devices, effects, audio) are replaced by stubs.
  describe("terminal tick: the observer sees every actual simulation tick", function()
    -- Seed 1, humans 3 and 4 on the AI line; slot 3 lifts the throttle for 21 ticks 600 ticks into the race. Slot 3
    -- then finishes third and slot 4 last, and the final lap of slot 3 is closed by the simulation ON THE TICK THAT ENDS
    -- THE HEAT (found by search; the test asserts that, so a change in the simulation fails here and not silently).
    local HUMANS = { 3, 4 }
    local LIFT = 21

    local function rig()
      local s = Session.new({ profile = "arcade", heats = 1, seed = 1, humans = HUMANS })
      local drivers = {}
      for _, slot in ipairs(HUMANS) do drivers[slot] = S.aiAsHuman(s, slot) end
      local game = setmetatable({ session = s, dev = false, hosted = true, acts = {},
        effects = { tick = function() end } }, { __index = Game })
      game.humanActions = function(self) return self.acts end
      local app = setmetatable({ obs = E.observer(HUMANS), frameEvents = {}, game = game }, { __index = App })
      game.stepHook = function(events, sess) app:onStep(events, sess) end
      local r = { s = s, game = game, app = app, drivers = drivers, n = 0, t0 = nil }
      function r.tick()
        r.n = r.n + 1
        local acts = {}
        for _, slot in ipairs(HUMANS) do
          local a = Racer.act(drivers[slot], s.heat, slot) or Actions.neutral()
          if slot == 3 and s.heat.phase == "racing" then
            r.t0 = r.t0 or r.n
            if r.n >= r.t0 + 600 and r.n < r.t0 + 600 + LIFT then
              a = { steer = a.steer, throttle = false, slide = false }
            end
          end
          acts[slot] = a
        end
        game.acts = acts
        local before = {}
        for i, wr in ipairs(s.heat.world.riders) do before[i] = wr.laps.lapStart end
        game:simStep()
        r.last = acts
        r.closedNow = {}
        for i, wr in ipairs(s.heat.world.riders) do r.closedNow[i] = before[i] ~= wr.laps.lapStart end
      end
      return r
    end

    local function play(r)
      repeat
        r.tick()
        if r.n > 120 * 60 * 6 then error("heat did not finish") end
      until r.s.state ~= "heat"
    end

    it("the scenario really ends the heat on a tick that closes a watched rider's final lap", function()
      local r = rig()
      play(r)
      local h = r.s.heat
      expect.eq(r.s.state, "result")
      expect.eq(h.result.outcome, "finished")
      expect.eq(h.riders[4].finishOrder, 4, "slot 4 finishes last: its flag ends the heat")
      expect.eq(h.riders[3].finishOrder, 3)
      expect.truthy(r.closedNow[3], "slot 3 crosses the line on the terminal tick")
      expect.eq(h.world.riders[3].laps.lap, h.laps)
    end)

    it("the observer is fed the terminal heat -> result tick: its last tick is the heat's last tick", function()
      local r = rig()
      play(r)
      expect.eq(r.app.obs.lastTick, r.s.heat.world.tick)
      expect.eq(r.app.obs.missed, false)
    end)

    it("a lap completed on the terminal tick is observed, clean and recorded", function()
      local r = rig()
      play(r)
      local h = r.s.heat
      local st = r.app.obs.riders[3]
      expect.eq(st.seenLap, h.laps, "the final lap crossing was seen")
      expect.eq(st.ok[h.laps], true, "and it counts as a clean lap")
      local laps = E.lapRecords(h, 3, r.app.obs, { humans = { [3] = true, [4] = true }, players = 2 })
      expect.eq(#laps, h.laps, "slot 3 has every lap of the heat, the terminal-tick one included")
    end)

    it("the hook runs after the session moved on to result and still gets the tick; a call that is no tick observes nothing", function()
      local r = rig()
      local seen = {}
      local hook = r.game.stepHook
      r.game.stepHook = function(events, sess)
        seen[#seen + 1] = { state = sess.state, events = events }
        hook(events, sess)
      end
      play(r)
      local last = seen[#seen]
      expect.eq(last.state, "result", "the hook runs after the session moved on to result")
      expect.truthy(last.events ~= nil, "and still gets the tick's events")
      -- a session that is NOT in a heat does not step: no events, nothing is observed
      local tick = r.app.obs.lastTick
      r.game:simStep()
      expect.eq(r.app.obs.lastTick, tick, "a call without a tick (Session.step returned nothing) observes nothing")
    end)

    it("records are still submitted exactly once, closing lap of the last finisher included", function()
      local r = rig()
      play(r)
      local s, h = r.s, r.s.heat
      local records = Records.new({ fs = Memfs.new(), now = function() return 1700000000 end }):load()
      local rec = Recorder.new({ records = records, stadiumId = s.track.def.id,
        actionOf = function(slot) return r.last[slot] end,
        ctx = function()
          return { demo = false, devUsed = false, handedOver = {}, humans = { [3] = true, [4] = true }, players = 2 }
        end })
      rec:begin(r.app.obs, { [3] = true, [4] = true })
      for _ = 1, 600 do rec:update(1 / 60, s, false) end
      rec:flush(s)
      rec:flush(s)
      expect.eq(rec.submissions, 1)
      expect.truthy(run_closing_ok(r.app.obs, 4, h.laps), "the last finisher's closing lap was measured")
      local n3, n4 = 0, 0
      for _, e in ipairs(E.collect(h, r.app.obs, rec.ctx())) do
        if e.kind == "lap" and e.slot == 3 then n3 = n3 + 1 end
        if e.kind == "lap" and e.slot == 4 then n4 = n4 + 1 end
      end
      expect.eq(n3, h.laps)
      expect.eq(n4, h.laps)
    end)
  end)
end
