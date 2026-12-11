-- Event-to-cue mapping: every sound is driven by real state (phase, tape, flag, decisions, clutch edge, world events),
-- fired once per edge, and nothing fires on the first sight of a heat.
local H = require("tests.audio.helpers")
local Observe = require("src.audio.observe")
local Cues = require("src.audio.cues")
local Prng = require("src.audio.prng")
local Catalog = require("src.audio.catalog")

local function rig(opts)
  local r = { s = H.session(opts), obs = Observe.new(), cues = Cues.new{ rng = Prng.new(5) }, t = 0 }
  function r.step(events, humans)
    local snap = r.obs:read(r.s, events, humans or {}, 1 / 60)
    H.tick(r.s, 1 / 60)
    r.t = r.t + 1 / 60
    local out = r.cues:update(1 / 60, snap, events)
    local names = {}
    for i = 1, out.n do names[#names + 1] = out.shots[i].cue end
    return names, out
  end
  function r.steps(n) local all = {}; for _ = 1, n do for _, c in ipairs((r.step())) do all[#all + 1] = c end end; return all end
  r.step() -- first sight: edges start from the current state
  return r
end

local function has(list, name)
  for _, n in ipairs(list) do if n == name then return true end end
  return false
end

local function count(list, name)
  local c = 0
  for _, n in ipairs(list) do if n == name then c = c + 1 end end
  return c
end

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("audio cues from real state", function()
    it("every cue name used by the mapping exists in the catalogue", function()
      local src = io.open("src/audio/cues.lua"):read("*a")
      for name in src:gmatch('shot%(self, "([%w_]+)"') do expect.truthy(Catalog.byId[name], name) end
      for name in src:gmatch('"(impact_%w+)"') do expect.truthy(Catalog.byId[name], name) end
    end)

    it("nothing fires on the first sight of a heat, even mid-race", function()
      local s = H.session()
      s.heat.phase, s.heat.flag, s.heat.tape.state = "racing", "green", "up"
      local obs, cues = Observe.new(), Cues.new{ rng = Prng.new(1) }
      local snap = obs:read(s, {}, {}, 1 / 60)
      expect.eq(cues:update(1 / 60, snap, {}).n, 0)
    end)

    it("start lamp on phase ready, tape release on rising, horn on the green flag, once each", function()
      local r = rig()
      local h = r.s.heat
      h.phase = "ready"
      local a = r.steps(3)
      expect.eq(count(a, "start_lamp"), 1)
      h.phase, h.tape.state = "tape", "rising"
      local b = r.steps(3)
      expect.eq(count(b, "start_tape_release"), 1)
      expect.eq(count(b, "start_lamp"), 0)
      h.phase, h.flag = "racing", "green"
      local c = r.steps(3)
      expect.eq(count(c, "start_horn"), 1)
      expect.eq(count(r.steps(30), "start_horn"), 0)
    end)

    it("red flag when the heat is stopped, chequered flag when it is shown", function()
      local r = rig()
      r.s.heat.phase, r.s.heat.flag = "racing", "green"
      r.steps(2)
      r.s.heat.phase = "stopped"
      expect.eq(count(r.steps(2), "red_flag"), 1)
      local r2 = rig()
      r2.s.heat.phase, r2.s.heat.flag = "racing", "green"
      r2.steps(2)
      r2.s.heat.phase, r2.s.heat.flag = "finishing", "chequered"
      expect.eq(count(r2.steps(2), "chequered"), 1)
    end)

    it("referee decisions map to restart horn, exclusion, penalty and warning (each decision once)", function()
      local r = rig()
      local d = r.s.heat.decisions
      d[#d + 1] = { code = "WARNING", effect = { warn = true } }
      expect.eq(count(r.steps(2), "warning"), 1)
      d[#d + 1] = { code = "TIME_PENALTY", effect = { penalty = 10 } }
      expect.eq(count(r.steps(2), "penalty"), 1)
      d[#d + 1] = { code = "EXCLUDED", effect = { exclude = true } }
      expect.eq(count(r.steps(2), "excluded"), 1)
      d[#d + 1] = { code = "RESTART", effect = {} }
      local got = r.steps(2)
      expect.eq(count(got, "restart_horn"), 1)
      expect.eq(count(r.steps(20), "restart_horn"), 0)
    end)

    it("the last-lap bell rings once when the leader begins the final lap", function()
      local r = rig()
      local h = r.s.heat
      h.phase, h.flag = "racing", "green"
      h.world.riders[1].dist = 100
      r.steps(3)
      h.world.riders[1].dist = 3 * h.track.length + 5
      expect.eq(count(r.steps(3), "bell_lastlap"), 1)
      expect.eq(count(r.steps(30), "bell_lastlap"), 0)
    end)

    it("launch bark fires on the clutch release edge, louder for higher revs, not before the race", function()
      local r = rig()
      local h = r.s.heat
      H.bike(r.s, 2).revs = 0.9
      h.phase = "tape"
      r.steps(3)
      H.bike(r.s, 2).clutch = false -- released under the tape (a jumped start): not a racing launch yet
      expect.eq(count(r.steps(3), "launch_bark"), 0)
      -- a proper launch
      local r2 = rig()
      local h2 = r2.s.heat
      h2.phase, h2.flag = "racing", "green"
      for i = 1, 4 do H.bike(r2.s, i).clutch = true; H.bike(r2.s, i).revs = i == 3 and 1 or 0.2 end
      r2.steps(2)
      H.bike(r2.s, 3).clutch = false
      local _, out = r2.step()
      expect.eq(out.n, 1)
      expect.eq(out.shots[1].cue, "launch_bark")
      local g3 = out.shots[1].gain
      H.bike(r2.s, 1).clutch = false
      local _, out2 = r2.step()
      expect.lt(out2.shots[1].gain, g3, "lower revs, quieter bark")
      expect.eq(count(r2.steps(10), "launch_bark"), 0)
    end)

    it("fence hit follows the bike's own impact reading, with a cooldown", function()
      local r = rig()
      r.s.heat.phase = "racing"
      r.steps(2)
      H.bike(r.s, 1).impact = 5
      expect.eq(count(r.steps(5), "fence_hit"), 1, "one hit within the cooldown")
      H.bike(r.s, 1).impact = 0
      r.steps(30)
      H.bike(r.s, 1).impact = 1.5
      expect.eq(count(r.steps(3), "fence_hit"), 0, "a light rub is not a hit")
    end)

    it("contacts map to light and heavy impacts by closing speed, with a pair cooldown", function()
      local r = rig()
      r.s.heat.phase = "racing"
      r.steps(2)
      local n1 = r.step({ { type = "contact", a = 1, b = 2, closing = 1.5, x = 0 } })
      expect.truthy(has(n1, "impact_light"))
      local n2 = r.step({ { type = "contact", a = 1, b = 2, closing = 6, x = 0 } })
      expect.eq(#n2, 0, "same pair inside the cooldown")
      r.steps(30)
      local n3 = r.step({ { type = "contact", a = 1, b = 2, closing = 6, x = 0 } })
      expect.truthy(has(n3, "impact_heavy"))
      local n4 = r.step({ { type = "contact", a = 3, b = 4, closing = 0.4, x = 0 } })
      expect.eq(#n4, 0, "a touch below the closing threshold is silent")
    end)

    it("a fall plays a crash and a stall, a recovery plays recover and the restart bark", function()
      local r = rig()
      r.s.heat.phase = "racing"
      r.steps(2)
      local n = r.step({ { type = "fall", rider = 2, serious = true } })
      expect.truthy(has(n, "crash_heavy"))
      expect.truthy(has(n, "stall"))
      local n2 = r.step({ { type = "fall", rider = 3 } })
      expect.truthy(has(n2, "crash_light"))
      local n3 = r.step({ { type = "recover", rider = 2 } })
      expect.truthy(has(n3, "recover"))
      expect.truthy(has(n3, "restart_bark"))
    end)

    it("a rider finishing plays one finish pass", function()
      local r = rig()
      r.s.heat.phase = "racing"
      r.steps(2)
      r.s.heat.riders[2].finished = true
      expect.eq(count(r.steps(5), "finish_pass"), 1)
    end)

    it("slide, gravel and scrape layers follow the rider's real state", function()
      local r = rig()
      r.s.heat.phase = "racing"
      local bk = H.bike(r.s, 1)
      bk.speed, bk.sliding, bk.beta = 12, true, 0.5
      local out
      for _ = 1, 30 do out = select(2, r.step()) end
      expect.gt(out.layers[1].slide, 0.3)
      expect.lt(out.layers[2].slide, 0.01)
      bk.sliding = false
      for _ = 1, 90 do out = select(2, r.step()) end
      expect.lt(out.layers[1].slide, 0.02)
      r.s.heat.world.riders[1].fall = { t = 0 }
      for _ = 1, 30 do out = select(2, r.step()) end
      expect.gt(out.layers[1].scrape, 0.3, "a fallen rider sliding along scrapes")
      bk.speed = 0
      for _ = 1, 60 do out = select(2, r.step()) end
      expect.lt(out.layers[1].scrape, 0.02)
    end)

    it("own bike +3 dB and AI -3 dB in a one-human game, equal otherwise", function()
      local r = rig()
      local snap = r.obs:read(r.s, {}, { [2] = true }, 1 / 60)
      local mine, other = snap.riders[2], snap.riders[1]
      expect.near(Cues.riderGain(snap, mine), 10 ^ (3 / 20), 1e-9)
      expect.near(Cues.riderGain(snap, other), 10 ^ (-3 / 20), 1e-9)
      snap = r.obs:read(r.s, {}, { [1] = true, [2] = true }, 1 / 60)
      expect.eq(Cues.riderGain(snap, snap.riders[1]), 1)
      snap = r.obs:read(r.s, {}, {}, 1 / 60)
      expect.eq(Cues.riderGain(snap, snap.riders[1]), 1)
    end)

    it("a restart of the same heat re-arms the start sounds", function()
      local r = rig()
      local h = r.s.heat
      h.phase = "ready"
      expect.eq(count(r.steps(3), "start_lamp"), 1)
      h.phase, h.tape.state, h.flag = "racing", "up", "green"
      r.steps(3)
      h.startNo, h.phase, h.tape.state, h.flag = h.startNo + 1, "grid", "down", "red"
      r.steps(3)
      h.phase = "ready"
      expect.eq(count(r.steps(3), "start_lamp"), 1)
    end)
  end)
end
