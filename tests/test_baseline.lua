-- G0 physics baseline lock (git tag `g0`). The test driver's 4-lap times per racing
-- line and profile must not drift unless handling is changed on purpose. When a change
-- is intentional, update EXPECTED below in the same commit and say why in the message.
local World = require("src.sim.world")
local Params = require("src.sim.params")
local LineBot = require("src.ai.linebot")

-- ticks (120 Hz) for LineBot to finish 4 laps on the Classic stadium, seed 1.
local EXPECTED = {
  arcade     = { inside = 7235, middle = 6869, outside = 7056 },
  simulation = { inside = 8168, middle = 7564, outside = 7675 },
}
local LINES = { inside = 0.18, middle = 0.45, outside = 0.75 }
local TOLERANCE_TICKS = 6 -- 0.05 s: absorbs float differences between platforms

local function fourLapTicks(profile, u)
  local w = World.new({
    trackDef = require("tracks.classic"),
    params = Params.build(Params.loadProfile(profile)),
    seed = 1,
  })
  local bot = LineBot.new({ u = u })
  while w.riders[1].laps.lap < 4 and w.tick < World.HZ * 200 do
    World.step(w, { LineBot.act(bot, w, 1) })
  end
  return w.tick, w.riders[1].laps.lap
end

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect
  describe("G0 baseline", function()
    for profile, lines in pairs(EXPECTED) do
      for line, ticks in pairs(lines) do
        it("4-lap time unchanged [" .. profile .. " / " .. line .. "]", function()
          local got, laps = fourLapTicks(profile, LINES[line])
          expect.eq(laps, 4)
          expect.near(got, ticks, TOLERANCE_TICKS, "ticks")
        end)
      end
    end
  end)
end
