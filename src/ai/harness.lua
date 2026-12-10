-- Headless heat runner: puts AI riders into a Heat and rides it to the end, collecting
-- statistics. Used by tools/heatsim.lua, the competition simulator and the tests.
-- Pure Lua 5.1.
local Heat = require("src.sim.heat")
local World = require("src.sim.world")
local Params = require("src.sim.params")
local Rules = require("src.sim.rules")
local Track = require("src.sim.track")
local Racer = require("src.ai.racer")

local Harness = {}

local COLORS = { "red", "blue", "white", "yellow" }
local trackCache = {}

local function getTrack(id)
  if not trackCache[id] then trackCache[id] = Track.build(require("tracks." .. id)) end
  return trackCache[id]
end

-- spec = { profile, seed, track, gates = {g1..g4} (per slot), rulesOverride, params overrides,
--          riders = { { personality, difficulty, line, slide, human = false }, ... } }
-- onTick(heat, i, action) may replace a rider's action (for scripted humans).
function Harness.new(spec)
  local profile = Params.loadProfile(spec.profile or "arcade")
  local params = Params.build(profile, spec.params)
  local rules = Rules.build(profile, spec.rules)
  local hr, ais = {}, {}
  for i, r in ipairs(spec.riders) do
    hr[i] = { id = "r" .. i, color = COLORS[i], slot = i, gate = spec.gates and spec.gates[i] or i,
      human = r.human or false, name = COLORS[i]:upper() }
    ais[i] = Racer.new({ personality = r.personality, difficulty = r.difficulty,
      seed = (spec.seed or 1) * 31 + i, line = r.line, slide = r.slide, corner = r.corner,
      kerbPush = r.kerbPush, base = rules.ai.corner,
      pace = rules.ai.pace[r.personality or "technician"] })
  end
  local heat = Heat.new({ track = getTrack(spec.track or "classic"), params = params, rules = rules,
    seed = spec.seed or 1, riders = hr })
  return heat, ais
end

-- Ride a heat to its end. Returns heat, stats.
function Harness.run(spec)
  local heat, ais = Harness.new(spec)
  local n = #heat.riders
  local st = { riders = {}, contacts = 0, falls = 0, ticks = 0, causes = {} }
  for i = 1, n do
    st.riders[i] = { grass = 0, slide = 0, ticks = 0, falls = 0, contacts = 0, uSum = 0, maxBeta = 0, impacts = 0 }
  end
  local maxTicks = World.HZ * (spec.maxSeconds or 400)
  local w = heat.world
  while heat.phase ~= "done" and w.tick < maxTicks do
    local acts = {}
    for i = 1, n do
      acts[i] = Racer.act(ais[i], heat, i)
      if spec.onTick then acts[i] = spec.onTick(heat, i, acts[i]) or acts[i] end
    end
    local ev = Heat.step(heat, acts)
    if heat.phase == "racing" or heat.phase == "finishing" then
      for i = 1, n do
        local r, b = st.riders[i], w.riders[i].bike
        if not w.riders[i].out and not heat.riders[i].finished then
          r.ticks = r.ticks + 1
          if b.onGrass then r.grass = r.grass + 1 end
          if b.sliding then r.slide = r.slide + 1 end
          r.uSum = r.uSum + b.u
          r.maxBeta = math.max(r.maxBeta, math.abs(b.beta))
          if b.impact > 0.5 then r.impacts = r.impacts + 1 end
        end
      end
    end
    for _, e in ipairs(ev or {}) do
      if e.type == "contact" and e.closing > 0.5 then
        st.contacts = st.contacts + 1
        st.riders[e.a].contacts = st.riders[e.a].contacts + 1
        st.riders[e.b].contacts = st.riders[e.b].contacts + 1
      elseif e.type == "fall" then
        st.falls = st.falls + 1
        st.causes[e.cause] = (st.causes[e.cause] or 0) + 1
        st.riders[e.rider].falls = st.riders[e.rider].falls + 1
      end
    end
  end
  st.ticks = w.tick
  st.completed = heat.phase == "done"
  if not st.completed then Heat.finish(heat, "classified", "harness limit") end
  return heat, st
end

return Harness
