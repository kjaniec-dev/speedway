-- Headless simulation tool: runs line-following bots without rendering and reports
-- lap times, speeds, slide angles and boundary impacts per racing line and profile.
--
-- Usage: luajit tools/simrun.lua [laps=4] [track=classic] [profile=all] [slide=0|1]
package.path = "./?.lua;./?/init.lua;" .. package.path

local World = require("src.sim.world")
local Params = require("src.sim.params")
local LineBot = require("src.ai.linebot")

local laps = tonumber(arg[1]) or 4
local trackId = arg[2] or "classic"
local profileArg = arg[3] or "all"
local useSlide = arg[4] == "1"

local profiles = profileArg == "all" and { "arcade", "simulation" } or { profileArg }
local lines = { { "inside", 0.18 }, { "middle", 0.45 }, { "outside", 0.75 } }

local function run(profileId, u)
  local params = Params.build(Params.loadProfile(profileId))
  local world = World.new({ trackDef = require("tracks." .. trackId), params = params, seed = 1 })
  local bot = LineBot.new({ u = u, slide = useSlide })
  local maxTicks = World.HZ * 30 * (laps + 1)
  local stats = { maxBeta = 0, maxSpeed = 0, impacts = 0, slideTicks = 0, ticks = 0, grass = 0, uSum = 0 }
  local b = world.riders[1].bike
  while world.riders[1].laps.lap < laps and world.tick < maxTicks do
    World.step(world, { LineBot.act(bot, world, 1) })
    stats.ticks = stats.ticks + 1
    stats.maxBeta = math.max(stats.maxBeta, math.abs(b.beta))
    stats.maxSpeed = math.max(stats.maxSpeed, b.speed)
    if b.impact > 0.5 then stats.impacts = stats.impacts + 1 end
    if b.sliding then stats.slideTicks = stats.slideTicks + 1 end
    if b.onGrass then stats.grass = stats.grass + 1 end
    stats.uSum = stats.uSum + b.u
    for _, v in ipairs({ b.x, b.y, b.vx, b.vy, b.heading }) do
      if v ~= v then error("NaN in simulation at tick " .. world.tick) end
    end
  end
  return world.riders[1].laps, stats
end

local t0 = os.clock()
print(string.format("track=%s laps=%d slideButton=%s", trackId, laps, tostring(useSlide)))
for _, pid in ipairs(profiles) do
  local bestByLine = {}
  for _, line in ipairs(lines) do
    local L, st = run(pid, line[2])
    local times = {}
    for i, t in ipairs(L.lapTimes) do times[i] = string.format("%.2f", World.seconds(t)) end
    local best = L.bestLap and World.seconds(L.bestLap) or 0
    bestByLine[#bestByLine + 1] = best
    print(string.format(
      "%-10s %-8s laps=%d best=%6.2fs  [%s]  vmax=%4.1f  maxSlip=%3.0fdeg  sliding=%3.0f%%  avgU=%.2f"
        .. "  impacts=%d grass=%d",
      pid, line[1], L.lap, best, table.concat(times, " "), st.maxSpeed, math.deg(st.maxBeta),
      100 * st.slideTicks / math.max(1, st.ticks), st.uSum / math.max(1, st.ticks), st.impacts, st.grass))
  end
  local lo, hi = math.huge, 0
  for _, v in ipairs(bestByLine) do lo, hi = math.min(lo, v), math.max(hi, v) end
  print(string.format("%-10s line spread: %.1f%%", pid, 100 * (hi - lo) / lo))
end
print(string.format("(%.2fs cpu)", os.clock() - t0))
