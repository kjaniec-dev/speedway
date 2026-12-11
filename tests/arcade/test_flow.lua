-- The P1-02 carry-over scenarios (tests/test_carryover.lua) replayed through the ARCADE flow: the real Router (fake
-- keyboard and pads), the real Nav and Machine, the real Session; only the integrator's glue is the rig. A button held
-- from a menu or screen into the next heat must not reach the bike; nothing a rider does deliberately is hidden.
local Rig = require("tests.arcade.rig")
local Config = require("config.arcade")

local A, B = "a", "b"
local PROFILES = { "arcade", "simulation" }

-- a configuration in which a motionless human is never handed over (heats are 1 lap and the rider just stands there)
local function patientConfig()
  local c = Config.copy(Config)
  c.heat.idle_warn, c.heat.idle_handover = 9000, 10000
  c.result.auto, c.standings.auto = 9000, 9000
  return c
end

local function newRig(profile, heats, extra)
  local o = { real = true, laps = 1, cfg = patientConfig(),
    setup = { competition = "custom", heats = heats or 2, profile = profile } }
  for k, v in pairs(extra or {}) do o[k] = v end
  return Rig.new(o)
end

local function h(r) return r.sess.real.heat end
local function p1(r) return h(r).riders[1] end

-- boot, join slot 1, MODE, OPTIONS; the A that starts the race is pressed and left held when `hold` is true
local function startRace(r, hold)
  r:run(1.0)
  r:tap(1, A)
  r:tap(1, A)
  r:tap(1, A)
  r:press(1, A)
  r:frame()
  assert(r.m.state == "race", "race not started")
  if not hold then
    r:release(1, A)
    r:frame()
  end
end

local function toState(r, st, maxSeconds)
  local ok = r:runUntil(function(x) return x.m.race.state == st end, maxSeconds or 200)
  assert(ok, "never reached " .. st)
end

-- Ride the start: script(h, t) sets the keys each frame; watch(acts) sees every simulated tick.
local function rideStart(r, script, frames)
  local seen = { throttle = 0, slide = 0, ticks = 0 }
  r.onTick = function(_, _, acts)
    seen.ticks = seen.ticks + 1
    if acts[1] and acts[1].throttle then seen.throttle = seen.throttle + 1 end
    if acts[1] and acts[1].slide then seen.slide = seen.slide + 1 end
  end
  for t = 1, frames do
    if h(r).phase == "racing" then break end
    script(h(r), t)
    r:frame()
  end
  r.onTick = nil
  return seen
end

local function cleanStart(r, hd)
  r:press(1, A)
  if hd.phase == "grid" or hd.phase == "ready" or hd.phase == "tape" then r:press(1, B) else r:release(1, B) end
end

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("arcade flow: P1-02 carry-over through menus, standings and rematch", function()
    it("the A that pressed START, still held, does not reach the bike of the first heat (both profiles)", function()
      for _, profile in ipairs(PROFILES) do
        local r = newRig(profile, 1)
        startRace(r, true)
        expect.eq(r.m.state, "race")
        -- A stays down for 0.5 s of the grid, is let go for a moment, then a clean start follows
        local script = function(hd, t)
          if t <= 30 then r:press(1, A); r:release(1, B)
          elseif t <= 36 then r:release(1, A); r:release(1, B)
          else cleanStart(r, hd) end
        end
        local seen = rideStart(r, script, 60 * 20)
        -- ticks while A was down before the release: no throttle at all
        expect.eq(p1(r).falseStarts, 0, profile)
        expect.eq(h(r).startNo, 1, profile)
        expect.eq(h(r).phase, "racing", profile)
        expect.truthy(seen.throttle > 0, "the later, deliberate A works")
      end
    end)

    it("A held from the standings into the next heat is latched in both profiles; no false start", function()
      for _, profile in ipairs(PROFILES) do
        local r = newRig(profile, 2)
        startRace(r, false)
        toState(r, "result")
        r:run(1.0)
        r:tap(1, A)
        expect.eq(r.m.race.state, "standings", profile)
        r:run(1.0)
        r:press(1, A) -- dismisses the standings and is held on
        r:frame()
        expect.eq(r.sess.real.state, "heat", profile)
        expect.eq(r.sess.real.heatNo, 2)
        local heldThrottle = false
        r.onTick = function(_, _, acts) if acts[1].throttle then heldThrottle = true end end
        r:run(0.5)
        r.onTick = nil
        expect.truthy(not heldThrottle, profile .. ": the carried-over A never reached the bike")
        local script = function(hd, t)
          if t <= 6 then r:release(1, A); r:release(1, B) else cleanStart(r, hd) end
        end
        rideStart(r, script, 60 * 20)
        expect.eq(p1(r).falseStarts, 0, profile)
        expect.eq(h(r).startNo, 1, profile)
        expect.eq(h(r).phase, "racing", profile)
      end
    end)

    it("without the latch the same carried-over A is a false start in Simulation (the scenario can fail)", function()
      local r = newRig("simulation", 2)
      startRace(r, false)
      toState(r, "result")
      r:run(1.0)
      r:tap(1, A)
      r:run(1.0)
      r.router.requireRelease = function() end -- the pre-fix behaviour
      r:press(1, A)
      r:frame()
      local script = function() r:press(1, A); r:release(1, B) end -- A without the clutch through ready
      rideStart(r, script, 60 * 20)
      expect.truthy(p1(r).falseStarts >= 1 or h(r).startNo > 1, "A without the clutch is a false start")
    end)

    it("an A held through the standings AND the whole start never acts and is never accused", function()
      for _, profile in ipairs({ "simulation" }) do
        local r = newRig(profile, 2)
        startRace(r, false)
        toState(r, "result")
        r:run(1.0)
        r:tap(1, A)
        r:run(1.0)
        r:press(1, A)
        r:frame()
        rideStart(r, function() r:press(1, A); r:release(1, B) end, 60 * 8)
        expect.eq(p1(r).falseStarts, 0, profile)
        expect.eq(h(r).startNo, 1, profile)
      end
    end)

    it("B held from the screens is not a clutch (Arcade: no silent switch to the manual clutch), and works once let go", function()
      local r = newRig("arcade", 2)
      startRace(r, false)
      toState(r, "result")
      r:run(1.0)
      r:tap(1, A)
      r:run(1.0)
      r:press(1, B)
      r:press(1, A)
      r:frame()
      local usedB = false
      r.onTick = function(_, _, acts) if acts[1].slide or p1(r).usedB then usedB = true end end
      for _ = 1, 60 * 3 do
        r:press(1, A)
        r:press(1, B)
        r:frame()
      end
      r.onTick = nil
      expect.truthy(not usedB, "a carried-over B must not select the manual clutch")
      expect.eq(p1(r).falseStarts, 0)
      r:release(1, B)
      r:frame()
      r:press(1, B)
      local slid = false
      r.onTick = function(_, _, acts) if acts[1].slide then slid = true end end
      r:frame()
      r.onTick = nil
      expect.truthy(slid, "B works after a release")
    end)

    it("the rematch: the A that chose RACE AGAIN, still held, is protected the same way (Simulation: A alone is a false start)", function()
      for _, profile in ipairs({ "simulation" }) do
        local r = newRig(profile, 1)
        startRace(r, false)
        toState(r, "result")
        r:run(1.0)
        r:tap(1, A)
        r:frame()
        expect.eq(r.m.state, "podium", profile)
        r:run(1.4)
        r:tap(1, A)
        expect.eq(r.m.state, "rematch", profile)
        r:press(1, A) -- RACE AGAIN, held
        r:frame()
        expect.eq(r.m.state, "race", profile)
        expect.eq(r:cmds("newSession")[2].reason, "rematch")
        local script = function(hd, t)
          if t <= 30 then r:press(1, A); r:release(1, B)
          elseif t <= 36 then r:release(1, A); r:release(1, B)
          else cleanStart(r, hd) end
        end
        local seen = rideStart(r, script, 60 * 20)
        expect.eq(p1(r).falseStarts, 0, profile)
        expect.eq(h(r).startNo, 1, profile)
        expect.truthy(seen.throttle > 0)
      end
    end)

    it("deliberate violations stay detectable after a carried-over press (the machine hides nothing)", function()
      -- Simulation: let go, then rev with A and no clutch = false start
      local r = newRig("simulation", 2)
      startRace(r, false)
      toState(r, "result")
      r:run(1.0)
      r:tap(1, A)
      r:run(1.0)
      r:press(1, A)
      r:frame()
      local script = function(hd, t)
        if t <= 20 then r:release(1, A); r:release(1, B)
        elseif hd.phase == "grid" then r:release(1, A); r:press(1, B)
        else r:press(1, A); r:release(1, B) end
      end
      rideStart(r, script, 60 * 20)
      expect.truthy(p1(r).falseStarts >= 1, "simulation: moving without the clutch is a false start")
      -- Arcade: B let go early while the tape is down
      for _, profile in ipairs({ "arcade" }) do
        local r2 = newRig(profile, 2)
        startRace(r2, false)
        toState(r2, "result")
        r2:run(1.0)
        r2:tap(1, A)
        r2:run(1.0)
        r2:press(1, A)
        r2:frame()
        local script2 = function(hd, t)
          if t <= 20 then r2:release(1, A); r2:release(1, B)
          else
            r2:press(1, A)
            if hd.phase == "grid" or (hd.phase == "ready" and hd.phaseTick <= 10) then r2:press(1, B) else r2:release(1, B) end
          end
        end
        rideStart(r2, script2, 60 * 20)
        expect.truthy(p1(r2).falseStarts >= 1, profile .. ": letting the clutch go early is a false start")
      end
    end)

    it("legitimate preparation is unchanged: A + B on the grid, revving, no input delay", function()
      for _, profile in ipairs(PROFILES) do
        local r = newRig(profile, 1)
        startRace(r, false) -- nothing is held: the latch must not delay anything
        local revved = false
        r.onTick = function(_, _, acts)
          local hd = h(r)
          if (hd.phase == "grid" or hd.phase == "ready") and acts[1].throttle and acts[1].slide then revved = true end
        end
        for _ = 1, 60 * 20 do
          if h(r).phase == "racing" then break end
          cleanStart(r, h(r))
          r:frame()
        end
        r.onTick = nil
        expect.truthy(revved, profile .. ": clutch + throttle revving works")
        expect.eq(p1(r).falseStarts, 0)
        expect.eq(h(r).phase, "racing")
      end
    end)

    it("two players: only the seat that was holding a button at the transition is latched", function()
      local r = Rig.new({ heatRacing = 3, setup = { competition = "custom", heats = 2, profile = "simulation" } })
      r:run(1.0)
      r:tap(1, A)
      r:tap(2, A)
      r:tap(1, A)
      r:tap(1, A)
      r:tap(1, A)
      expect.eq(r.m.state, "race")
      expect.truthy(r:runUntil(function(x) return x.m.race.state == "result" end, 30))
      r:run(1.0)
      r:tap(2, A)
      r:run(1.0)
      r:press(1, A)
      r:press(1, B)
      r:frame() -- seat 1 dismisses the standings with A and B down
      expect.eq(r.sess.state, "heat")
      expect.eq(r.sess.heatNo, 2)
      r:press(2, A) -- seat 2 presses A after the transition
      local a1, a2 = r.router:action(1), r.router:action(2)
      expect.truthy(not a1.throttle and not a1.slide, "seat 1 is latched")
      expect.truthy(a2.throttle, "seat 2 acts at once")
      r:release(1, A)
      r:frame()
      r:press(1, A)
      expect.truthy(r.router:action(1).throttle, "and seat 1 acts after a release")
    end)

    it("a pause that ends in the grid (pad replugged) latches a button held at that moment", function()
      local r = newRig("simulation", 1)
      r:plug(1)
      r:plug(2)
      r:run(1.0)
      r:tap(1, A)
      r:tap(2, A)
      r:tap(1, A)
      r:tap(1, A)
      r:tap(1, A)
      expect.eq(r.m.state, "race")
      r:run(0.3)
      expect.eq(h(r).phase, "grid")
      r:unplug(2)
      r:run(0.3)
      expect.truthy(r.m.paused)
      r:press(1, A)
      r:replug(2)
      r:frame()
      expect.eq(r.m.paused, false)
      r:frame()
      expect.truthy(not r.router:action(1).throttle, "the A held at the resume is latched")
      r:release(1, A)
      r:frame()
      r:press(1, A)
      expect.truthy(r.router:action(1).throttle, "a fresh press works")
    end)
  end)

  describe("arcade flow: the other policy paths on a real Session", function()
    it("the attract demo is a real AI-only session that ends by itself with no human and no record flag", function()
      local r = newRig("arcade", 1)
      r:run(1.0)
      expect.truthy(r:runUntil(function(x) return x.m.page == "demo" end, 15, 0.05))
      local s = r.sess.real
      for slot = 1, 4 do expect.eq(s.human[slot], false) end
      expect.truthy(r:runUntil(function(x) return x.m.page == "records" end, 80, 0.1))
      expect.eq(r.sess, nil)
      expect.eq(r:cmds("endSession")[1].reason, "demoDone")
      expect.eq(r:cmds("endSession")[1].noRecords, true)
    end)

    it("an idle seat is handed to the AI through the real Session, the other human keeps the race", function()
      local cfg = Config.scale(Config, 0.1) -- idle 2 s warn, 3 s hand-over
      local r = Rig.new({ real = true, laps = 1, cfg = cfg, setup = { competition = "quick" } })
      r:run(0.2)
      r:tap(1, A)
      r:tap(2, A)
      r:tap(1, A)
      r:tap(1, A)
      r:tap(1, A)
      expect.eq(r.m.state, "race")
      r:press(2, A)
      r:run(11.0)
      local s = r.sess.real
      expect.eq(s.human[1], false)
      expect.eq(s.human[2], true)
      expect.eq(s.comp.slots[1].human, false)
      expect.eq(r.m.session.handedOver[1], true)
      expect.eq(r.m.state, "race")
      expect.eq(s.state, "heat")
    end)
  end)
end
