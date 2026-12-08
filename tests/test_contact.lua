local World = require("src.sim.world")
local Params = require("src.sim.params")
local Rules = require("src.sim.rules")
local Track = require("src.sim.track")
local Bike = require("src.sim.bike")
local serialize = require("src.core.serialize")

local track = Track.build(require("tracks.classic"))

local function newWorld(profile, n)
  local riders = {}
  local colors = { "red", "blue", "white", "yellow" }
  for i = 1, n or 4 do riders[i] = { id = "r" .. i, color = colors[i] } end
  local prof = Params.loadProfile(profile or "arcade")
  return World.new({ track = track, params = Params.build(prof), rules = Rules.build(prof), riders = riders })
end

-- place rider i at (s, d) with speed v along the track
local function put(w, i, s, d, v)
  World.placeRider(w, i, s, d)
  local b = w.riders[i].bike
  b.vx, b.vy = math.cos(b.heading) * v, math.sin(b.heading) * v
  b.speed = v
  b.throttle = 1
end

local function coast(w, ticks, inputs)
  local evs = {}
  for _ = 1, ticks do
    local e = World.step(w, inputs or {})
    for _, ev in ipairs(e) do evs[#evs + 1] = ev end
  end
  return evs
end

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("rider contact", function()
    it("pushes overlapping bikes apart without NaNs", function()
      local w = newWorld("arcade", 2)
      put(w, 1, 20, 3.0, 8)
      put(w, 2, 20, 3.3, 8) -- 0.3 m apart sideways: capsules overlap
      coast(w, 120)
      local a, b = w.riders[1].bike, w.riders[2].bike
      for _, v in ipairs({ a.x, a.y, b.x, b.y, a.vx, b.vy }) do expect.finite(v) end
      expect.gt(math.abs(a.d - b.d), 0.55, "separated")
    end)

    it("produces evidence: closing speed and where each bike was hit", function()
      local w = newWorld("arcade", 2)
      put(w, 1, 20, 3.5, 12)    -- behind, faster
      put(w, 2, 22.2, 3.5, 6)   -- ahead, slower: rear-end contact
      local evs = coast(w, 60)
      local c
      for _, ev in ipairs(evs) do if ev.type == "contact" and ev.closing > 1 then c = ev break end end
      expect.truthy(c, "contact event")
      expect.near(c.closing, 6, 2.0, "closing speed ~ speed difference")
      expect.gt(math.abs(c.nt), 0.8, "contact is along the track")
      expect.gt(c.ta, 0.65, "A hits with its front")
      expect.lt(c.tb, 0.35, "B is hit at its rear")
      expect.eq(c.a, 1); expect.eq(c.b, 2)
    end)

    it("side by side at equal speed is not a crash", function()
      for _, profile in ipairs({ "arcade", "simulation" }) do
        local w = newWorld(profile, 2)
        put(w, 1, 20, 3.0, 10)
        put(w, 2, 20, 3.6, 10)
        coast(w, 240)
        expect.truthy(not w.riders[1].fall and not w.riders[2].fall, profile)
      end
    end)
  end)

  describe("crashes", function()
    it("a hard rear-end contact makes the bike behind fall; a gentle one does not", function()
      local w = newWorld("simulation", 2)
      put(w, 1, 20, 3.5, 14)
      put(w, 2, 22.2, 3.5, 4)
      local evs = coast(w, 60)
      local fell
      for _, ev in ipairs(evs) do if ev.type == "fall" then fell = ev end end
      expect.truthy(fell, "fall event")
      expect.eq(fell.rider, 1, "the rider behind falls")
      expect.eq(fell.cause, "contact")
      expect.eq(fell.by, 2)

      local w2 = newWorld("simulation", 2)
      put(w2, 1, 20, 3.5, 9)
      put(w2, 2, 22.2, 3.5, 8)
      local evs2 = coast(w2, 60)
      for _, ev in ipairs(evs2) do expect.truthy(ev.type ~= "fall", "no fall for a gentle touch") end
    end)

    it("Arcade tolerates more than Simulation", function()
      local function falls(profile)
        local w = newWorld(profile, 2)
        put(w, 1, 20, 3.5, 11)
        put(w, 2, 22.2, 3.5, 5.5) -- 5.5 m/s closing
        local n = 0
        for _, ev in ipairs(coast(w, 60)) do if ev.type == "fall" then n = n + 1 end end
        return n
      end
      expect.gt(falls("simulation"), falls("arcade"))
    end)

    it("a fallen bike slides to a halt, lies as an obstacle, gets up and rides again", function()
      local w = newWorld("arcade", 1)
      put(w, 1, 20, 3.5, 14)
      Crash = require("src.sim.crash")
      Crash.fall(w, 1, "slide", nil, 5)
      local r = w.riders[1]
      expect.truthy(r.fall)
      coast(w, 120 * 2)
      expect.lt(r.bike.speed, 0.05, "stopped within 2 s")
      expect.truthy(r.fall and not r.ghost or r.ghost, "state")
      local rules = w.rules.crash
      coast(w, math.floor((rules.recover_time - 2) * 120) + 20)
      expect.truthy(not r.fall, "riding again")
      expect.truthy(r.ghost or r.grace > 0, "protected after getting up")
      -- facing along the track again
      expect.near(math.cos(r.bike.heading - Track.headingAt(track, r.bike.s)), 1, 0.01)
    end)

    it("a recovered rider cannot fall again immediately", function()
      local w = newWorld("arcade", 1)
      local Crash = require("src.sim.crash")
      Crash.fall(w, 1, "slide", nil, 5)
      coast(w, math.floor(w.rules.crash.recover_time * 120) + 10)
      expect.truthy(not w.riders[1].fall)
      expect.eq(Crash.fall(w, 1, "slide", nil, 5), false)
    end)

    it("a chain of falls is capped (chain_max)", function()
      local w = newWorld("simulation", 4)
      local Crash = require("src.sim.crash")
      local n = 0
      for i = 1, 4 do
        put(w, i, 20 + i, 1 + i, 8)
        if Crash.fall(w, i, "contact", nil, 8) then n = n + 1 end
      end
      expect.eq(n, w.rules.crash.chain_max)
      expect.truthy(not w.riders[4].fall, "fourth only shaken")
    end)

    it("falling at a fence needs real impact speed", function()
      local w = newWorld("simulation", 1)
      -- ride into the outer fence at a shallow angle (slow) -> no fall
      put(w, 1, 20, 6, 8)
      local b = w.riders[1].bike
      b.vx, b.vy = b.vx, b.vy - 3
      coast(w, 30)
      expect.truthy(not w.riders[1].fall)
    end)

    it("fallen bikes block others only while solid, ghosts pass through", function()
      local w = newWorld("arcade", 2)
      local Crash = require("src.sim.crash")
      put(w, 1, 30, 3.5, 0)
      Crash.fall(w, 1, "slide", nil, 5)
      put(w, 2, 26, 3.5, 6)
      local evs = coast(w, 120)
      local hit = false
      for _, ev in ipairs(evs) do if ev.type == "contact" then hit = true end end
      expect.truthy(hit, "lying bike is an obstacle")
      -- once it is up (ghost) there are no contacts
      local w2 = newWorld("arcade", 2)
      put(w2, 1, 30, 3.5, 0)
      Crash.fall(w2, 1, "slide", nil, 5)
      coast(w2, math.floor(w2.rules.crash.solid_time * 120) + 5)
      expect.truthy(w2.riders[1].ghost, "getting up = ghost")
      put(w2, 2, 26, 3.5, 6)
      local evs2 = coast(w2, 60)
      for _, ev in ipairs(evs2) do expect.truthy(ev.type ~= "contact", "no contact with ghost") end
    end)
  end)

  describe("four riders", function()
    it("track the order by race distance and individual progress", function()
      local w = newWorld("arcade", 4)
      for i = 1, 4 do put(w, i, 10 + i * 3, 1 + i, 10) end
      coast(w, 5)
      local order = World.order(w)
      expect.eq(order[1], 4); expect.eq(order[4], 1)
      expect.gt(w.riders[4].dist, w.riders[1].dist)
    end)

    it("distance is continuous across the start line", function()
      local w = newWorld("arcade", 1)
      put(w, 1, track.length - 3, 3.5, 12)
      local before = w.riders[1].dist
      coast(w, 120)
      expect.gt(w.riders[1].dist, before + 10)
      expect.lt(w.riders[1].dist - before, 20)
    end)

    it("is deterministic with four riders in contact", function()
      local function run()
        local w = newWorld("simulation", 4)
        for i = 1, 4 do put(w, i, 20 + i * 1.2, 2 + i * 0.5, 9 + i) end
        local inp = {}
        for i = 1, 4 do inp[i] = { steer = i % 2 == 0 and 1 or -1, throttle = true, slide = false } end
        coast(w, 600, inp)
        return serialize.hash(serialize.dump(World.snapshot(w)))
      end
      expect.eq(run(), run())
    end)
  end)
end
