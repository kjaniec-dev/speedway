-- Full-competition simulator: plays complete AI competitions through the same Session the
-- game uses and reports totals, termination and referee statistics.
--
-- Usage: luajit tools/compsim.lua [competitions=10] [heats=4] [profile=arcade|simulation|all] [difficulty=0.5]
package.path = "./?.lua;./?/init.lua;" .. package.path
local Session = require("src.app.session")
local World = require("src.sim.world")

local n = tonumber(arg[1]) or 10
local heats = tonumber(arg[2]) or 4
local profileArg = arg[3] or "all"
local difficulty = tonumber(arg[4]) or 0.5
local profiles = profileArg == "all" and { "arcade", "simulation" } or { profileArg }

local t0 = os.clock()
for _, profile in ipairs(profiles) do
  local champs = { 0, 0, 0, 0 }
  local shared, heatsPlayed, durSum, durMax = 0, 0, 0, 0
  local outcomes, codes = {}, {}
  local pointsBySlot = { 0, 0, 0, 0 }
  local restarts, unfinished = 0, 0
  for c = 1, n do
    local s = Session.new({ profile = profile, heats = heats, seed = c, difficulty = difficulty })
    local guard = 0
    while s.state ~= "final" do
      if s.state == "heat" then
        Session.step(s, nil)
        guard = guard + 1
        if guard > World.HZ * 60 * 30 * heats then unfinished = unfinished + 1 break end
      else
        if s.state == "result" then
          local r = s.result
          heatsPlayed = heatsPlayed + 1
          durSum = durSum + r.time
          durMax = math.max(durMax, r.time)
          outcomes[r.outcome] = (outcomes[r.outcome] or 0) + 1
          restarts = restarts + r.restarts
          for _, d in ipairs(r.decisions) do codes[d.code] = (codes[d.code] or 0) + 1 end
        end
        Session.advance(s)
      end
    end
    if s.state == "final" then
      for slot = 1, 4 do pointsBySlot[slot] = pointsBySlot[slot] + s.comp.points[slot] end
      if #s.winners > 1 then shared = shared + 1 end
      for _, w in ipairs(s.winners) do champs[w.slot] = champs[w.slot] + 1 / #s.winners end
    end
  end
  local oc, cc = {}, {}
  for k, v in pairs(outcomes) do oc[#oc + 1] = k .. "=" .. v end
  for k, v in pairs(codes) do cc[#cc + 1] = k .. "=" .. v end
  table.sort(oc); table.sort(cc)
  print(string.format("== %s: %d competitions x %d heats, difficulty %.2f", profile, n, heats, difficulty))
  print(string.format("  champions by slot (technician/aggressive/inside/outside): %.1f %.1f %.1f %.1f  (shared titles: %d)",
    champs[1], champs[2], champs[3], champs[4], shared))
  print(string.format("  avg points by slot: %.1f %.1f %.1f %.1f", pointsBySlot[1] / n, pointsBySlot[2] / n,
    pointsBySlot[3] / n, pointsBySlot[4] / n))
  print(string.format("  heats %d, avg %.1fs (max %.1fs), restarts %d, unfinished competitions %d", heatsPlayed,
    durSum / math.max(1, heatsPlayed), durMax, restarts, unfinished))
  print("  outcomes: " .. table.concat(oc, " ") .. " | referee: " .. table.concat(cc, " "))
end
print(string.format("(%.1fs cpu)", os.clock() - t0))
