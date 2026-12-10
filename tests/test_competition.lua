local Competition = require("src.comp.competition")
local Harness = require("src.ai.harness")
local World = require("src.sim.world")

-- a fabricated heat result: order = { slot, slot, slot, slot }, optional excluded set
local function result(order, excluded, outcome)
  local entries = {}
  local pos = 0
  local pts = { 3, 2, 1, 0 }
  for _, slot in ipairs(order) do
    if excluded and excluded[slot] then
      entries[#entries + 1] = { slot = slot, excluded = true, points = 0 }
    else
      pos = pos + 1
      entries[#entries + 1] = { slot = slot, position = pos, points = outcome == "void" and 0 or pts[pos] }
    end
  end
  return { outcome = outcome or "finished", entries = entries }
end

local function newComp(heats, opts)
  opts = opts or {}
  opts.heats = heats
  return Competition.new(opts)
end

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("competition", function()
    it("supports 1 to 15 heats and the presets, nothing else", function()
      for n = 1, 15 do expect.eq(newComp(n).heats, n) end
      expect.eq(Competition.new({ heats = "quick" }).heats, 1)
      expect.eq(Competition.new({ heats = "mini" }).heats, 4)
      expect.eq(Competition.new({ heats = "gp" }).heats, 8)
      expect.eq(Competition.new({ heats = "championship" }).heats, 12)
      expect.eq(Competition.new({}).heats, 4, "Mini Cup is the default")
      expect.errors(function() newComp(0) end, "1 to 15")
      expect.errors(function() newComp(16) end, "1 to 15")
      expect.errors(function() newComp(2.5) end, "1 to 15")
    end)

    it("rotates gates: every slot rides every gate once in four heats, cycle repeats", function()
      for slot = 1, 4 do
        local seen = {}
        for heat = 1, 4 do seen[Competition.gateFor(slot, heat)] = true end
        for g = 1, 4 do expect.truthy(seen[g], "slot " .. slot .. " gate " .. g) end
        for heat = 1, 11 do
          expect.eq(Competition.gateFor(slot, heat), Competition.gateFor(slot, heat + 4))
        end
      end
      for heat = 1, 12 do
        local used = {}
        for slot = 1, 4 do used[Competition.gateFor(slot, heat)] = true end
        expect.truthy(used[1] and used[2] and used[3] and used[4], "gates are a permutation in heat " .. heat)
      end
      expect.eq(Competition.gateFor(1, 1), 1)
      expect.eq(Competition.gateFor(4, 1), 4)
      expect.eq(Competition.gateFor(1, 2), 2)
      expect.eq(Competition.gateFor(4, 2), 1)
    end)

    it("keeps identity and colour with the slot, not the gate", function()
      local c = newComp(8, { slots = { { name = "ANNA", human = true }, { name = "BOB" }, {}, {} } })
      for _ = 1, 8 do
        local h = Competition.nextHeat(c)
        for s, r in ipairs(h.riders) do
          expect.eq(r.slot, s)
          expect.eq(r.color, Competition.COLORS[s])
          expect.eq(r.id, "p" .. s)
        end
        expect.eq(h.riders[1].name, "ANNA"); expect.truthy(h.riders[1].human)
        Competition.record(c, h.heat, result({ 1, 2, 3, 4 }))
      end
    end)

    it("scores 3-2-1-0 cumulatively; excluded riders and void heats score zero", function()
      local c = newComp(4)
      Competition.record(c, 1, result({ 2, 1, 4, 3 }))
      expect.eq(c.points[2], 3); expect.eq(c.points[1], 2); expect.eq(c.points[4], 1); expect.eq(c.points[3], 0)
      Competition.record(c, 2, result({ 3, 2, 1, 4 }, { [3] = true }))
      expect.eq(c.points[3], 0, "excluded: nothing")
      expect.eq(c.points[2], 3 + 3, "next in line moves up")
      Competition.record(c, 3, result({ 1, 2, 3, 4 }, nil, "void"))
      for s = 1, 4 do expect.truthy(c.points[s] <= 6) end
      expect.eq(c.points[1], 2 + 2)
      expect.eq(c.points[2], 6)
      local before = c.points[2]
      Competition.record(c, 4, result({ 2, 1, 3, 4 }))
      expect.eq(c.points[2], before + 3)
      expect.truthy(Competition.finished(c))
    end)

    it("records every heat exactly once (no duplicate scoring after a restart)", function()
      local c = newComp(4)
      expect.truthy(Competition.record(c, 1, result({ 1, 2, 3, 4 })))
      local ok, why = Competition.record(c, 1, result({ 1, 2, 3, 4 }))
      expect.eq(ok, false)
      expect.eq(why, "heat already recorded")
      expect.eq(c.points[1], 3)
      expect.eq(Competition.record(c, 3, result({ 1, 2, 3, 4 })), false, "out of order")
      expect.eq(c.played, 1)
    end)

    it("shares positions on equal points (1, 2, 2, 4)", function()
      local c = newComp(2)
      Competition.record(c, 1, result({ 1, 2, 3, 4 }))
      Competition.record(c, 2, result({ 4, 3, 2, 1 })) -- points 1:3  2:2  3:1... recompute below
      -- slot1: 3+0  slot2: 2+1  slot3: 1+2  slot4: 0+3  -> all equal on 3
      local s = Competition.standings(c)
      for _, r in ipairs(s) do expect.eq(r.position, 1); expect.truthy(r.tied) end
      local c2 = newComp(3)
      Competition.record(c2, 1, result({ 1, 2, 3, 4 }))
      Competition.record(c2, 2, result({ 1, 3, 2, 4 }))
      Competition.record(c2, 3, result({ 2, 3, 4, 1 }))
      -- 1: 3+3+0=6  2: 2+1+3=6 ...
      local st = Competition.standings(c2)
      expect.eq(st[1].points, 6); expect.eq(st[2].points, 6)
      expect.eq(st[1].position, 1); expect.eq(st[2].position, 1)
      expect.eq(st[3].position, 3)
    end)

    it("optional tie-break: most wins, then second places", function()
      local c = newComp(2, { tieBreak = true })
      Competition.record(c, 1, result({ 1, 2, 3, 4 }))
      Competition.record(c, 2, result({ 4, 3, 2, 1 }))
      -- everyone on 3 points; wins: slot1 1, slot4 1; seconds: slot2 1 (heat 1), slot3 1 (heat 2)
      local s = Competition.standings(c)
      expect.eq(s[1].position, 1); expect.eq(s[2].position, 1)
      expect.truthy(s[1].slot == 1 or s[1].slot == 4)
      expect.eq(s[3].position, 3); expect.eq(s[4].position, 3)
      local c2 = newComp(2, { tieBreak = true })
      Competition.record(c2, 1, result({ 1, 2, 3, 4 }))
      Competition.record(c2, 2, result({ 2, 1, 3, 4 }))
      -- 1: 3+2, 2: 2+3 equal, wins 1 each, seconds 1 each -> still shared
      local s2 = Competition.standings(c2)
      expect.eq(s2[1].position, 1); expect.eq(s2[2].position, 1)
      -- without the tie-break flag, wins do not matter
      local c3 = newComp(2)
      Competition.record(c3, 1, result({ 1, 2, 3, 4 }))
      Competition.record(c3, 2, result({ 4, 3, 2, 1 }))
      for _, r in ipairs(Competition.standings(c3)) do expect.eq(r.position, 1) end
    end)

    it("handles 1-15 heat competitions with correct cumulative totals", function()
      for _, n in ipairs({ 1, 2, 4, 7, 8, 12, 15 }) do
        local c = newComp(n)
        local expected = { 0, 0, 0, 0 }
        for h = 1, n do
          local order = { 1, 2, 3, 4 }
          -- rotate the finishing order a bit per heat
          for _ = 1, h % 4 do table.insert(order, table.remove(order, 1)) end
          local pts = { 3, 2, 1, 0 }
          for p, s in ipairs(order) do expected[s] = expected[s] + pts[p] end
          expect.truthy(Competition.record(c, h, result(order)))
        end
        for s = 1, 4 do expect.eq(c.points[s], expected[s], n .. " heats, slot " .. s) end
        expect.truthy(Competition.finished(c))
        expect.eq(Competition.nextHeat(c), nil)
      end
    end)

    it("plays a full AI competition end to end with consistent totals", function()
      local c = Competition.new({ heats = 4, profile = "arcade", seed = 3 })
      local total = 0
      while not Competition.finished(c) do
        local spec = Competition.nextHeat(c)
        local gates, riders = {}, {}
        for s, r in ipairs(spec.riders) do
          gates[s] = r.gate
          riders[s] = { personality = "technician", difficulty = 0.5 }
        end
        local heat = Harness.run({ profile = "arcade", seed = spec.seed, gates = gates, riders = riders })
        expect.truthy(heat.result, "heat finished")
        Competition.record(c, spec.heat, heat.result)
        total = total + 6
      end
      local sum = 0
      for s = 1, 4 do sum = sum + c.points[s] end
      expect.eq(sum, total, "6 points per scored heat")
      expect.truthy(World.HZ == 120)
    end)
  end)
end
