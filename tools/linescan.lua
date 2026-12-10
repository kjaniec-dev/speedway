-- Racing-line scan: one AI rider rides a 4-lap heat on each fixed line, alone on the track.
-- Shows how much the stadium surface and the handling profile favour a line (no traffic, so
-- this is pure line economics; traffic is what tools/heatsim.lua adds).
--
-- Usage: luajit tools/linescan.lua [surface=g1|g0] [difficulty=0.6]
--   g1 = the shipped Classic surface, g0 = the G0 surface (before the G1 rebalance)
package.path = "./?.lua;./?/init.lua;" .. package.path
local args = {}
for _, a in ipairs(arg) do
  local k, v = a:match("^(%w+)=(.*)$")
  if k then args[k] = v end
end
local def = require("tracks.classic")
if args.surface == "g0" then
  def.surface.grip = { { 0.0, 0.84 }, { 0.25, 0.97 }, { 0.6, 1.03 }, { 1.0, 1.12 } }
end
local difficulty = tonumber(args.difficulty) or 0.6
local Harness = require("src.ai.harness")
local Rules = require("src.sim.rules")
local Params = require("src.sim.params")

local lines = { 0.15, 0.25, 0.35, 0.45, 0.55, 0.65, 0.75, 0.88 }
print(string.format("surface=%s difficulty=%.2f (4-lap time in s, grass %% of the time)", args.surface or "g1", difficulty))
for _, profile in ipairs({ "arcade", "simulation" }) do
  local base = Rules.build(Params.loadProfile(profile)).ai.corner
  local best, worst, cells = math.huge, 0, {}
  for _, u in ipairs(lines) do
    local heat, st = Harness.run({ profile = profile, seed = 1, gates = { 2 },
      riders = { { personality = "technician", line = u, difficulty = difficulty, base = base } } })
    local t = heat.result.entries[1].rawTime or 0
    local r = st.riders[1]
    cells[#cells + 1] = { u = u, t = t, g = 100 * r.grass / math.max(1, r.ticks) }
    if t < best then best = t end
    if t > worst then worst = t end
  end
  local row = {}
  for _, c in ipairs(cells) do row[#row + 1] = string.format("u%.2f %5.1f (%+.1f%%, g%.0f%%)", c.u, c.t, 100 * (c.t - best) / best, c.g) end
  print(string.format("%-10s fastest %.1f s, slowest +%.1f%%", profile, best, 100 * (worst - best) / best))
  for _, r in ipairs(row) do print("   " .. r) end
end
