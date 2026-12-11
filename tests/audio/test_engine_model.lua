-- Engine model properties: what rpm / load / gain / rasp do for the states the simulation produces.
local M = require("src.audio.engine_model")

local function run(m, inp, seconds, dt)
  dt = dt or 1 / 60
  for _ = 1, math.floor(seconds / dt + 0.5) do M.update(m, dt, inp) end
  return m
end

local function racing(speed, throttle)
  local i = M.blank()
  i.clutch, i.speed, i.throttle = false, speed, throttle
  return i
end

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("audio engine model", function()
    it("road rpm is monotone in speed and bounded by idle and the limiter", function()
      local last = -1
      for v = 0, 18, 1 do
        local r = M.roadRpm(v)
        expect.truthy(r >= last, "monotone at " .. v)
        expect.truthy(r >= M.PARAMS.idle and r <= M.PARAMS.limit * 1.25)
        last = r
      end
      -- steady full throttle at increasing speeds: the smoothed rpm rises with the speed
      local prev = 0
      for _, v in ipairs({ 6, 9, 12, 15 }) do
        local m = M.new()
        local inp = racing(v, 1)
        run(m, inp, 3)
        expect.gt(m.rpm, prev, "rpm at " .. v .. " m/s")
        prev = m.rpm
      end
    end)

    it("revs under the clutch: rpm follows the clutch revs up and down", function()
      local m = M.new()
      local inp = M.blank()
      inp.clutch = true
      run(m, inp, 1.0)
      expect.near(m.rpm, M.PARAMS.idle, 60)
      local prev = m.rpm
      for _, revs in ipairs({ 0.2, 0.5, 0.8, 1.0 }) do
        inp.revs, inp.throttle = revs, 1
        run(m, inp, 0.6)
        expect.gt(m.rpm, prev, "rpm rises with revs " .. revs)
        prev = m.rpm
      end
      expect.truthy(m.limiter, "on the limiter at full revs")
      expect.gt(m.rpm, M.PARAMS.limit * 0.97)
      -- letting go of the throttle: revs fall in the simulation, so does the rpm, and the load drops
      inp.revs, inp.throttle = 0.3, 0
      run(m, inp, 1.0)
      expect.lt(m.rpm, M.PARAMS.limit * 0.5)
      expect.truthy(m.load < 0.5)
    end)

    it("the rpm does not collapse when the clutch is dropped (launch slip), then follows the road speed", function()
      local m = M.new()
      local inp = M.blank()
      inp.clutch, inp.revs, inp.throttle = true, 0.85, 1
      run(m, inp, 1.5)
      local before = m.rpm
      inp.clutch, inp.revs, inp.speed, inp.launching, inp.spin, inp.gripUse = false, 0, 0.3, true, true, 1
      M.update(m, 1 / 60, inp)
      expect.truthy(m.released, "release edge reported once")
      M.update(m, 1 / 60, inp)
      expect.truthy(not m.released)
      -- 0.5 s into the launch at 4 m/s the engine is still near its launch revs
      for step = 1, 30 do inp.speed = 0.3 + step * 0.12; M.update(m, 1 / 60, inp) end
      expect.gt(m.rpm, before * 0.85, "no rpm collapse after the clutch drop")
      -- much later at speed the rpm is the road rpm (plus wheelspin) not the old slip rpm
      inp.speed, inp.spin, inp.gripUse = 14, false, 0.5
      run(m, inp, 4)
      expect.near(m.rpm, M.roadRpm(14), M.roadRpm(14) * 0.06)
    end)

    it("throttle release lowers load, rpm and raises overrun (at speed)", function()
      local m = M.new()
      local inp = racing(13, 1)
      inp.spin, inp.gripUse = true, 1
      run(m, inp, 3)
      local rpmOn, loadOn, ovOn, gainOn = m.rpm, m.load, m.overrun, m.gain
      expect.gt(loadOn, 0.95)
      inp.throttle, inp.spin, inp.gripUse = 0, false, 0.2
      run(m, inp, 0.5)
      expect.lt(m.rpm, rpmOn, "rpm falls on the lift")
      expect.lt(m.load, 0.1)
      expect.gt(m.overrun, 0.6)
      expect.gt(m.overrun, ovOn + 0.5)
      expect.lt(m.gain, gainOn)
    end)

    it("an idling engine keeps firing (load floor) instead of crackling", function()
      local m = M.new()
      local inp = M.blank()
      run(m, inp, 1.5)
      expect.gt(m.load, 0.6)
      expect.truthy(m.alive == false or m.gain >= 0) -- not alive until the envelope rises; no NaN
      expect.finite(m.gain)
    end)

    it("wheelspin and sliding add rasp and raise the rpm above the road rpm", function()
      local calm, spun = M.new(), M.new()
      local a, b = racing(10, 1), racing(10, 1)
      a.spin, a.gripUse, a.alphaR = false, 0.4, 0
      b.spin, b.gripUse, b.alphaR, b.sliding = true, 1.1, 0.5, true
      run(calm, a, 3)
      run(spun, b, 3)
      expect.gt(spun.rpm, calm.rpm * 1.05)
      expect.gt(spun.rasp, calm.rasp + 0.2)
      expect.gt(spun.spinAmt, 0.8)
    end)

    it("a crash collapses the gain within 80 ms with a pitch spike; recovery restarts at idle", function()
      local m = M.new()
      local inp = racing(13, 1)
      run(m, inp, 2)
      local g0 = m.gain
      expect.gt(g0, 0.6)
      inp.fallen = true
      M.update(m, 1 / 60, inp)
      expect.truthy(m.crashed, "crash edge")
      expect.gt(m.pitchMul, 1.15)
      for _ = 1, 4 do M.update(m, 1 / 60, inp) end -- 5 frames = 83 ms in total
      expect.lt(m.gain, g0 * 0.05, "gain collapsed")
      run(m, inp, 1.0)
      expect.truthy(not m.alive)
      expect.near(m.pitchMul, 1, 1e-9)
      inp.fallen, inp.speed, inp.throttle, inp.clutch = false, 0, 0, false
      M.update(m, 1 / 60, inp)
      expect.truthy(m.recovered, "recover edge")
      expect.near(m.rpm, M.PARAMS.idle, 80)
      run(m, inp, 0.6)
      expect.truthy(m.alive)
      expect.gt(m.gain, 0.2)
    end)

    it("a red flag drops the engine to idle; the flag at the finish lifts the throttle and lets it fall to idle", function()
      local m = M.new()
      local inp = racing(13, 1)
      run(m, inp, 2)
      expect.gt(m.rpm, 8500)
      inp.stopped = true
      run(m, inp, 1.5)
      expect.near(m.rpm, M.PARAMS.idle, 150)
      -- finish
      local f = M.new()
      local fi = racing(13, 1)
      run(f, fi, 2)
      fi.finished, fi.finishT = true, 0
      for t = 1, 300 do fi.finishT = t / 60; M.update(f, 1 / 60, fi) end
      expect.lt(f.rpm, M.PARAMS.idle * 1.4)
      expect.lt(f.load, 0.85)
    end)

    it("is finite and bounded for any input, including garbage", function()
      local m = M.new()
      local inp = M.blank()
      local seed = 5
      local function rnd() seed = (seed * 16807) % 2147483647; return seed / 2147483647 end
      for _ = 1, 3000 do
        inp.speed, inp.throttle, inp.revs = rnd() * 30 - 5, rnd() * 1.4 - 0.2, rnd() * 1.5 - 0.2
        inp.clutch, inp.spin, inp.sliding, inp.fallen = rnd() < 0.3, rnd() < 0.5, rnd() < 0.3, rnd() < 0.05
        inp.gripUse, inp.alphaR = rnd() * 2, rnd() * 2 - 1
        inp.finished, inp.finishT, inp.stopped, inp.out = rnd() < 0.05, rnd() * 5, rnd() < 0.05, rnd() < 0.02
        M.update(m, 1 / 60, inp)
        expect.finite(m.rpm)
        expect.finite(m.load)
        expect.finite(m.gain)
        expect.truthy(m.rpm >= M.PARAMS.idle * 0.9 - 1 and m.rpm <= M.PARAMS.limit + 1)
        expect.truthy(m.load >= 0 and m.load <= 1.0001)
        expect.truthy(m.gain >= 0 and m.gain <= 1.0001)
        expect.truthy(m.rasp >= 0 and m.rasp <= 1)
      end
    end)
  end)
end
