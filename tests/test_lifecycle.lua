-- Session lifecycle regression tests (G1 acceptance defect P1-01).
--
-- P1-01: a stop before the tape (a false start) puts the heat in the "stopped" phase while
-- heat.raceStartTick is still nil. The AI start logic treated every phase other than
-- grid/ready/tape as "racing" and subtracted the nil race clock. Nothing in the suite combined a
-- human who can cause a start-side stop with AI riders, and the all-AI simulators never
-- false-start, so the crash was reachable only from the real game.
--
-- These tests play the same loop the game plays (step while "heat", advance on the other
-- screens) with human riders that misbehave at the start, for every human/AI combination.
local Session = require("src.app.session")
local Heat = require("src.sim.heat")
local Racer = require("src.ai.racer")
local World = require("src.sim.world")
local rng = require("src.core.rng")

local HZ = World.HZ
local PROFILES = { "arcade", "simulation" }

-- All 16 sets of human slots: {}, {1}, {2}, {1,2}, ... {1,2,3,4}.
local function humanSets()
  local sets = {}
  for mask = 0, 15 do
    local set = {}
    for slot = 1, 4 do
      if math.floor(mask / 2 ^ (slot - 1)) % 2 == 1 then set[#set + 1] = slot end
    end
    sets[#sets + 1] = set
  end
  return sets
end

local function label(set)
  return "humans {" .. table.concat(set, ",") .. "}"
end

-- Human behaviours: the action of a human for the current tick of heat h.
local BEHAVIOURS = {
  -- never touches anything
  idle = function() return { steer = 0, throttle = false, slide = false } end,
  -- A held from the very beginning (a player still holding the button that dismissed the
  -- previous screen): Simulation = a false start, Arcade = automatic clutch
  gas = function() return { steer = 0, throttle = true, slide = false } end,
  -- clutch (B) held with the throttle open, then B let go while the tape is still down:
  -- a false start in both profiles
  creep = function(h)
    local early = h.phase == "ready" and h.phaseTick > 10
    return { steer = 0, throttle = true, slide = not early and h.phase ~= "tape" and h.phase ~= "racing" }
  end,
}

local function actionsFor(s, behaviour)
  local acts = {}
  for slot = 1, 4 do
    if s.human[slot] then acts[slot] = BEHAVIOURS[behaviour](s.heat) end
  end
  return acts
end

local function newSession(profile, humans, heats, extra)
  local o = { profile = profile, humans = humans, heats = heats, seed = 7, rulesOverride = { laps = 1 } }
  for k, v in pairs(extra or {}) do o[k] = v end
  return Session.new(o)
end

-- Plays the session like Game:update does until `stopState` is reached (default "final").
local function play(s, behaviour, stopState)
  local rec = { stoppedBeforeTape = 0 }
  local guard = 0
  local wasStopped = false
  while s.state ~= (stopState or "final") do
    if s.state == "heat" then
      local h = s.heat
      local stopped = h.phase == "stopped" and h.raceStartTick == nil
      if stopped and not wasStopped then rec.stoppedBeforeTape = rec.stoppedBeforeTape + 1 end
      wasStopped = stopped
      Session.step(s, actionsFor(s, behaviour))
      guard = guard + 1
      if guard > HZ * 60 * 30 then error("session did not leave the heat state") end
    else
      Session.advance(s)
      wasStopped = false
    end
  end
  return rec
end

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("lifecycle: AI start logic reads the race clock only while racing", function()
    it("every phase of a heat is steppable with AI riders, including a stop before the tape", function()
      for _, profile in ipairs(PROFILES) do
        local s = newSession(profile, { 1 }, 1)
        local h = s.heat
        local guard = 0
        while h.phase ~= "ready" do
          Session.step(s, nil)
          guard = guard + 1
          if guard > HZ * 20 then error("never ready") end
        end
        Heat.stop(h, "test")
        expect.eq(h.phase, "stopped")
        expect.eq(h.raceStartTick, nil, "a stop before the tape has no race clock")
        for slot = 2, 4 do
          local a = Racer.act(s.ais[slot], h, slot)
          expect.eq(a.throttle, false, profile .. ": an AI holds still while the heat is stopped")
          expect.eq(a.slide, false)
          expect.eq(a.steer, 0)
        end
        -- through the red-flag pause, the restart and on to racing
        guard = 0
        while h.phase ~= "racing" do
          Session.step(s, nil)
          guard = guard + 1
          if guard > HZ * 30 then error("never raced after the restart") end
        end
        expect.eq(h.startNo, 2, "the heat was restarted")
        expect.truthy(h.raceStartTick ~= nil)
      end
    end)

    it("a controller lost during a red flag before the tape: the AI that takes over is safe too", function()
      for _, profile in ipairs(PROFILES) do
        local s = newSession(profile, { 1, 2 }, 1)
        local h = s.heat
        while h.phase ~= "tape" do Session.step(s, nil) end
        Heat.stop(h, "test")
        expect.eq(h.raceStartTick, nil)
        Session.handOverToAI(s, 2)
        for _ = 1, HZ * 4 do Session.step(s, nil) end -- through the pause, the restart, the grid
        expect.eq(h.startNo, 2)
        play(s, "idle", "result")
        expect.eq(s.state, "result")
      end
    end)

    it("an AI asked for an action once the heat is done does not fail and does not move", function()
      local s = newSession("arcade", {}, 1)
      play(s, "idle", "result")
      expect.eq(s.heat.phase, "done")
      for slot = 1, 4 do
        local a = Racer.act(s.ais[slot], s.heat, slot)
        expect.eq(a.throttle, false)
        expect.eq(a.slide, false)
      end
    end)
  end)

  describe("lifecycle: every human/AI combination, both profiles, starts gone wrong", function()
    for _, behaviour in ipairs({ "idle", "gas", "creep" }) do
      it("completes a competition with human behaviour '" .. behaviour .. "'", function()
        for _, profile in ipairs(PROFILES) do
          for _, humans in ipairs(humanSets()) do
            local s = newSession(profile, humans, 1)
            local ok, err = pcall(play, s, behaviour)
            if not ok then error(profile .. " " .. label(humans) .. " " .. behaviour .. ": " .. tostring(err), 0) end
            expect.eq(s.state, "final", profile .. " " .. label(humans))
            expect.eq(s.comp.played, 1)
          end
        end
      end)
    end

    it("the false-start path is exercised: a stop before the tape, then a clean restart", function()
      for _, profile in ipairs(PROFILES) do
        local s = newSession(profile, { 1 }, 1)
        local rec = play(s, "creep")
        expect.truthy(rec.stoppedBeforeTape >= 1, profile .. ": creeping caused a stop before the tape")
        expect.truthy(s.result.restarts >= 1, profile .. ": the heat was restarted")
        expect.eq(s.comp.played, 1, "a restarted heat is scored once")
      end
      -- Simulation: holding A alone is a false start; Arcade turns it into an automatic launch
      local sim = newSession("simulation", { 1 }, 1)
      expect.truthy(play(sim, "gas").stoppedBeforeTape >= 1, "simulation: A alone is a false start")
      local arc = newSession("arcade", { 1 }, 1)
      expect.eq(play(arc, "gas").stoppedBeforeTape, 0, "arcade: A alone launches normally")
    end)

    it("one human and three AI riders: false starts, restarts and consecutive heats", function()
      for _, profile in ipairs(PROFILES) do
        local s = newSession(profile, { 1 }, 4)
        play(s, "creep")
        expect.eq(s.comp.played, 4)
        for n = 1, 4 do expect.eq(s.comp.results[n].heat, n) end
      end
    end)

    it("the restart budget runs out without a crash and the heat is still scored once", function()
      for _, profile in ipairs(PROFILES) do
        local s = newSession(profile, { 1, 2, 3, 4 }, 1)
        play(s, "creep")
        expect.eq(s.comp.played, 1)
        expect.truthy(s.result.restarts <= s.rules.race.max_restarts)
      end
    end)
  end)

  describe("lifecycle: AI launch reaction timing", function()
    -- Plays on until every AI has launched in the current start (0.8 s after the tape).
    local function playToLaunch(s, behaviourFor)
      local guard = 0
      while true do
        local h = s.heat
        if h.phase == "racing" and h.raceStartTick and h.world.tick - h.raceStartTick > HZ * 0.8 then return end
        Session.step(s, actionsFor(s, behaviourFor(h)))
        guard = guard + 1
        if guard > HZ * 90 then error("no launch") end
      end
    end

    local function checkLaunches(s, what)
      local h = s.heat
      for slot = 1, 4 do
        if not s.human[slot] then
          local ai, hr = s.ais[slot], h.riders[slot]
          expect.truthy(hr.releaseTick, what .. ": AI " .. slot .. " launched")
          -- the clutch is let go exactly reactTicks after the tape rises
          expect.between(hr.releaseTick - h.raceStartTick - ai.reactTicks, 0, 1, what .. ": AI " .. slot)
          expect.between(ai.reactTicks / HZ, 0.05, 0.6, what .. ": a human-like reaction time")
        end
      end
    end

    it("an AI releases the clutch reactTicks after the tape rises on the first start", function()
      for _, profile in ipairs(PROFILES) do
        local s = newSession(profile, { 1 }, 1)
        playToLaunch(s, function() return "idle" end)
        checkLaunches(s, profile .. " first start")
      end
    end)

    it("the same holds after a false-start restart, with the reaction re-rolled for the new start", function()
      for _, profile in ipairs(PROFILES) do
        local s = newSession(profile, { 1 }, 1)
        local firstReact
        playToLaunch(s, function(h)
          if h.startNo == 1 then
            if s.ais[2].reactTicks then firstReact = s.ais[2].reactTicks end
            return "creep"
          end
          return "idle"
        end)
        expect.eq(s.heat.startNo, 2, profile .. ": the heat was restarted")
        expect.truthy(firstReact ~= nil, "the first start had a reaction time")
        checkLaunches(s, profile .. " restarted start")
      end
    end)

    it("heat 2 of a competition launches correctly too", function()
      for _, profile in ipairs(PROFILES) do
        local s = newSession(profile, { 1 }, 2)
        play(s, "idle", "standings")
        Session.advance(s)
        expect.eq(s.heatNo, 2)
        playToLaunch(s, function() return "idle" end)
        checkLaunches(s, profile .. " heat 2")
      end
    end)
  end)

  describe("lifecycle: competition screens", function()
    it("a single-heat competition ends after exactly one heat and stays on the final screen", function()
      for _, profile in ipairs(PROFILES) do
        for _, humans in ipairs({ { 1 }, {} }) do
          local s = newSession(profile, humans, 1)
          play(s, "idle", "result")
          expect.eq(s.comp.played, 1)
          expect.eq(Session.advance(s), "final", "result -> final, no standings and no second heat")
          local heat = s.heat
          -- the application keeps calling step/advance for as long as the screen stays up
          for _ = 1, 3000 do
            Session.step(s, actionsFor(s, "gas"))
            expect.eq(s.state, "final")
          end
          for _ = 1, 5 do expect.eq(Session.advance(s), "final") end
          expect.eq(s.heat, heat, "no extra heat is built after the competition")
          expect.eq(s.comp.played, 1)
          expect.truthy(#s.winners >= 1)
        end
      end
    end)

    it("Session.step is inert on the result and standings screens (AI included)", function()
      local s = newSession("simulation", { 1 }, 2)
      play(s, "creep", "result")
      local tick, heat = s.heat.world.tick, s.heat
      for _ = 1, 500 do Session.step(s, actionsFor(s, "gas")) end
      expect.eq(s.state, "result")
      expect.eq(s.heat.world.tick, tick, "the world does not advance on the result screen")
      Session.advance(s)
      expect.eq(s.state, "standings")
      for _ = 1, 500 do Session.step(s, actionsFor(s, "gas")) end
      expect.eq(s.heat, heat, "the next heat is built only by advance")
      expect.eq(s.heat.world.tick, tick)
      Session.advance(s)
      expect.eq(s.state, "heat")
      expect.truthy(s.heat ~= heat)
      expect.eq(s.heatNo, 2)
    end)

    it("a four-heat competition: fresh heat, AI controllers and race clock each time; gates rotate", function()
      for _, profile in ipairs(PROFILES) do
        local s = newSession(profile, { 1 }, 4)
        local gate1 = {}
        for n = 1, 4 do
          expect.eq(s.state, "heat")
          expect.eq(s.heatNo, n)
          expect.eq(s.heat.raceStartTick, nil, "heat " .. n .. " starts with no race clock")
          expect.eq(s.heat.phase, "grid")
          expect.eq(s.heat.startNo, 1)
          expect.eq(s.heat.restarts, 0)
          gate1[n] = s.heat.riders[1].gate
          for slot = 2, 4 do expect.eq(s.ais[slot].startNo, 0, "a new AI controller per heat") end
          play(s, "creep", "result")
          Session.advance(s)
          expect.eq(s.state, n < 4 and "standings" or "final")
          if n < 4 then Session.advance(s) end
        end
        expect.eq(s.comp.played, 4)
        expect.eq(table.concat(gate1, ","), "1,2,3,4", "slot 1 rides every gate once")
      end
    end)

    it("several competitions in one process behave identically (no state leaks between sessions)", function()
      local function fingerprint(profile)
        local s = newSession(profile, { 2 }, 3, { seed = 5 })
        play(s, "creep")
        local out = {}
        for slot = 1, 4 do out[slot] = s.comp.points[slot] .. "/" .. s.comp.wins[slot] end
        return table.concat(out, " ") .. " restarts=" .. s.comp.results[1].result.restarts
      end
      for _, profile in ipairs(PROFILES) do
        local first = fingerprint(profile)
        for _ = 1, 3 do expect.eq(fingerprint(profile), first, profile) end
      end
    end)
  end)

  describe("lifecycle: race state is initialised in every heat phase", function()
    -- Human inputs change at random moments; the invariants below must hold on every tick of
    -- every phase. A nil race field read in some rarely visited phase would raise here.
    it("random human inputs never break the heat state machine", function()
      local sets = humanSets()
      for _, profile in ipairs(PROFILES) do
        for seed = 1, 16 do
          local r = rng.new(seed * 31)
          local s = newSession(profile, sets[(seed * 5) % 15 + 2], 2, { seed = seed })
          local act = { steer = 0, throttle = false, slide = false }
          local guard = 0
          while s.state ~= "final" do
            if s.state == "heat" then
              if rng.next(r) < 0.02 then
                act = { steer = math.floor(rng.next(r) * 3) - 1, throttle = rng.next(r) < 0.7,
                  slide = rng.next(r) < 0.4 }
              end
              local acts = {}
              for slot = 1, 4 do if s.human[slot] then acts[slot] = act end end
              Session.step(s, acts)
              local h = s.heat
              if h.phase == "racing" or h.phase == "finishing" then
                expect.truthy(h.raceStartTick ~= nil, "racing without a race clock")
              elseif h.phase == "grid" or h.phase == "ready" or h.phase == "tape" then
                expect.eq(h.raceStartTick, nil, "race clock set before the tape")
              end
              guard = guard + 1
              if guard > HZ * 60 * 20 then error("did not finish") end
            else
              Session.advance(s)
            end
          end
        end
      end
    end)
  end)
end
