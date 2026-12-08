local Heat = require("src.sim.heat")
local World = require("src.sim.world")
local Params = require("src.sim.params")
local Rules = require("src.sim.rules")
local Track = require("src.sim.track")
local Bike = require("src.sim.bike")

local track = Track.build(require("tracks.classic"))
local HZ = World.HZ

local COLORS = { "red", "blue", "white", "yellow" }

local function newHeat(profile, opts)
  opts = opts or {}
  local prof = Params.loadProfile(profile or "simulation")
  local riders = {}
  for i = 1, opts.n or 4 do
    riders[i] = { id = "r" .. i, color = COLORS[i], slot = i, gate = opts.gates and opts.gates[i] or i,
      human = true }
  end
  return Heat.new({
    track = track, params = Params.build(prof), rules = Rules.build(prof, opts.rules),
    seed = opts.seed or 5, riders = riders,
  })
end

local NEUTRAL = { steer = 0, throttle = false, slide = false }

-- actions: function(h, i) -> action, run until phase `phase` (or max ticks)
local function runUntil(h, fn, pred, maxTicks)
  local n = 0
  while not pred(h) and n < (maxTicks or HZ * 60) do
    local acts = {}
    for i = 1, #h.riders do acts[i] = fn and fn(h, i) or NEUTRAL end
    Heat.step(h, acts)
    n = n + 1
  end
  return n
end

local function untilPhase(name) return function(h) return h.phase == name end end

local function codes(h)
  local t = {}
  for _, d in ipairs(h.decisions) do t[#t + 1] = d.code end
  return table.concat(t, ",")
end

-- Simulation rider holding clutch + revs until the tape is up, then releasing B
local function clutchStart(releaseDelay)
  return function(h, _)
    local rel = h.raceStartTick and (h.world.tick - h.raceStartTick) or -1
    local released = rel >= releaseDelay
    local a = { steer = 0, throttle = true, slide = not released }
    if h.phase == "racing" or h.phase == "finishing" then a.slide = rel < releaseDelay end
    return a
  end
end

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("heat start sequence", function()
    it("runs grid, ready, tape delay, racing in order with a seeded random delay", function()
      local seen, last = {}, nil
      local h = newHeat("simulation")
      runUntil(h, nil, function(hh)
        if hh.phase ~= last then seen[#seen + 1] = hh.phase; last = hh.phase end
        return hh.phase == "racing"
      end)
      expect.eq(table.concat(seen, ">"), "grid>ready>tape>racing")
      local st = h.rules.start
      local waited = (h.world.tick) / HZ
      expect.between(waited, st.grid_time + st.ready_time + st.delay_min, st.grid_time + st.ready_time + st.delay_max + 0.1)
      -- same seed -> same delay; another seed -> usually another one
      local h2 = newHeat("simulation")
      runUntil(h2, nil, untilPhase("racing"))
      expect.eq(h2.world.tick, h.world.tick)
      local h3 = newHeat("simulation", { seed = 99 })
      runUntil(h3, nil, untilPhase("racing"))
      expect.truthy(h3.world.tick ~= h.world.tick, "different seed, different delay")
    end)

    it("lines the riders up on four gates behind the tape, same distance from it", function()
      local h = newHeat("simulation")
      local ds, dd = {}, {}
      for i = 1, 4 do
        ds[i] = h.world.riders[i].bike.d
        dd[i] = Heat.tapeClearance(h, i)
      end
      for i = 2, 4 do
        expect.gt(ds[i], ds[i - 1] + 1.0, "gates are spread across the track")
        expect.near(dd[i], dd[1], 1e-3, "same clearance to the tape")
      end
      expect.near(dd[1], h.rules.start.tape_clear, 1e-3)
    end)

    it("revving on the clutch is legal: no decision, bike does not move", function()
      for _, profile in ipairs({ "simulation", "arcade" }) do
        local h = newHeat(profile)
        runUntil(h, function() return { steer = 0, throttle = true, slide = true } end, untilPhase("racing"))
        local rr = h.world.riders[1]
        expect.eq(#h.decisions, 0, profile .. ": " .. codes(h))
        expect.lt(math.abs(rr.dist - h.riders[1].dist0), 0.01, "did not move")
        expect.gt(rr.bike.revs, 0.9, "revs built up")
      end
    end)

    it("Simulation: A alone before the tape is a false start; first one = warning + restart", function()
      local h = newHeat("simulation")
      runUntil(h, function(_, i) return i == 2 and { steer = 0, throttle = true, slide = false } or NEUTRAL end,
        function(hh) return hh.restarts == 1 end, HZ * 30)
      expect.eq(h.restarts, 1)
      expect.eq(h.decisions[1].code, "FALSE_START")
      expect.eq(h.decisions[1].rider, 2)
      expect.eq(h.riders[2].warnings, 1)
      expect.eq(h.riders[2].falseStarts, 1)
      expect.eq(h.phase, "grid", "back on the grid")
      expect.truthy(not h.riders[2].excluded)
    end)

    it("Simulation: a repeated false start excludes the rider; he stays out after the restart", function()
      local h = newHeat("simulation")
      local fn = function(_, i) return i == 2 and { steer = 0, throttle = true, slide = false } or NEUTRAL end
      runUntil(h, fn, function(hh) return hh.restarts == 2 end, HZ * 60)
      expect.truthy(h.riders[2].excluded, "excluded: " .. codes(h))
      expect.eq(h.riders[2].falseStarts, 2)
      expect.truthy(h.world.riders[2].out, "removed from the track")
      expect.eq(h.riders[2].warnings, 1, "warning kept")
    end)

    it("Arcade: first false start restarts, a repeat only costs a time penalty (no restart)", function()
      local h = newHeat("arcade")
      -- arcade A-only is an automatic clutch, so release B early instead: hold B, let go before the tape
      local fn = function(hh, i)
        if i ~= 3 then return NEUTRAL end
        if hh.phase == "tape" and hh.phaseTick > 10 then return { steer = 0, throttle = true, slide = false } end
        return { steer = 0, throttle = true, slide = true }
      end
      runUntil(h, fn, function(hh) return hh.restarts == 1 end, HZ * 30)
      expect.eq(h.decisions[1].code, "FALSE_START")
      runUntil(h, fn, untilPhase("racing"), HZ * 30)
      expect.eq(h.restarts, 1, "no second restart in Arcade")
      expect.eq(h.riders[3].penalty, h.rules.referee.false_start_penalty)
      expect.truthy(not h.riders[3].excluded)
    end)

    it("tape contact: Simulation excludes, Arcade penalises", function()
      for profile, expected in pairs({ simulation = "exclusion", arcade = "penalty" }) do
        local h = newHeat(profile, { rules = { start = { false_move = 5 } } })
        -- Simulation: drive early; Arcade: release the clutch early
        local fn = function(hh, i)
          if i ~= 1 then return NEUTRAL end
          if profile == "arcade" and hh.phase ~= "grid" then
            return { steer = 0, throttle = true, slide = hh.phaseTick < 3 }
          end
          return { steer = 0, throttle = true, slide = false }
        end
        if profile == "arcade" then
          -- arcade holds A-only automatically; to touch the tape a rider must release B early
          fn = function(hh, i)
            if i ~= 1 then return NEUTRAL end
            return { steer = 0, throttle = true, slide = hh.phase ~= "tape" or hh.phaseTick < 2 }
          end
        end
        runUntil(h, fn, function(hh) return hh.phase == "racing" or #hh.decisions > 0 end, HZ * 30)
        local d = h.decisions[1]
        expect.truthy(d, profile .. " got a decision")
        expect.eq(d.code, "TAPE_CONTACT", profile)
        if expected == "exclusion" then expect.truthy(h.riders[1].excluded) else
          expect.gt(h.riders[1].penalty, 0)
          expect.truthy(not h.riders[1].excluded)
        end
      end
    end)
  end)

  describe("launch", function()
    local function distAfter(profile, fn, seconds)
      local h = newHeat(profile, { n = 1 })
      runUntil(h, fn, untilPhase("racing"))
      local t0 = h.world.tick
      local d0 = h.world.riders[1].dist
      runUntil(h, fn, function(hh) return hh.world.tick - t0 >= seconds * HZ end)
      return h.world.riders[1].dist - d0, h
    end

    it("Simulation: well-timed clutch release beats a cold start by a clear margin", function()
      -- good: hold B+A with revs in the sweet spot, release B at the tape
      local pulse = function(h, _)
        local b = h.world.riders[1].bike
        local racing = h.phase == "racing"
        if racing then return { steer = 0, throttle = true, slide = false } end
        local want = b.revs < 0.8
        return { steer = 0, throttle = want, slide = true }
      end
      local cold = function(h, _)
        if h.phase == "racing" then return { steer = 0, throttle = true, slide = false } end
        return { steer = 0, throttle = false, slide = true } -- clutch held, no revs
      end
      local good = distAfter("simulation", pulse, 2.0)
      local bad = distAfter("simulation", cold, 2.0)
      expect.gt(good - bad, 0.8, "good launch is clearly ahead after 2 s")
    end)

    it("limiter launch (revs held at max) is worse than the sweet spot", function()
      local limiter = function(h, _)
        if h.phase == "racing" then return { steer = 0, throttle = true, slide = false } end
        return { steer = 0, throttle = true, slide = true }
      end
      local sweet = function(h, _)
        local b = h.world.riders[1].bike
        if h.phase == "racing" then return { steer = 0, throttle = true, slide = false } end
        return { steer = 0, throttle = b.revs < 0.8, slide = true }
      end
      expect.gt(distAfter("simulation", sweet, 2.0), distAfter("simulation", limiter, 2.0))
    end)

    it("Arcade: A alone launches automatically with an average launch", function()
      local autoFn = function(h, _) return { steer = 0, throttle = true, slide = false } end
      local d = distAfter("arcade", autoFn, 2.0)
      local perfect = function(h, _)
        local b = h.world.riders[1].bike
        if h.phase == "racing" then return { steer = 0, throttle = true, slide = false } end
        return { steer = 0, throttle = b.revs < 0.8, slide = true }
      end
      local dp = distAfter("arcade", perfect, 2.0)
      expect.gt(d, 6, "moves off")
      expect.gt(dp, d, "a good clutch launch still beats the automatic one")
    end)

    it("B stays a clutch until released; no slide right after launch", function()
      local h = newHeat("simulation", { n = 1 })
      local hold = clutchStart(HZ * 0.5)
      runUntil(h, hold, untilPhase("racing"))
      local b = h.world.riders[1].bike
      runUntil(h, function() return { steer = 1, throttle = true, slide = true } end,
        function(hh) return hh.world.tick - hh.raceStartTick > HZ * 0.3 end)
      expect.truthy(b.clutch, "B held = still on the clutch")
      expect.lt(b.speed, 0.01)
      -- release B, then press it again immediately (button bounce): must not slide yet
      local sawSlide = false
      local t0 = h.world.tick
      runUntil(h, function(hh)
        local since = hh.world.tick - t0
        return { steer = 1, throttle = true, slide = since > 5 } -- B released for 5 ticks, then pressed
      end, function(hh)
        if hh.world.riders[1].bike.slideHeld then sawSlide = true end
        return hh.world.tick - t0 >= HZ * 0.5
      end)
      expect.truthy(not sawSlide, "no slide inside the lockout")
      -- after the lockout a fresh press slides
      runUntil(h, function() return { steer = 1, throttle = true, slide = true } end,
        function(hh) return hh.world.riders[1].bike.slideHeld or hh.world.tick - t0 > HZ * 2 end)
      expect.truthy(h.world.riders[1].bike.slideHeld, "slide works after the lockout")
    end)

    it("holding B through the whole lockout keeps the slide locked until it is released once", function()
      local h = newHeat("simulation", { n = 1 })
      -- hold B from the start and never let go, tape up, auto_release is off in Simulation
      runUntil(h, function() return { steer = 0, throttle = true, slide = true } end,
        function(hh) return hh.phase == "racing" and hh.world.tick - hh.raceStartTick > HZ * 2 end)
      expect.truthy(h.world.riders[1].bike.clutch, "Simulation: B held = clutch held, bike stays")
    end)

    it("Arcade frees the clutch if B is still held after auto_release", function()
      local h = newHeat("arcade", { n = 1 })
      runUntil(h, function() return { steer = 0, throttle = true, slide = true } end,
        function(hh) return hh.phase == "racing" and hh.world.tick - hh.raceStartTick > HZ * 1.5 end)
      local b = h.world.riders[1].bike
      expect.gt(b.speed, 2, "moving off after the automatic release")
      expect.truthy(not b.slideHeld, "and still not sliding while B is held")
    end)
  end)

  describe("finish and classification", function()
    -- Put the heat into racing with riders near the finish line, all moving at v.
    local function nearFinish(profile, gaps, v)
      local h = newHeat(profile, { n = #gaps })
      runUntil(h, nil, untilPhase("racing"))
      local w = h.world
      local target = h.laps * track.length
      for i, gap in ipairs(gaps) do
        local s = (track.length - 3 + gap) % track.length
        World.placeRider(w, i, s, 1 + i * 1.4)
        local b = w.riders[i].bike
        b.vx, b.vy = math.cos(b.heading) * v, math.sin(b.heading) * v
        b.speed = v
        w.riders[i].dist = target - 3 + gap
        w.riders[i].prevDist = w.riders[i].dist
        h.riders[i].released = true
        h.riders[i].releaseTick = w.tick
        w.riders[i].invMass = 1
        local fx = b.x + math.cos(b.heading) * h.params.cg_front
        local fy = b.y + math.sin(b.heading) * h.params.cg_front
        local fs, _, idx = Track.project(track, fx, fy, nil)
        w.riders[i].fS, w.riders[i].fIdx = fs, idx
      end
      return h
    end
    local function ride(h)
      return function(hh, i)
        return { steer = 0, throttle = true, slide = false }
      end
    end

    it("orders a close finish correctly with sub-tick times", function()
      -- rider 2 is 4 mm ahead of rider 1: well inside one tick (v * dt = 8 cm)
      local h = nearFinish("arcade", { 0, 0.004, -0.2, -0.5 }, 10)
      runUntil(h, ride(h), function(hh) return hh.phase == "done" end, HZ * 10)
      local e = h.result.entries
      expect.eq(e[1].rider, 2)
      expect.eq(e[2].rider, 1)
      expect.lt(e[1].rawTime, e[2].rawTime)
      expect.between(e[2].rawTime - e[1].rawTime, 0.0002, 0.002, "difference is sub-tick")
      expect.eq(h.result.outcome, "finished")
    end)

    it("awards 3-2-1-0 and re-sorts for time penalties", function()
      local h = nearFinish("arcade", { 0.3, 0.1, -0.3, -0.7 }, 10)
      h.riders[1].penalty = 3 -- rider 1 crosses first but is penalised
      runUntil(h, ride(h), function(hh) return hh.phase == "done" end, HZ * 10)
      local e = h.result.entries
      expect.eq(e[1].rider, 2); expect.eq(e[1].points, 3)
      expect.eq(e[4].rider, 1); expect.eq(e[4].points, 0)
      expect.eq(e[2].points, 2); expect.eq(e[3].points, 1)
    end)

    it("excluded riders score nothing and rank last", function()
      local h = nearFinish("arcade", { 0.3, 0.1, -0.3, -0.7 }, 10)
      Heat.apply(h, { code = "EXCLUDED", rider = 1, title = "EXCLUDED", effect = { exclude = true } })
      runUntil(h, ride(h), function(hh) return hh.phase == "done" end, HZ * 10)
      local e = h.result.entries
      expect.eq(e[1].rider, 2); expect.eq(e[1].points, 3)
      expect.eq(e[4].rider, 1); expect.eq(e[4].points, 0)
      expect.truthy(e[4].excluded)
      expect.eq(e[3].points, 1)
    end)

    it("counts laps individually", function()
      local h = nearFinish("arcade", { 0, 0, 0, 0 }, 10)
      h.world.riders[2].dist = 1.5 * track.length
      h.world.riders[3].dist = 2.2 * track.length
      expect.eq(Heat.lapsDone(h, 2), 1)
      expect.eq(Heat.lapOf(h, 2), 2)
      expect.eq(Heat.lapsDone(h, 3), 2)
      expect.eq(Heat.lapOf(h, 3), 3)
      expect.eq(Heat.lapOf(h, 1), 4)
    end)

    it("riders far behind are classified by distance after the finish grace", function()
      local h = nearFinish("arcade", { 0, -500, -520, -540 }, 10)
      -- the three others sit still
      local idle = function(_, i) return { steer = 0, throttle = i == 1, slide = false } end
      for i = 2, 4 do h.world.riders[i].bike.vx, h.world.riders[i].bike.vy = 0, 0 end
      runUntil(h, idle, function(hh) return hh.phase == "done" end, HZ * 40)
      expect.eq(h.result.outcome, "finished")
      local e = h.result.entries
      expect.eq(e[1].rider, 1)
      expect.truthy(e[1].finished and not e[2].finished)
      expect.eq(e[2].points, 2)
    end)

    it("heat with nobody finishing at the timeout is void and scores nothing", function()
      local h = newHeat("arcade", { rules = { race = { timeout = 4 } } })
      runUntil(h, nil, untilPhase("done"), HZ * 40)
      expect.eq(h.result.outcome, "void")
      for _, e in ipairs(h.result.entries) do expect.eq(e.points, 0) end
    end)

    it("a heat with every rider excluded is void", function()
      local h = newHeat("arcade")
      runUntil(h, nil, untilPhase("racing"))
      for i = 1, 4 do
        Heat.apply(h, { code = "EXCLUDED", rider = i, title = "EXCLUDED", effect = { exclude = true } })
      end
      runUntil(h, nil, untilPhase("done"), HZ * 5)
      expect.eq(h.result.outcome, "void")
    end)

    it("one eligible rider left rides on and scores if he finishes", function()
      local h = nearFinish("arcade", { 0.3, 0, 0, 0 }, 10)
      for i = 2, 4 do Heat.apply(h, { code = "EXCLUDED", rider = i, title = "EXCLUDED", effect = { exclude = true } }) end
      runUntil(h, ride(h), untilPhase("done"), HZ * 10)
      expect.eq(h.result.outcome, "finished")
      expect.eq(h.result.entries[1].rider, 1)
      expect.eq(h.result.entries[1].points, 3)
    end)
  end)

  describe("stoppages and the restart cap", function()
    it("Simulation: a serious fall stops the heat and it restarts with everyone", function()
      local h = newHeat("simulation")
      runUntil(h, nil, untilPhase("racing"))
      local Crash = require("src.sim.crash")
      runUntil(h, clutchStart(0), function(hh) return hh.world.tick - hh.raceStartTick > HZ * 2 end)
      Crash.fall(h.world, 3, "fence", nil, 20) -- serious
      runUntil(h, nil, function(hh) return hh.phase == "grid" end, HZ * 10)
      expect.eq(h.restarts, 1)
      expect.truthy(codes(h):find("RACE_STOPPED", 1, true), codes(h))
      expect.truthy(codes(h):find("RESTART", 1, true))
      for i = 1, 4 do expect.truthy(not h.world.riders[i].fall, "everybody is back on their feet") end
    end)

    it("Arcade never stops the heat for a crash", function()
      local h = newHeat("arcade")
      runUntil(h, nil, untilPhase("racing"))
      local Crash = require("src.sim.crash")
      runUntil(h, clutchStart(0), function(hh) return hh.world.tick - hh.raceStartTick > HZ * 2 end)
      Crash.fall(h.world, 3, "fence", nil, 20)
      runUntil(h, nil, function(hh) return hh.world.tick - hh.raceStartTick > HZ * 4 end)
      expect.eq(h.restarts, 0)
      expect.eq(h.phase, "racing")
    end)

    it("after two restarts a third serious incident ends the heat classified by distance", function()
      local h = newHeat("simulation")
      local Crash = require("src.sim.crash")
      for n = 1, 3 do
        runUntil(h, nil, untilPhase("racing"))
        runUntil(h, clutchStart(0), function(hh) return hh.world.tick - hh.raceStartTick > HZ * 2.5 end)
        h.world.riders[2].dist = h.world.riders[2].dist + 5 -- rider 2 leads
        Crash.fall(h.world, 3, "fence", nil, 20)
        runUntil(h, nil, function(hh) return hh.phase == "grid" or hh.phase == "done" end, HZ * 10)
        if n < 3 then expect.eq(h.phase, "grid") end
      end
      expect.eq(h.phase, "done")
      expect.eq(h.result.outcome, "classified")
      expect.eq(h.result.restarts, 2)
      expect.eq(h.result.entries[1].rider, 2, "leader at the stop wins")
      expect.eq(h.result.entries[1].points, 3)
    end)

    it("warnings and exclusions survive a restart of the same heat", function()
      local h = newHeat("simulation")
      h.riders[4].warnings = 1
      Heat.apply(h, { code = "EXCLUDED", rider = 2, title = "EXCLUDED", effect = { exclude = true } })
      h.riders[1].penalty = 3
      Heat.stop(h, "test")
      runUntil(h, nil, function(hh) return hh.phase == "grid" end, HZ * 10)
      expect.eq(h.riders[4].warnings, 1)
      expect.truthy(h.riders[2].excluded and h.world.riders[2].out)
      expect.eq(h.riders[1].penalty, 3)
      expect.eq(Heat.eligibleCount(h), 3)
    end)
  end)
end
