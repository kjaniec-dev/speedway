-- Handing a rider to the AI while the race is running (controller lost, idle seat) must not crash and must keep
-- the rider moving. Found by the G3 records stream: a fresh AI had no line (ai.u) once past the start hold.
local Session = require("src.app.session")
local World = require("src.sim.world")

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("hand over to AI mid race", function()
    it("an AI that takes over a racing rider rides on and the heat finishes", function()
      for _, profile in ipairs({ "arcade", "simulation" }) do
        local s = Session.new({ profile = profile, heats = 1, humans = { 1, 3 }, seed = 4 })
        local t, handed = 0, false
        while s.state == "heat" and t < World.HZ * 60 * 6 do
          if not handed and s.heat.phase == "racing" and s.heat.phaseTick > 300 then
            Session.handOverToAI(s, 1)
            Session.handOverToAI(s, 3)
            handed = true
          end
          -- humans: clutch + throttle on the grid, then throttle only (steady ride, a few seconds before the hand-over)
          local ph = s.heat.phase
          local act = { steer = 0, throttle = true, slide = ph == "grid" or ph == "ready" or ph == "tape" }
          Session.step(s, { act, act, act, act })
          t = t + 1
        end
        expect.truthy(handed, "never reached the race")
        expect.eq(s.state, "result")
        expect.gt(s.heat.world.riders[1].dist, 100)
      end
    end)
  end)
end
