-- G0 physics baseline lock (git tag `g0`). The test driver's 4-lap times per racing
-- line and profile must not drift unless handling is changed on purpose. When a change
-- is intentional, update EXPECTED below in the same commit and say why in the message.
local World = require("src.sim.world")
local Params = require("src.sim.params")
local LineBot = require("src.ai.linebot")

-- The Classic stadium's surface was rebalanced in G1 (see docs/G1-ACCEPTANCE.md, "Intentional
-- changes to G0"). This table guards the *handling* against the original G0 surface, which is
-- pinned here; EXPECTED_G1 below pins the shipped Classic stadium.
local G0_GRIP = { { 0.0, 0.84 }, { 0.25, 0.97 }, { 0.6, 1.03 }, { 1.0, 1.12 } }

local function classicDef(grip)
  local def = {}
  for k, v in pairs(require("tracks.classic")) do def[k] = v end
  def.surface = {}
  for k, v in pairs(require("tracks.classic").surface) do def.surface[k] = v end
  if grip then def.surface.grip = grip end
  return def
end

-- ticks (120 Hz) for LineBot to finish 4 laps on the Classic stadium, seed 1.
local EXPECTED = {
  arcade     = { inside = 7235, middle = 6869, outside = 7056 },
  simulation = { inside = 8168, middle = 7564, outside = 7675 },
}
-- Shipped Classic stadium (G1 surface), same driver, seed 1.
local EXPECTED_G1 = {
  arcade     = { inside = 7167, middle = 6817, outside = 6996 },
  simulation = { inside = 8429, middle = 7434, outside = 7556 },
}
local LINES = { inside = 0.18, middle = 0.45, outside = 0.75 }
local TOLERANCE_TICKS = 6 -- 0.05 s: absorbs float differences between platforms

local function fourLapTicks(profile, u, grip)
  local w = World.new({
    trackDef = classicDef(grip),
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
          local got, laps = fourLapTicks(profile, LINES[line], G0_GRIP)
          expect.eq(laps, 4)
          expect.near(got, ticks, TOLERANCE_TICKS, "ticks")
        end)
      end
    end
  end)

  describe("G1 Classic stadium", function()
    for profile, lines in pairs(EXPECTED_G1) do
      for line, ticks in pairs(lines) do
        it("4-lap time as recorded [" .. profile .. " / " .. line .. "]", function()
          local got, laps = fourLapTicks(profile, LINES[line])
          expect.eq(laps, 4)
          expect.near(got, ticks, TOLERANCE_TICKS, "ticks")
        end)
      end
    end
  end)
end
