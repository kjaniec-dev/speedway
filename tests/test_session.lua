local Session = require("src.app.session")
local Heat = require("src.sim.heat")
local World = require("src.sim.world")
local Competition = require("src.comp.competition")
local serialize = require("src.core.serialize")

local function playAll(s, limitTicks)
  local guard = 0
  while s.state ~= "final" do
    if s.state == "heat" then
      Session.step(s, nil)
      guard = guard + 1
      if guard > (limitTicks or World.HZ * 60 * 40) then error("session did not finish") end
    else
      Session.advance(s)
    end
  end
end

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("session", function()
    it("plays an all-AI Mini Cup to the final standings in both profiles", function()
      for _, profile in ipairs({ "arcade", "simulation" }) do
        local s = Session.new({ profile = profile, heats = "mini", seed = 11 })
        playAll(s)
        expect.eq(s.state, "final")
        expect.eq(s.comp.played, 4)
        local st = Session.standings(s)
        expect.eq(#st, 4)
        expect.truthy(st[1].points >= st[4].points)
        expect.truthy(#s.winners >= 1)
      end
    end)

    it("is deterministic: same seed and inputs give the same competition", function()
      local function run()
        local s = Session.new({ profile = "simulation", heats = 2, seed = 5 })
        playAll(s)
        return serialize.hash(serialize.dump({ p = s.comp.points, w = s.comp.wins, n = s.comp.played }))
      end
      expect.eq(run(), run())
    end)

    it("humans are driven by the inputs they send; AI fills the other slots", function()
      local s = Session.new({ profile = "arcade", heats = 1, humans = { 2 }, seed = 2 })
      expect.truthy(s.human[2] and not s.human[1])
      expect.truthy(s.ais[1] and s.ais[3] and s.ais[4] and not s.ais[2])
      -- the human never presses anything: he must not win and the heat still terminates
      playAll(s)
      local entries = s.result.entries
      local me
      for _, e in ipairs(entries) do if e.slot == 2 then me = e end end
      expect.truthy(me.position ~= 1 or me.excluded)
    end)

    it("an AI takes over a rider whose controller is lost", function()
      local s = Session.new({ profile = "arcade", heats = 1, humans = { 1, 2 }, seed = 4 })
      Session.handOverToAI(s, 2)
      expect.truthy(s.ais[2] and not s.human[2])
      playAll(s)
      local score = 0
      for _, e in ipairs(s.result.entries) do if e.slot == 2 then score = e.points end end
      expect.truthy(score >= 0)
    end)

    it("a restarted heat is scored once", function()
      local s = Session.new({ profile = "simulation", heats = 2, seed = 6 })
      while s.heat.phase ~= "racing" do Session.step(s, nil) end
      Heat.stop(s.heat, "test")
      playAll(s)
      expect.eq(s.comp.played, 2)
      local total = 0
      for slot = 1, 4 do total = total + s.comp.points[slot] end
      expect.truthy(total <= 12 and total >= 0)
      expect.eq(Competition.finished(s.comp), true)
    end)

    it("handles a 1 heat competition and builds a 15 heat one (full totals: test_competition)", function()
      local s = Session.new({ profile = "arcade", heats = 1, seed = 8 })
      playAll(s)
      expect.eq(s.comp.played, 1)
      local s2 = Session.new({ profile = "arcade", heats = 15, seed = 9 })
      expect.eq(s2.comp.heats, 15)
      local sum = 0
      for slot = 1, 4 do sum = sum + s.comp.points[slot] end
      expect.eq(sum, 6, "a heat gives out 6 points")
    end)
  end)

  describe("heat determinism", function()
    it("the same seed and inputs reproduce the same result", function()
      local function result()
        local s = Session.new({ profile = "simulation", heats = 1, seed = 21 })
        playAll(s)
        local out = {}
        for _, e in ipairs(s.result.entries) do
          out[#out + 1] = e.slot .. ":" .. string.format("%.6f", e.rawTime or -1) .. ":" .. e.points
        end
        return table.concat(out, ",")
      end
      expect.eq(result(), result())
    end)
  end)
end
