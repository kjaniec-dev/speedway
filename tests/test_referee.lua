local Referee = require("src.sim.referee")
local Heat = require("src.sim.heat")
local World = require("src.sim.world")
local Params = require("src.sim.params")
local Rules = require("src.sim.rules")
local Track = require("src.sim.track")

local track = Track.build(require("tracks.classic"))
local HZ = World.HZ
local LEN = track.length

local function rulesFor(profile) return Rules.build(Params.loadProfile(profile)) end

-- evidence record builder: A is behind/inside as given
local function ev(o)
  local e = {
    type = "contact", a = 1, b = 2, closing = 6, nt = 0, nn = 1,
    vtA = 10, vtB = 10, vnA = 0, vnB = 0, sA = 50, sB = 50, dA = 3, dB = 3.8,
    ta = 1, tb = 0.5,
  }
  for k, v in pairs(o) do e[k] = v end
  return e
end

local COLORS = { "red", "blue", "white", "yellow" }
local function newHeat(profile, opts)
  opts = opts or {}
  local prof = Params.loadProfile(profile)
  local riders = {}
  for i = 1, 4 do riders[i] = { id = "r" .. i, color = COLORS[i], slot = i, gate = i, human = true } end
  return Heat.new({ track = track, params = Params.build(prof), rules = Rules.build(prof, opts.rules),
    seed = 3, riders = riders })
end

local function race(h)
  while h.phase ~= "racing" do Heat.step(h, nil) end
  while h.tape.state ~= "up" do Heat.step(h, nil) end -- tape is gone: no tape contact possible
  for i = 1, 4 do h.riders[i].released, h.riders[i].releaseTick = true, h.world.tick end
end

local function put(h, i, s, d, v)
  World.placeRider(h.world, i, s, d)
  local b = h.world.riders[i].bike
  b.vx, b.vy = math.cos(b.heading) * v, math.sin(b.heading) * v
  b.speed, b.throttle = v, 1
end

local function has(h, code, rider)
  for _, d in ipairs(h.decisions) do
    if d.code == code and (rider == nil or d.rider == rider) then return d end
  end
  return nil
end

local function runTicks(h, n, act)
  local a = {}
  for i = 1, 4 do a[i] = act or { steer = 0, throttle = true, slide = false } end
  for _ = 1, n do Heat.step(h, a) end
end

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("referee: who is responsible", function()
    local rules = rulesFor("simulation")

    it("ignores slow contact", function()
      local r = Referee.assessContact(ev({ nt = 0.9, nn = 0.1, sA = 48, sB = 50, closing = 2 }), rules, LEN)
      expect.eq(r.kind, "none")
    end)

    it("rear contact: the rider behind is responsible", function()
      local r = Referee.assessContact(ev({ nt = 0.95, nn = 0.1, sA = 48, sB = 50, dA = 3.8, dB = 3.9 }), rules, LEN)
      expect.eq(r.kind, "clear"); expect.eq(r.at, 1)
      local r2 = Referee.assessContact(ev({ nt = -0.95, nn = 0.1, sA = 50, sB = 48, dA = 3.8, dB = 3.9 }), rules, LEN)
      expect.eq(r2.kind, "clear"); expect.eq(r2.at, 2, "B is behind now")
    end)

    it("the rider in front who moves across into the line of the one behind is responsible", function()
      -- A behind, B ahead and further out, B moving inwards (towards A's side) at 2 m/s
      local r = Referee.assessContact(ev({ nt = 0.8, nn = 0.5, sA = 48, sB = 50, dA = 3, dB = 3.6,
        vnA = 0, vnB = -2.0 }), rules, LEN)
      expect.eq(r.kind, "clear"); expect.eq(r.at, 2); expect.eq(r.why, "moved across")
    end)

    it("side contact: the rider who steered into the other is responsible", function()
      -- A is inside, B outside; A moves out at 2 m/s, B holds its line
      local r = Referee.assessContact(ev({ nt = 0.1, nn = 0.99, dA = 3, dB = 3.7, vnA = 2.0, vnB = 0 }), rules, LEN)
      expect.eq(r.kind, "clear"); expect.eq(r.at, 1)
      -- the other way round
      local r2 = Referee.assessContact(ev({ nt = 0.1, nn = 0.99, dA = 3, dB = 3.7, vnA = 0, vnB = -2.0 }), rules, LEN)
      expect.eq(r2.kind, "clear"); expect.eq(r2.at, 2)
    end)

    it("both closing in = racing incident, nobody is blamed", function()
      local r = Referee.assessContact(ev({ nt = 0.1, nn = 0.99, dA = 3, dB = 3.7, vnA = 1.6, vnB = -1.5 }), rules, LEN)
      expect.eq(r.kind, "ambiguous")
      local r2 = Referee.assessContact(ev({ nt = 0.1, nn = 0.99, dA = 3, dB = 3.7, vnA = 0, vnB = 0 }), rules, LEN)
      expect.eq(r2.kind, "ambiguous", "nobody steered: ambiguous")
    end)

    it("works across the start line (s wraps)", function()
      local r = Referee.assessContact(ev({ nt = 0.95, nn = 0.1, sA = LEN - 1, sB = 1 }), rules, LEN)
      expect.eq(r.kind, "clear"); expect.eq(r.at, 1, "A at the end of the lap is behind B just past the line")
    end)
  end)

  describe("referee: decisions in a running heat", function()
    local function rearEnd(profile, closingSpeed)
      local h = newHeat(profile)
      race(h)
      put(h, 1, 20, 3.5, closingSpeed + 4)
      put(h, 2, 22.6, 3.5, 4)
      put(h, 3, 90, 2, 0); put(h, 4, 100, 5, 0)
      runTicks(h, 100)
      return h
    end

    it("Simulation: hard rear contact = CRASH, the rider behind is warned (first fault), no exclusion", function()
      local h = rearEnd("simulation", 8)
      expect.truthy(has(h, "CRASH", 1), "crash shown")
      local w = has(h, "WARNING", 1)
      expect.truthy(w, "rider behind warned")
      expect.eq(h.riders[1].warnings, 1)
      expect.truthy(not h.riders[1].excluded)
      expect.truthy(not has(h, "WARNING", 2) and not has(h, "TIME_PENALTY", 2), "the rider in front is not blamed")
    end)

    it("a second fault becomes a time penalty (warnings_to_penalty)", function()
      local h = newHeat("simulation")
      race(h)
      h.riders[1].warnings = 1
      put(h, 1, 20, 3.5, 12)
      put(h, 2, 22.6, 3.5, 4)
      put(h, 3, 90, 2, 0); put(h, 4, 100, 5, 0)
      runTicks(h, 100)
      expect.truthy(has(h, "TIME_PENALTY", 1))
      expect.eq(h.riders[1].penalty, h.rules.referee.fault_penalty)
    end)

    it("Simulation: a dangerous crash (serious, high closing speed, clear fault) excludes for the heat only", function()
      local h = rearEnd("simulation", 13)
      expect.truthy(has(h, "EXCLUDED", 1), "excluded")
      expect.truthy(h.riders[1].excluded and h.world.riders[1].out)
      -- exclusion is per heat: the other riders are still eligible, the heat goes on or restarts
      expect.eq(Heat.eligibleCount(h), 3)
    end)

    it("Arcade: crashes are never punished with exclusion and never stop the heat", function()
      local h = rearEnd("arcade", 13)
      expect.truthy(not has(h, "EXCLUDED"))
      expect.truthy(not has(h, "RACE_STOPPED"))
      expect.eq(h.restarts, 0)
    end)

    it("Simulation: the serious crash stops the heat; restart keeps penalties", function()
      local h = rearEnd("simulation", 13)
      expect.truthy(has(h, "RACE_STOPPED"))
      runTicks(h, HZ * 4)
      expect.eq(h.restarts, 1)
      expect.truthy(h.riders[1].excluded, "exclusion kept through the restart")
      expect.truthy(h.world.riders[1].out)
    end)

    it("an ambiguous crash produces RACING_INCIDENT and no penalty", function()
      local h = newHeat("simulation")
      race(h)
      -- two riders side by side steer into each other hard (front wheels meet)
      put(h, 1, 20, 3.0, 10)
      put(h, 2, 20, 4.3, 10)
      put(h, 3, 90, 2, 0); put(h, 4, 100, 5, 0)
      local a = {}
      a[1] = { steer = -1, throttle = true, slide = false } -- towards the outside (right)
      a[2] = { steer = 1, throttle = true, slide = false }  -- towards the inside (left)
      a[3] = { steer = 0, throttle = false, slide = false }
      a[4] = { steer = 0, throttle = false, slide = false }
      for _ = 1, 150 do Heat.step(h, a) end
      expect.truthy(not has(h, "TIME_PENALTY") and not has(h, "EXCLUDED"), "no punishment without clear fault")
      expect.eq(h.riders[1].penalty + h.riders[2].penalty, 0)
    end)

    it("contact with a lying bike is nobody's fault", function()
      local h = newHeat("simulation")
      race(h)
      local Crash = require("src.sim.crash")
      put(h, 2, 40, 3.5, 0)
      Crash.fall(h.world, 2, "slide", nil, 5)
      put(h, 1, 30, 3.5, 12)
      put(h, 3, 90, 2, 0); put(h, 4, 100, 5, 0)
      runTicks(h, 150)
      expect.truthy(not has(h, "WARNING", 1) and not has(h, "TIME_PENALTY", 1) and not has(h, "EXCLUDED", 1))
    end)
  end)

  describe("referee: start offences", function()
    it("tape contact in the restart-cap case: no restart left, penalty/exclusion still applies", function()
      local h = newHeat("simulation", { rules = { race = { max_restarts = 0 } } })
      while h.phase ~= "tape" do Heat.step(h, nil) end
      local a = { { steer = 0, throttle = true, slide = false } }
      for _ = 1, 250 do Heat.step(h, a) end -- rider 1 drives off before the tape rises
      local d = has(h, "FALSE_START", 1) or has(h, "TAPE_CONTACT", 1)
      expect.truthy(d)
      expect.eq(h.restarts, 0, "no restart left")
      expect.gt(h.riders[1].penalty, 0, "so the first false start costs time instead")
    end)
  end)

  describe("referee: cutting and wrong way", function()
    it("gaining a place on the infield grass is a penalty (Arcade) / exclusion (Simulation)", function()
      for profile, _ in pairs({ arcade = true, simulation = true }) do
        local h = newHeat(profile)
        race(h)
        -- rider 1 starts behind rider 2, rides the infield grass strip past him, then rejoins
        put(h, 2, 62, 3, 5)
        put(h, 1, 52, -1.0, 12)
        put(h, 3, 120, 2, 0); put(h, 4, 130, 5, 0)
        local b = h.world.riders[1].bike
        local rejoined = false
        for _ = 1, 400 do
          local a = {}
          for i = 1, 4 do a[i] = { steer = 0, throttle = i == 1, slide = false } end
          if b.d > -0.5 then a[1].steer = 1 elseif b.d < -1.3 then a[1].steer = -1 end
          Heat.step(h, a)
          local ahead = h.world.riders[1].dist > h.world.riders[2].dist + 1
          if ahead and not rejoined and h.riders[1].grassM > h.rules.race.cut_grass_m then
            rejoined = true
            local x, y = Track.pointAt(track, b.s, 1.5)
            b.x, b.y = x, y -- back on the track
          end
          if has(h, "CUTTING", 1) then break end
        end
        expect.truthy(has(h, "CUTTING", 1), profile .. ": cutting recognised")
        if profile == "simulation" then expect.truthy(h.riders[1].excluded) else
          expect.gt(h.riders[1].penalty, 0)
          expect.truthy(not h.riders[1].excluded)
        end
      end
    end)

    it("riding the grass without gaining a place is not cutting", function()
      local h = newHeat("simulation")
      race(h)
      put(h, 2, 66, 3, 12)
      put(h, 1, 52, -1.0, 8)
      put(h, 3, 120, 2, 0); put(h, 4, 130, 5, 0)
      local b = h.world.riders[1].bike
      for n = 1, 300 do
        local a = {}
        for i = 1, 4 do a[i] = { steer = 0, throttle = i == 1, slide = false } end
        if b.d > -0.5 then a[1].steer = 1 elseif b.d < -1.3 then a[1].steer = -1 end
        if n == 150 then b.x, b.y = Track.pointAt(track, b.s, 1.5) end
        Heat.step(h, a)
      end
      expect.truthy(not has(h, "CUTTING", 1))
    end)

    it("wrong way: Arcade repositions, Simulation excludes", function()
      for profile, kind in pairs({ arcade = "reposition", simulation = "exclusion" }) do
        local h = newHeat(profile, { rules = { referee = { wrong_way_time = 0.4 } } })
        race(h)
        put(h, 3, 70, 3, 0); put(h, 4, 100, 5, 0); put(h, 2, 110, 2, 0)
        put(h, 1, 30, 3.5, 6)
        local b = h.world.riders[1].bike
        b.heading = b.heading + math.pi
        b.vx, b.vy = -b.vx, -b.vy
        local a = {}
        for i = 1, 4 do a[i] = { steer = 0, throttle = i == 1, slide = false } end
        for _ = 1, HZ * 8 do
          Heat.step(h, a)
          if has(h, "WRONG_WAY", 1) or has(h, "REPOSITION", 1) then break end
        end
        if kind == "exclusion" then
          expect.truthy(has(h, "WRONG_WAY", 1)); expect.truthy(h.riders[1].excluded)
        else
          expect.truthy(has(h, "REPOSITION", 1)); expect.truthy(not h.riders[1].excluded)
          local hb = h.world.riders[1].bike
          expect.gt(math.cos(hb.heading - Track.headingAt(track, hb.s)), 0.9, "facing the right way again")
        end
      end
    end)
  end)

  describe("AI heats terminate with a valid classification", function()
    local Harness = require("src.ai.harness")
    for _, profile in ipairs({ "arcade", "simulation" }) do
      it("12 mixed heats finish [" .. profile .. "]", function()
        local specs = {}
        for i, p in ipairs({ "technician", "aggressive", "inside", "outside" }) do
          specs[i] = { personality = p, difficulty = 0.3 + 0.2 * (i - 1) }
        end
        for n = 1, 12 do
          local gates = {}
          for s = 1, 4 do gates[s] = (s - 1 + n - 1) % 4 + 1 end
          local heat, st = Harness.run({ profile = profile, seed = 700 + n, gates = gates, riders = specs })
          expect.truthy(st.completed, "heat " .. n .. " reached the end")
          expect.truthy(heat.result, "has a result")
          expect.eq(#heat.result.entries, 4)
          local pts, finished = 0, 0
          for _, e in ipairs(heat.result.entries) do
            pts = pts + e.points
            if e.finished then finished = finished + 1 end
            expect.truthy(e.points >= 0 and e.points <= 3)
            if e.excluded then expect.eq(e.points, 0) end
          end
          expect.truthy(pts <= 6)
          expect.truthy(heat.result.time < 200)
          expect.truthy(finished >= 1 or heat.result.outcome ~= "finished")
        end
      end)
    end
  end)
end
