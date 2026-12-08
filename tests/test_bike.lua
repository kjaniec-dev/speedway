local World = require("src.sim.world")
local Params = require("src.sim.params")
local Bike = require("src.sim.bike")
local Track = require("src.sim.track")
local LineBot = require("src.ai.linebot")
local rng = require("src.core.rng")

local track = Track.build(require("tracks.classic"))

local function newWorld(profile, overrides)
  return World.new({ track = track, params = Params.build(Params.loadProfile(profile or "arcade"), overrides) })
end

local function run(w, ticks, input, each)
  for _ = 1, ticks do
    World.step(w, { input })
    if each then each(w.riders[1].bike) end
  end
end

-- Drive with the test bot (full throttle) until the first bend starts.
local function toBendEntry(w)
  local bot = LineBot.new({ u = 0.5 })
  local b = w.riders[1].bike
  local guard = 0
  while not (b.s > 10 and track.curv[b.trackIdx] > 0) do
    local a = LineBot.act(bot, w, 1)
    a.throttle = true
    World.step(w, { a })
    guard = guard + 1
    assert(guard < 120 * 20, "never reached the bend")
  end
  return b
end

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  for _, profile in ipairs({ "arcade", "simulation" }) do
    describe("bike physics [" .. profile .. "]", function()
      it("accelerates from a standstill and tops out", function()
        local w = newWorld(profile)
        local b = w.riders[1].bike
        local prev = 0
        run(w, 120, { steer = 0, throttle = true })
        expect.between(b.speed, 4, 9, "speed after 1 s")
        run(w, 120 * 2, { steer = 0, throttle = true }, function(bk)
          expect.truthy(bk.speed >= prev - 1e-9, "speed must rise monotonically on a straight")
          prev = bk.speed
        end)
        -- terminal speed on a long imaginary straight: integrate a free bike
        local free = Bike.new(0, 0, 0)
        local p = w.params
        local big = Track.build({ id = "long", straight_width = 20, start = { edge = 4, at = 0.5 },
          kerb = { { x = 500, y = -50, r = 50, w = 20 }, { x = 500, y = 50, r = 50, w = 20 },
                   { x = -500, y = 50, r = 50, w = 20 }, { x = -500, y = -50, r = 50, w = 20 } } })
        Bike.place(free, big, 10, 10)
        local sf = require("src.sim.surface").new(big)
        for _ = 1, 120 * 12 do Bike.step(free, { steer = 0, throttle = true }, p, World.DT, big, sf) end
        expect.between(free.speed, 14, 22, "top speed")
      end)

      it("has no brakes: off-throttle decelerates naturally and never reverses", function()
        local w = newWorld(profile)
        local b = w.riders[1].bike
        run(w, 120 * 2, { steer = 0, throttle = true })
        local v0 = b.speed
        run(w, 60, { steer = 0, throttle = false })
        expect.lt(b.speed, v0)
        expect.gt(b.speed, v0 * 0.5, "coasting is gradual, not a brake")
        local prev = b.speed
        run(w, 120 * 15, { steer = 0, throttle = false }, function(bk)
          expect.truthy(bk.speed <= prev + 1e-9, "never speeds up without throttle")
          local fwd = bk.vx * math.cos(bk.heading) + bk.vy * math.sin(bk.heading)
          expect.truthy(fwd >= -1e-6, "never rolls backwards")
          prev = bk.speed
        end)
        expect.lt(b.speed, 0.5, "comes to rest")
      end)

      it("turns tighter at low speed than at high speed", function()
        local function radiusAt(speedTarget)
          local w = newWorld(profile)
          local b = w.riders[1].bike
          Bike.place(b, track, 40, 3)
          local h = b.heading
          b.vx, b.vy = math.cos(h) * speedTarget, math.sin(h) * speedTarget
          run(w, 30, { steer = 1, throttle = false })
          return b.speed / math.max(1e-3, math.abs(b.yawRate))
        end
        expect.lt(radiusAt(4), radiusAt(14))
      end)

      it("slides through a bend under throttle while still moving forward", function()
        local w = newWorld(profile)
        local b = toBendEntry(w)
        local s0 = b.s
        local maxBeta = 0
        for k = 1, 120 * 2 do
          -- hold left, feather the throttle (75% duty) like a rider holding a slide
          World.step(w, { { steer = 1, throttle = (k % 24) < 18 } })
          maxBeta = math.max(maxBeta, math.abs(b.beta))
          local heading = b.heading
          local vel = math.atan2(b.vy, b.vx)
          expect.truthy(math.cos(heading - vel) > 0.2, "slide stays controlled (no spin)")
        end
        expect.gt(math.deg(maxBeta), 8, "visible slide angle")
        expect.gt(b.s - s0, 15, "keeps progressing along the bend")
        expect.between(b.u, -0.2, 1.0, "stays on the racing surface")
      end)

      it("recovers grip after the slide when the rider straightens up", function()
        local w = newWorld(profile)
        local b = toBendEntry(w)
        run(w, 120, { steer = 1, throttle = true })
        local beta0 = math.abs(b.beta)
        local best = math.huge
        run(w, 90, { steer = 0, throttle = false }, function(bk)
          best = math.min(best, math.abs(bk.beta))
        end)
        expect.lt(best, math.max(math.rad(3), beta0 * 0.4), "slip angle recovers within 0.75 s")
      end)

      it("cannot leave the track through the fence or the inner barrier", function()
        for _, dir in ipairs({ -1, 1 }) do
          local w = newWorld(profile)
          local b = w.riders[1].bike
          local hits = 0
          run(w, 120 * 6, { steer = dir, throttle = true }, function(bk)
            expect.truthy(bk.d <= bk.width + 1e-6, "outside the fence")
            expect.truthy(bk.d >= -track.infield - 1e-6, "through the inner barrier")
            if bk.impact > 0 then hits = hits + 1 end
          end)
          expect.truthy(b.impactTotal >= 0)
        end
      end)

      it("loses speed on a fence impact", function()
        local w = newWorld(profile)
        local b = w.riders[1].bike
        Bike.place(b, track, 20, 4)
        local h = b.heading - 0.6 -- aim outwards (right of travel)
        b.heading = h
        b.vx, b.vy = math.cos(h) * 14, math.sin(h) * 14
        local before = 14
        local hit = false
        run(w, 120, { steer = 0, throttle = false }, function(bk)
          if bk.impact > 0 then hit = true end
        end)
        expect.truthy(hit, "expected a fence impact")
        expect.lt(b.speed, before * 0.8)
      end)

      it("stays numerically stable under random inputs", function()
        local w = newWorld(profile)
        local b = w.riders[1].bike
        local r = rng.new(99)
        local input = { steer = 0, throttle = false, slide = false }
        for k = 1, 120 * 60 do
          if k % 7 == 0 then
            input = { steer = rng.int(r, -1, 1), throttle = rng.next(r) < 0.7, slide = rng.next(r) < 0.2 }
          end
          World.step(w, { input })
        end
        for _, v in ipairs({ b.x, b.y, b.vx, b.vy, b.heading, b.yawRate, b.beta }) do expect.finite(v) end
        expect.lt(b.speed, 30)
      end)
    end)
  end

  describe("params", function()
    it("profiles only override known parameters", function()
      local a = Params.build(Params.loadProfile("arcade"))
      local s = Params.build(Params.loadProfile("simulation"))
      for k in pairs(a) do expect.truthy(s[k] ~= nil, k) end
      expect.truthy(a.steer_assist > s.steer_assist, "simulation has less assist")
      expect.errors(function() Params.build(nil, { not_a_param = 1 }) end, "unknown")
    end)

    it("supports every slide mode", function()
      for _, mode in ipairs(Params.SLIDE_MODES) do
        local w = newWorld("arcade", { slide_mode = mode })
        toBendEntry(w)
        run(w, 120, { steer = 1, throttle = true, slide = true })
        expect.finite(w.riders[1].bike.speed)
      end
    end)
  end)
end
