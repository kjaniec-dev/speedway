-- Input carryover regression tests (G1 native-run finding P1-02).
--
-- P1-02: a player who dismissed the final results screen (or the standings) by pressing A and
-- kept holding it started the next heat / the rematch with A already down: in Simulation a
-- false start. The router now latches A / B that are held at such a transition until they have
-- been let go once (per player and per device). These tests ride real heats through the real
-- router: the keyboard is faked, everything else is production code.
--
-- Also proven here: the latch never hides a deliberate violation. A rider who lets go and then
-- presses A without the clutch, or lets the clutch go early, is still caught.
local Session = require("src.app.session")
local Router = require("src.input.router")
local World = require("src.sim.world")

local HZ = World.HZ
local bindings = require("config.bindings")
local PROFILES = { "arcade", "simulation" }

local function newRig()
  local down = {}
  local backend = { keyDown = function(k) return down[k] == true end }
  return Router.new(bindings, backend), down
end

local function newSession(profile, humans, heats)
  return Session.new({ profile = profile, humans = humans, heats = heats or 2, seed = 7,
    rulesOverride = { laps = 1 } })
end

-- Ride the heat to its end with nobody touching anything, then through the screens, like the game
-- does (screens advance on a fresh press; here we just advance).
local function toNextHeat(s)
  local guard = 0
  while s.state == "heat" do
    Session.step(s, nil)
    guard = guard + 1
    if guard > HZ * 60 * 30 then error("heat never ended") end
  end
  Session.advance(s) -- result -> standings
  Session.advance(s) -- standings -> next heat
end

-- One tick of the real input path: read the router for every human slot and step the session.
local function tick(s, router, slots)
  local acts = {}
  for _, slot in ipairs(slots) do acts[slot] = router:action(slot) end
  Session.step(s, acts)
  return acts
end

-- Key names of player 1 (config/bindings.lua).
local A, B = "z", "x"

-- A proper manual start: clutch + throttle from the grid, clutch let go once the tape is up.
local function cleanStart(h, down)
  down[A] = true
  down[B] = h.phase == "grid" or h.phase == "ready" or h.phase == "tape"
end

local function rideStart(s, router, down, script, ticks, watch)
  local seen = { throttleWhileHeld = false }
  for t = 1, ticks do
    local h = s.heat
    if h.phase == "racing" then break end
    script(h, down, t)
    local acts = tick(s, router, { 1 })
    if watch then watch(acts[1], h, t, seen) end
  end
  return seen
end

local function p1(s) return s.heat.riders[1] end

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("input carryover between screens (P1-02)", function()
    it("A still held from the screens does not false-start the next heat, in either profile", function()
      for _, profile in ipairs(PROFILES) do
        local s = newSession(profile, { 1 })
        local router, down = newRig()
        toNextHeat(s)
        expect.eq(s.heatNo, 2)
        down[A] = true                       -- the button that dismissed the standings
        router:requireRelease()              -- what Game:startedHeat does
        -- the player keeps holding it for 0.5 s of the grid, lets go, then rides a clean start
        local script = function(h, d, t)
          if t <= HZ * 0.5 then d[A] = true; d[B] = false
          elseif t <= HZ * 0.6 then d[A] = false; d[B] = false
          else cleanStart(h, d) end
        end
        local watch = function(act, _, t, seen)
          if t <= HZ * 0.5 and act.throttle then seen.throttleWhileHeld = true end
        end
        local seen = rideStart(s, router, down, script, HZ * 20, watch)
        local seenHeldThrottle = seen.throttleWhileHeld
        expect.truthy(not seenHeldThrottle, profile .. ": the carried-over A never reached the bike")
        expect.eq(p1(s).falseStarts, 0, profile .. ": no false start")
        expect.eq(s.heat.startNo, 1, profile .. ": no restart")
        expect.eq(s.heat.phase, "racing")
      end
    end)

    it("without the latch the same carried-over A is a false start in Simulation (the test can fail)", function()
      local s = newSession("simulation", { 1 })
      local router, down = newRig()
      toNextHeat(s)
      down[A] = true
      -- no requireRelease: the pre-fix behaviour; A is held through ready/tape without the clutch
      local script = function(_, d) d[A] = true; d[B] = false end
      rideStart(s, router, down, script, HZ * 20)
      expect.truthy(p1(s).falseStarts >= 1 or s.heat.startNo > 1, "A without the clutch is a false start")
    end)

    it("a rider who holds A through the screens AND the whole start is never accused (it never acts)", function()
      for _, profile in ipairs(PROFILES) do
        local s = newSession(profile, { 1 })
        local router, down = newRig()
        toNextHeat(s)
        down[A] = true
        router:requireRelease()
        local script = function(_, d) d[A] = true; d[B] = false end
        rideStart(s, router, down, script, HZ * 8)
        expect.eq(p1(s).falseStarts, 0, profile)
        expect.eq(s.heat.startNo, 1, profile)
      end
    end)

    it("B held from the screens is not a clutch (Arcade: not a silent switch to the manual clutch)", function()
      local s = newSession("arcade", { 1 })
      local router, down = newRig()
      toNextHeat(s)
      down[B] = true
      router:requireRelease()
      local usedBWhileHeld = false
      local script = function(_, d) d[A] = true; d[B] = true end
      local watch = function(act, h) if act.slide or h.riders[1].usedB then usedBWhileHeld = true end end
      -- hold through grid, ready and the tape
      for _ = 1, HZ * 3 do
        script(s.heat, down)
        local acts = tick(s, router, { 1 })
        watch(acts[1], s.heat)
      end
      expect.truthy(not usedBWhileHeld, "a carried-over B must not select the manual clutch")
      expect.eq(p1(s).falseStarts, 0)
      -- let go and press B again: now it is a real input
      down[B] = false; tick(s, router, { 1 })
      down[B] = true
      local acts = tick(s, router, { 1 })
      expect.truthy(acts[1].slide, "B works after a release")
    end)

    it("an explicit rematch (a new session) is protected the same way", function()
      for _, profile in ipairs(PROFILES) do
        local old = newSession(profile, { 1 }, 1)
        while old.state == "heat" do Session.step(old, nil) end
        local router, down = newRig()
        down[A] = true                       -- pressed to start the rematch, still down
        local s = newSession(profile, { 1 }, 1)
        router:requireRelease()              -- what Game:newSession does
        local script = function(h, d)
          -- A (no clutch) is held into the READY phase, then let go and a proper start follows
          if h.phase == "grid" or (h.phase == "ready" and h.phaseTick < 30) then d[A] = true; d[B] = false
          elseif h.phase == "ready" and h.phaseTick < 40 then d[A] = false; d[B] = false
          else cleanStart(h, d) end
        end
        rideStart(s, router, down, script, HZ * 20)
        expect.eq(p1(s).falseStarts, 0, profile)
        expect.eq(s.heat.startNo, 1, profile)
      end
    end)

    it("deliberate violations stay detectable after a carried-over press", function()
      -- Simulation: let go, then rev with A and no clutch (A alone drives the bike) = false start
      do
        local s = newSession("simulation", { 1 })
        local router, down = newRig()
        toNextHeat(s)
        down[A] = true
        router:requireRelease()
        local script = function(h, d, t)
          if t <= 20 then d[A] = false; d[B] = false                 -- released: the latch ends
          elseif h.phase == "grid" then d[A] = false; d[B] = true     -- B on the grid
          else d[A] = true; d[B] = false end                          -- ready: A, no clutch
        end
        rideStart(s, router, down, script, HZ * 20)
        expect.truthy(p1(s).falseStarts >= 1, "simulation: moving without the clutch is a false start")
      end
      -- both profiles: B let go early while the tape is down = false start
      for _, profile in ipairs(PROFILES) do
        local s = newSession(profile, { 1 })
        local router, down = newRig()
        toNextHeat(s)
        down[A] = true
        router:requireRelease()
        local script = function(h, d, t)
          if t <= 20 then d[A] = false; d[B] = false
          else
            d[A] = true
            d[B] = h.phase == "grid" or (h.phase == "ready" and h.phaseTick <= 10) -- creeps early
          end
        end
        rideStart(s, router, down, script, HZ * 20)
        expect.truthy(p1(s).falseStarts >= 1, profile .. ": letting the clutch go early is a false start")
      end
    end)

    it("legitimate preparation is unchanged: A + B on the grid and revving before the tape", function()
      for _, profile in ipairs(PROFILES) do
        local s = newSession(profile, { 1 })
        local router, down = newRig()
        toNextHeat(s)
        router:requireRelease()              -- nothing held: the latch must not delay anything
        local revved = false
        local script = function(h, d) cleanStart(h, d) end
        local watch = function(act, h)
          if (h.phase == "grid" or h.phase == "ready") and act.throttle and act.slide then revved = true end
        end
        local firstTick
        for t = 1, HZ * 20 do
          if s.heat.phase == "racing" then break end
          script(s.heat, down)
          local acts = tick(s, router, { 1 })
          watch(acts[1], s.heat)
          firstTick = firstTick or (acts[1].throttle and t)
        end
        expect.eq(firstTick, 1, profile .. ": A acts on the very first tick (no input delay)")
        expect.truthy(revved, profile .. ": clutch + throttle revving works")
        expect.eq(p1(s).falseStarts, 0)
        expect.eq(s.heat.phase, "racing")
      end
    end)

    it("four players: only the players holding a button at the transition are latched", function()
      local s = newSession("simulation", { 1, 2, 3, 4 })
      local router, down = newRig()
      toNextHeat(s)
      down.z = true                          -- P1 holds A
      down.x = true                          -- P1 holds B too
      router:requireRelease()
      down.g = true                          -- P2 presses A after the transition
      down.n = true                          -- P3 presses A after the transition
      local acts = tick(s, router, { 1, 2, 3, 4 })
      expect.truthy(not acts[1].throttle and not acts[1].slide, "P1 is latched")
      expect.truthy(acts[2].throttle and acts[3].throttle, "P2 and P3 act at once")
      expect.truthy(not acts[4].throttle, "P4 never touched anything")
    end)
  end)
end
