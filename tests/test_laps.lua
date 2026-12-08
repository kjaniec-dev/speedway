local Laps = require("src.sim.laps")

-- Fake track: only the length matters to lap timing.
local TRACK = { length = 100 }

local function drive(L, from, to, step, tick)
  -- move s from `from` to `to` (may wrap) in increments, returns events and tick
  local events = {}
  local s = from
  local total = to - from
  local n = math.floor(math.abs(total) / math.abs(step))
  for _ = 1, n do
    s = (s + step) % TRACK.length
    tick = tick + 1
    local e = Laps.update(L, TRACK, s, tick)
    if e then events[#events + 1] = { e, tick } end
  end
  return events, tick, s
end

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("lap timing", function()
    it("starts timing at the first line crossing and counts full laps", function()
      local L = Laps.new()
      Laps.update(L, TRACK, 95, 0)
      local ev, tick = drive(L, 95, 105, 1, 0) -- cross the line
      expect.eq(#ev, 0)
      expect.truthy(L.started)
      ev = drive(L, 5, 105, 1, tick) -- one full lap
      expect.eq(#ev, 1)
      expect.eq(L.lap, 1)
      expect.eq(L.lastLap, 100)
      expect.eq(L.bestLap, 100)
      for s = 1, Laps.SECTORS do expect.eq(L.bestSectors[s], 25) end
    end)

    it("does not count a lap after reversing over the line", function()
      local L = Laps.new()
      Laps.update(L, TRACK, 95, 0)
      local _, tick = drive(L, 95, 105, 1, 0)
      _, tick = drive(L, 5, -5, -1, tick)   -- back over the line (wrong way)
      expect.truthy(not L.valid)
      local ev
      ev, tick = drive(L, 95, 105, 1, tick) -- forward again: restarts the lap
      expect.eq(#ev, 0)
      expect.eq(L.lap, 0)
      ev = drive(L, 5, 105, 1, tick)
      expect.eq(#ev, 1)
    end)

    it("needs every sector in order (no cutting back over the line)", function()
      local L = Laps.new()
      Laps.update(L, TRACK, 99, 0)
      local _, tick = drive(L, 99, 101, 1, 0) -- start lap at s ~ 1
      _, tick = drive(L, 1, 30, 1, tick)        -- reach sector 2 only
      -- jump (teleport-like) straight to just before the line and cross it
      Laps.update(L, TRACK, 99, tick + 1)
      local e = Laps.update(L, TRACK, 0.5, tick + 2)
      expect.eq(e, nil)
      expect.eq(L.lap, 0)
    end)

    it("tracks travelled distance including reversing", function()
      local L = Laps.new()
      Laps.update(L, TRACK, 10, 0)
      drive(L, 10, 30, 1, 0)
      drive(L, 30, 20, -1, 20)
      expect.near(L.distance, 10, 1e-9)
    end)
  end)
end
