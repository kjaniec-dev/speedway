-- Setup model: presets, custom 1..15, validation, cycling, session options, seeds, config scaling.
local Setup = require("src.arcade.setup")
local Competition = require("src.comp.competition")
local Config = require("config.arcade")
local Session = require("src.app.session")
local Params = require("src.sim.params")

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("arcade setup", function()
    it("the defaults are valid and Mini Cup is the default mode", function()
      local d = Setup.default()
      expect.eq(d.competition, "mini")
      expect.eq(Setup.heatsOf(d), 4)
      local v = Setup.validate(d)
      for k, x in pairs(d) do expect.eq(v[k], x, k) end
    end)

    it("the MODE rows are quick 1, mini 4, gp 8, championship 12, custom, and agree with Competition.PRESETS", function()
      local ids = {}
      for i, c in ipairs(Setup.COMPETITIONS) do
        ids[i] = c.id
        if c.heats then expect.eq(c.heats, Competition.PRESETS[c.id], c.id) end
      end
      expect.eq(table.concat(ids, ","), "quick,mini,gp,championship,custom")
      for id, n in pairs(Competition.PRESETS) do
        expect.eq(Setup.heatsOf({ competition = id }), n)
      end
    end)

    it("custom takes 1 to 15 heats and everything else is clamped into range", function()
      for n = 1, 15 do expect.eq(Setup.heatsOf({ competition = "custom", heats = n }), n) end
      expect.eq(Setup.validate({ competition = "custom", heats = 0 }).heats, 1)
      expect.eq(Setup.validate({ competition = "custom", heats = 99 }).heats, 15)
      expect.eq(Setup.validate({ competition = "custom", heats = "7" }).heats, 7)
      expect.eq(Setup.validate({ competition = "custom", heats = 3.4 }).heats, 3)
      expect.eq(Setup.validate({ competition = "custom", heats = 0 / 0 }).heats, Setup.default().heats)
    end)

    it("bad values fall back to the defaults, never raise", function()
      local bad = { competition = "nope", heats = {}, profile = 7, difficulty = "godlike", tieBreak = "yes", look = "dusk" }
      local v = Setup.validate(bad)
      expect.eq(v.competition, "mini")
      expect.eq(v.profile, "arcade")
      expect.eq(v.difficulty, "medium")
      expect.eq(v.tieBreak, false)
      expect.eq(v.look, "day")
      for _, junk in ipairs({ 1, "x", true }) do expect.eq(Setup.validate(junk).competition, "mini") end
      expect.eq(Setup.validate(nil).profile, "arcade")
    end)

    it("every profile of the setup is a real profile file", function()
      for _, id in ipairs(Setup.PROFILES) do
        local p = Params.loadProfile(id)
        expect.eq(p.id, id)
      end
    end)

    it("cycle changes one field by one step in both directions, wraps and never mutates its input", function()
      local s = Setup.default()
      expect.eq(Setup.cycle(s, "profile", 1).profile, "simulation")
      expect.eq(Setup.cycle(s, "profile", -1).profile, "simulation")
      expect.eq(Setup.cycle(s, "ai", 1).difficulty, "hard")
      expect.eq(Setup.cycle(s, "ai", -1).difficulty, "easy")
      expect.eq(Setup.cycle(Setup.cycle(s, "ai", -1), "ai", -1).difficulty, "hard", "wraps")
      expect.eq(Setup.cycle(s, "tiebreak", 1).tieBreak, true)
      expect.eq(Setup.cycle(s, "time", 1).look, "night")
      expect.eq(Setup.cycle({ competition = "custom", heats = 15 }, "heats", 1).heats, 1)
      expect.eq(Setup.cycle({ competition = "custom", heats = 1 }, "heats", -1).heats, 15)
      expect.eq(Setup.cycle(s, "competition", 1).competition, "gp")
      expect.eq(Setup.cycle(s, "nonsense", 1).profile, s.profile)
      expect.eq(s.profile, "arcade")
      expect.eq(s.difficulty, "medium")
    end)

    it("sessionOpts feeds Session.new: heats, humans ascending and unique, difficulty number, tie-break, seed", function()
      local o = Setup.sessionOpts({ competition = "custom", heats = 3, profile = "simulation", difficulty = "hard",
        tieBreak = true }, { 3, 1, 3, 9, 0, 2.5 }, 77)
      expect.eq(o.heats, 3)
      expect.eq(table.concat(o.humans, ","), "1,3")
      expect.eq(o.profile, "simulation")
      expect.eq(o.difficulty, 0.85)
      expect.eq(o.tieBreak, true)
      expect.eq(o.seed, 77)
      expect.eq(Setup.sessionOpts({ competition = "gp" }, {}, 1).heats, "gp")
      expect.eq(#Setup.sessionOpts({ competition = "gp" }, nil, 1).humans, 0)
      expect.eq(Setup.sessionOpts({ difficulty = "easy" }, { 1 }, 1).difficulty, 0.2)
      expect.eq(Setup.sessionOpts({ difficulty = "medium" }, { 1 }, 1).difficulty, 0.5)
      -- the options really build sessions for every preset and for custom 1 to 15
      for _, c in ipairs(Setup.COMPETITIONS) do
        local opts = Setup.sessionOpts({ competition = c.id, heats = 2 }, { 1, 2 }, 5)
        local s = Session.new(opts)
        expect.eq(s.comp.heats, c.heats or 2, c.id)
        expect.truthy(s.human[1] and s.human[2] and not s.human[3])
      end
      for _, n in ipairs({ 1, 7, 15 }) do
        expect.eq(Session.new(Setup.sessionOpts({ competition = "custom", heats = n }, { 1 }, 5)).comp.heats, n)
      end
    end)

    it("seedFor is deterministic, distinct per counter, positive and integral", function()
      local seen = {}
      for c = 0, 200 do
        local s = Setup.seedFor(12345, c)
        expect.eq(s, Setup.seedFor(12345, c))
        expect.truthy(s >= 1 and s == math.floor(s))
        expect.truthy(not seen[s], "seed repeats")
        seen[s] = true
      end
      expect.truthy(Setup.seedFor(1, 1) ~= Setup.seedFor(2, 1))
      expect.truthy(Setup.seedFor(-5, 3) >= 1)
    end)

    it("duration estimates grow with the heats and read as whole minutes", function()
      expect.truthy(Setup.estimateSeconds({ competition = "quick" }) < Setup.estimateSeconds({ competition = "mini" }))
      expect.eq(Setup.estimateSeconds({ competition = "custom", heats = 10 }), 10 * Setup.SECONDS_PER_HEAT)
      expect.eq(Setup.estimateSeconds("gp"), 8 * Setup.SECONDS_PER_HEAT)
      expect.eq(Setup.estimateText(1), "ABOUT 1 MIN")
      expect.eq(Setup.estimateText(6 * 60), "ABOUT 6 MIN")
    end)
  end)

  describe("arcade config", function()
    it("scale multiplies every listed duration and nothing else, and does not touch the original", function()
      local c = Config.scale(Config, 0.1)
      expect.near(c.heat.idle_handover, 3, 1e-9)
      expect.near(c.menu.idle, 4, 1e-9)
      expect.near(c.attract.title, 1, 1e-9)
      expect.near(c.result.min, 0.09, 1e-9)
      expect.near(c.nav.stuck, 2, 1e-9)
      expect.eq(c.nav.repeat_delay, 0.40, "the repeat cadence is an input feel, not a policy")
      expect.eq(c.nav.repeat_rate, 0.12)
      expect.eq(c.attract_volume, 0.5)
      expect.eq(c.max_sources, 32)
      expect.eq(c.operator_quit, false)
      expect.eq(c.bounds.max_heats, 15)
      expect.eq(Config.heat.idle_handover, 30)
      for _, path in ipairs(Config.DURATIONS) do
        local g, k = path:match("^([%w_]+)%.([%w_]+)$")
        expect.near(c[g][k], Config[g][k] * 0.1, 1e-9, path)
      end
      Config.validate(c)
    end)

    it("the defaults are the plan 3.1 values", function()
      expect.eq(Config.menu.idle, 40)
      expect.eq(Config.menu.warn, 10)
      expect.eq(Config.result.auto, 20)
      expect.eq(Config.standings.auto, 15)
      expect.eq(Config.podium.auto, 8)
      expect.eq(Config.rematch.idle, 20)
      expect.eq(Config.rematch.confirm, 5)
      expect.eq(Config.heat.idle_warn, 20)
      expect.eq(Config.heat.idle_handover, 30)
      expect.eq(Config.focus.abandon, 60)
      expect.eq(Config.lost.handover, 30)
      expect.eq(Config.lost.b_hold, 3)
      expect.eq(Config.nav.stuck, 20)
      expect.eq(Config.attract.title, 10)
      expect.eq(Config.attract.demo, 30)
      expect.eq(Config.attract.records, 8)
      expect.eq(Config.attract.howto, 6)
      expect.eq(Config.join.window, 4)
      expect.eq(Config.join.max, 8)
      expect.eq(Config.boot.min, 0.8)
      expect.eq(Config.boot.max, 3)
      expect.eq(Config.operator_quit, false)
    end)
  end)
end
