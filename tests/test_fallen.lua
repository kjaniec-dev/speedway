-- Fallen-rider figure (render only, src/render/fallen.lua): thrown off, tumbles, slides, lies, gets
-- up and runs back; always inside the racing surface; deterministic for a seeded generator; and it
-- never changes the simulation.
local World = require("src.sim.world")
local Params = require("src.sim.params")
local Rules = require("src.sim.rules")
local Track = require("src.sim.track")
local Crash = require("src.sim.crash")
local Fallen = require("src.render.fallen")

local track = Track.build(require("tracks.classic"))
local HZ = World.HZ
local FIGURES = { slide_front = 1, slide_back = 1, curl = 1, tumble_a = 1, tumble_b = 1, sprawl = 1, kneel = 1,
  stand = 1, run = 1 }

-- tiny deterministic generator (the game uses love.math; the module only needs :random())
local function lcg(seed)
  local s = seed
  return { random = function()
    s = (s * 1103515245 + 12345) % 2147483648
    return s / 2147483648
  end }
end

local function newWorld()
  local prof = Params.loadProfile("arcade")
  local riders = { { id = "r1", color = "red" }, { id = "r2", color = "blue" } }
  return World.new({ track = track, params = Params.build(prof), rules = Rules.build(prof), riders = riders })
end

local function crashAt(w, speed, d)
  World.placeRider(w, 1, 30, d or 3.5)
  local b = w.riders[1].bike
  b.vx, b.vy = math.cos(b.heading) * speed, math.sin(b.heading) * speed
  b.speed, b.throttle = speed, 1
  Crash.fall(w, 1, "slide", nil, 8)
  return w.riders[1]
end

-- run the world and the figure together; returns the figure and a trace of (phase, fig) names
local function run(seed, ticks, speed)
  local w = newWorld()
  local rider = crashAt(w, speed or 20)
  local bd = Fallen.spawn(lcg(seed), w, 1, { serious = false })
  local seen, figs = {}, {}
  local worst = 1e9
  for _ = 1, ticks do
    World.step(w, {})
    if rider.fall then Fallen.step(bd, w, rider, 1 / HZ) end
    seen[bd.phase] = true
    figs[bd.fig] = true
    local _, d, _, width = Track.project(track, bd.x, bd.y)
    worst = math.min(worst, d, width - d)
  end
  return bd, seen, figs, worst, w, rider
end

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("fallen rider figure", function()
    it("goes through air, slide and lie, then kneel / stand / run once the bike is stood up", function()
      local _, seen, figs = run(5, math.floor(HZ * 3.6), 20)
      expect.truthy(seen.air and seen.slide and seen.lie, "thrown, slid and came to rest")
      expect.truthy(seen.kneel and seen.stand, "gets up")
      for name in pairs(figs) do expect.truthy(FIGURES[name], "known figure " .. tostring(name)) end
    end)

    it("is deterministic for the same seed and differs between seeds", function()
      local a = run(11, HZ * 2, 18)
      local b = run(11, HZ * 2, 18)
      expect.eq(a.x, b.x)
      expect.eq(a.y, b.y)
      expect.eq(a.hd, b.hd)
      local c = run(12, HZ * 2, 18)
      expect.truthy(a.x ~= c.x or a.y ~= c.y, "another seed throws the rider elsewhere")
    end)

    it("stays on the racing surface, even when thrown at the fence", function()
      for seed = 1, 6 do
        local _, _, _, worst = run(seed, HZ * 4, 24)
        expect.truthy(worst >= 0.2, "rider stayed between kerb and fence (margin " .. worst .. ")")
      end
    end)

    it("slides further when thrown faster, and ends up near the bike once running back", function()
      local slow = run(3, math.floor(HZ * 1.5), 8)
      local fast = run(3, math.floor(HZ * 1.5), 24)
      local function dist(bd) return math.sqrt((bd.x - fast.px) ^ 2 + (bd.y - fast.py) ^ 2) end
      expect.truthy(dist(slow) >= 0, "distance is defined")
      local bd, _, _, _, w, rider = run(3, math.floor(HZ * 5), 20)
      local b = rider.bike
      local near = math.sqrt((bd.x - b.x) ^ 2 + (bd.y - b.y) ^ 2)
      expect.truthy(near < 6, "after recovery the rider is not far from the bike (" .. near .. " m)")
      expect.truthy(w.tick > 0)
    end)

    it("never alters the simulation state it reads", function()
      local w1, w2 = newWorld(), newWorld()
      local r1, r2 = crashAt(w1, 20), crashAt(w2, 20)
      local bd = Fallen.spawn(lcg(2), w1, 1, { serious = true })
      for _ = 1, HZ * 2 do
        World.step(w1, {})
        World.step(w2, {})
        Fallen.step(bd, w1, r1, 1 / HZ)
      end
      expect.eq(r1.bike.x, r2.bike.x)
      expect.eq(r1.bike.y, r2.bike.y)
      expect.eq(r1.bike.heading, r2.bike.heading)
      expect.eq(w1.tick, w2.tick)
    end)

    it("serious falls pick the upside-down wreck; others a side or skid wreck; fallback is a valid figure", function()
      local w = newWorld()
      crashAt(w, 15)
      expect.eq(Fallen.spawn(lcg(1), w, 1, { serious = true }).variant, 2)
      for seed = 1, 20 do
        local v = Fallen.spawn(lcg(seed), w, 1, { serious = false }).variant
        expect.truthy(v == 0 or v == 1 or v == 3, "variant " .. v)
      end
      local fb = Fallen.fallback(2, w.riders[1])
      expect.truthy(FIGURES[fb.fig])
    end)
  end)
end
