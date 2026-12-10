-- Competitive heat simulator: many headless 4-rider AI heats with gate rotation.
-- Reports win rate and finishing position by gate and by racing line / personality,
-- lap times, grass and slide time, contacts, falls, heat duration and referee decisions.
--
-- Usage: luajit tools/heatsim.lua [heats=40] [profile=arcade|simulation|all] [mode=mixed|lines|same]
--   mixed : technician / aggressive / inside / outside (slots 1-4), gates rotate per heat
--   lines : four fixed-line riders u=.18 .45 .62 .75, gates rotate
--   same  : four technicians (pure gate / slot bias test)
-- Options: difficulty=0.5 slide=0..1 track=classic seed=1 grip=g0 (G0 surface and no gate stagger)
--          stagger=m gripi=.. gripo=.. startat=.. (exploration overrides)
package.path = "./?.lua;./?/init.lua;" .. package.path
local Harness = require("src.ai.harness")
local World = require("src.sim.world")

local args = {}
for _, a in ipairs(arg) do
  local k, v = a:match("^(%w+)=(.*)$")
  if k then args[k] = v else args[#args + 1] = a end
end
local heats = tonumber(args[1]) or 40
local profileArg = args[2] or "arcade"
local mode = args[3] or "mixed"
local difficulty = tonumber(args.difficulty) or 0.5
local slide = tonumber(args.slide)
local corner = tonumber(args.corner)
local kerbPush = tonumber(args.kerb)
local trackId = args.track or "classic"
local seed0 = tonumber(args.seed) or 1
if args.grip == "g0" then -- the G0 Classic surface, for before/after comparisons
  local def = require("tracks." .. trackId)
  def.surface.grip = { { 0.0, 0.84 }, { 0.25, 0.97 }, { 0.6, 1.03 }, { 1.0, 1.12 } }
  if def.start then def.start.stagger = 0 end
end
if args.gripo then local g = require("tracks." .. trackId).surface.grip g[#g][2] = tonumber(args.gripo) end
if args.gripi then local g = require("tracks." .. trackId).surface.grip g[1][2] = tonumber(args.gripi) end
if args.hold then require("src.ai.racer").START_HOLD = tonumber(args.hold) end
if args.stagger then require("tracks." .. trackId).start.stagger = tonumber(args.stagger) end
if args.startat then require("tracks." .. trackId).start.at = tonumber(args.startat) end

local profiles = profileArg == "all" and { "arcade", "simulation" } or { profileArg }

local function riderSpecs()
  local out = {}
  if mode == "lines" then
    for i, u in ipairs({ 0.18, 0.45, 0.62, 0.75 }) do
      out[i] = { personality = "technician", line = u, difficulty = difficulty, slide = slide, corner = corner, kerbPush = kerbPush, label = string.format("u%.2f", u) }
    end
  elseif mode == "same" then
    for i = 1, 4 do out[i] = { personality = "technician", difficulty = difficulty, slide = slide, corner = corner, kerbPush = kerbPush, label = "tech" .. i } end
  else
    for i, p in ipairs({ "technician", "aggressive", "inside", "outside" }) do
      out[i] = { personality = p, difficulty = difficulty, slide = slide, corner = corner, kerbPush = kerbPush, label = p }
    end
  end
  return out
end

local function newAcc() return { n = 0, wins = 0, pos = 0, pts = 0, time = 0, timeN = 0, grass = 0, slide = 0, ticks = 0, falls = 0, contacts = 0, excl = 0, pen = 0 } end

local t0 = os.clock()
for _, profile in ipairs(profiles) do
  local specs = riderSpecs()
  local byGate, bySlot = {}, {}
  for g = 1, 4 do byGate[g] = newAcc(); bySlot[g] = newAcc() end
  local dur, durMin, durMax, incomplete = 0, math.huge, 0, 0
  local outcomes, decisions, restarts, contactsTot, fallsTot = {}, {}, 0, 0, 0
  local causes = {}
  local lapTimes = { {}, {}, {}, {} }
  for hI = 1, heats do
    local gates = {}
    for s = 1, 4 do gates[s] = (s - 1 + hI - 1) % 4 + 1 end
    local heat, st = Harness.run({ profile = profile, seed = seed0 * 1000 + hI, track = trackId, gates = gates,
      riders = specs })
    if not st.completed then incomplete = incomplete + 1 end
    local res = heat.result
    outcomes[res.outcome] = (outcomes[res.outcome] or 0) + 1
    restarts = restarts + res.restarts
    dur = dur + res.time; durMin = math.min(durMin, res.time); durMax = math.max(durMax, res.time)
    contactsTot = contactsTot + st.contacts; fallsTot = fallsTot + st.falls
    for k, v in pairs(st.causes) do causes[k] = (causes[k] or 0) + v end
    for _, d in ipairs(heat.decisions) do decisions[d.code] = (decisions[d.code] or 0) + 1 end
    for _, e in ipairs(res.entries) do
      for _, acc in ipairs({ byGate[e.gate], bySlot[e.slot] }) do
        acc.n = acc.n + 1
        if e.position then
          acc.pos = acc.pos + e.position
          if e.position == 1 then acc.wins = acc.wins + 1 end
        end
        acc.pts = acc.pts + e.points
        if e.rawTime then acc.time = acc.time + e.rawTime; acc.timeN = acc.timeN + 1 end
        if e.excluded then acc.excl = acc.excl + 1 end
        acc.pen = acc.pen + e.penalty
        local r = st.riders[e.rider]
        acc.grass, acc.slide, acc.ticks = acc.grass + r.grass, acc.slide + r.slide, acc.ticks + r.ticks
        acc.falls, acc.contacts = acc.falls + r.falls, acc.contacts + r.contacts
      end
      local L = heat.world.riders[e.rider].laps
      for _, t in ipairs(L.lapTimes) do lapTimes[e.slot][#lapTimes[e.slot] + 1] = t / World.HZ end
    end
  end
  print(string.format("== profile=%s mode=%s heats=%d difficulty=%.2f seed=%d track=%s", profile, mode, heats, difficulty, seed0, trackId))
  local function row(label, a)
    print(string.format("  %-12s n=%3d wins=%5.1f%% avgPos=%.2f avgPts=%.2f time=%6.2fs grass=%4.1f%% slide=%4.1f%% falls/h=%.2f contacts/h=%.1f excl=%d pen=%.1fs",
      label, a.n, 100 * a.wins / math.max(1, a.n), a.pos / math.max(1, a.n), a.pts / math.max(1, a.n),
      a.time / math.max(1, a.timeN), 100 * a.grass / math.max(1, a.ticks), 100 * a.slide / math.max(1, a.ticks),
      a.falls / math.max(1, a.n), a.contacts / math.max(1, a.n), a.excl, a.pen / math.max(1, a.n)))
  end
  print(" by gate (1 = inside):")
  for g = 1, 4 do row("gate " .. g, byGate[g]) end
  print(" by slot / rider:")
  for s = 1, 4 do row(specs[s].label, bySlot[s]) end
  print(" lap times (best / median) by slot:")
  for s = 1, 4 do
    table.sort(lapTimes[s])
    local L = lapTimes[s]
    print(string.format("  %-12s best %.2f  median %.2f  n=%d", specs[s].label, L[1] or 0, L[math.ceil(#L / 2)] or 0, #L))
  end
  local ds = {}
  for k, v in pairs(decisions) do ds[#ds + 1] = k .. "=" .. v end
  table.sort(ds)
  local os_ = {}
  for k, v in pairs(outcomes) do os_[#os_ + 1] = k .. "=" .. v end
  print(string.format(" heat time avg %.1fs (min %.1f, max %.1f)  incomplete=%d  restarts/heat=%.2f  contacts/heat=%.1f falls/heat=%.2f",
    dur / heats, durMin, durMax, incomplete, restarts / heats, contactsTot / heats, fallsTot / heats))
  local cs = {}
  for k, v in pairs(causes) do cs[#cs + 1] = k .. "=" .. v end
  table.sort(cs)
  print(" outcomes: " .. table.concat(os_, " ") .. "   decisions: " .. table.concat(ds, " ") .. "   fall causes: " .. table.concat(cs, " "))
end
print(string.format("(%.1fs cpu)", os.clock() - t0))
