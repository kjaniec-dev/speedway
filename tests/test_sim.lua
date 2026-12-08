local World = require("src.sim.world")
local Params = require("src.sim.params")
local Track = require("src.sim.track")
local Actions = require("src.input.actions")
local LineBot = require("src.ai.linebot")
local serialize = require("src.core.serialize")

local track = Track.build(require("tracks.classic"))

local function hash(w)
  return serialize.hash(serialize.dump(World.snapshot(w)))
end

local function botRun(profile, u, laps, maxSeconds)
  local w = World.new({ track = track, params = Params.build(Params.loadProfile(profile)), seed = 3 })
  local bot = LineBot.new({ u = u })
  local inputs = {}
  while w.riders[1].laps.lap < laps and w.tick < World.HZ * maxSeconds do
    local a = LineBot.act(bot, w, 1)
    inputs[#inputs + 1] = Actions.encode(a)
    World.step(w, { a })
  end
  return w, inputs
end

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("simulation", function()
    it("is deterministic for identical inputs", function()
      local a = botRun("arcade", 0.45, 1, 30)
      local b = botRun("arcade", 0.45, 1, 30)
      expect.eq(a.tick, b.tick)
      expect.eq(hash(a), hash(b))
    end)

    it("replays a recorded input stream to the identical state", function()
      local w, inputs = botRun("simulation", 0.5, 1, 30)
      local packed = Actions.packStream(inputs)
      local r = World.new({ track = track, params = Params.build(Params.loadProfile("simulation")), seed = 3 })
      for _, c in ipairs(Actions.unpackStream(packed)) do
        World.step(r, { Actions.decode(c) })
      end
      expect.eq(hash(r), hash(w))
    end)

    for _, profile in ipairs({ "arcade", "simulation" }) do
      it("test driver completes 4 laps on middle and outside lines [" .. profile .. "]", function()
        for _, u in ipairs({ 0.45, 0.75 }) do
          local w = botRun(profile, u, 4, 120)
          local L = w.riders[1].laps
          expect.eq(L.lap, 4, "laps on u=" .. u)
          for _, t in ipairs(L.lapTimes) do
            expect.between(World.seconds(t), 11, 20, "lap time on u=" .. u)
          end
          local b = w.riders[1].bike
          for _, v in ipairs({ b.x, b.y, b.vx, b.vy }) do expect.finite(v) end
        end
      end)
    end

    it("a 4-lap heat lasts within the 45-90 s target", function()
      local w = botRun("arcade", 0.45, 4, 120)
      local total = World.seconds(w.tick)
      expect.between(total, 45, 90)
    end)
  end)
end
