-- G2 closeout evidence: per-tick hash of full AI competitions (World.snapshot + actions + sim RNG state).
-- Usage (once per tree and interpreter, then compare):  luajit docs/g2-determinism-trace.lua <repo-root> [seeds=6]
local repo = arg[1]; local N = tonumber(arg[2]) or 6
package.path = repo .. "/?.lua;" .. repo .. "/?/init.lua;" .. package.path
local Session = require("src.app.session")
local S = require("src.core.serialize")
local World = require("src.sim.world")
for _, profile in ipairs({ "arcade", "simulation" }) do
  for seed = 1, N do
    local s = Session.new({ profile = profile, heats = 4, seed = seed, difficulty = 0.5 })
    local acc, ticks = 0, 0
    while s.state ~= "final" do
      if s.state == "heat" then
        local _, acts = Session.step(s, nil)
        ticks = ticks + 1
        local snap = s.heat.world and World.snapshot(s.heat.world)
        acc = (acc * 31 + tonumber(S.hash(S.dump({ snap, acts })), 16)) % 2147483629
      else Session.advance(s) end
    end
    print(profile, seed, ticks, acc, table.concat(s.comp.points, ","))
  end
end
