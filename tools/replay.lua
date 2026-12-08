-- Replays a recorded session headlessly (saved in-game with F9 in dev mode) and checks
-- that the final state hash matches the recording.
-- Usage: luajit tools/replay.lua <path/to/replay.lua>
package.path = "./?.lua;./?/init.lua;" .. package.path

local World = require("src.sim.world")
local Actions = require("src.input.actions")
local serialize = require("src.core.serialize")

local path = arg[1] or error("usage: luajit tools/replay.lua <replay.lua>")
local data = dofile(path)
local w = World.new({ trackDef = require("tracks." .. data.track), params = data.params, seed = data.seed })
for _, c in ipairs(Actions.unpackStream(data.inputs)) do
  World.step(w, { Actions.decode(c) })
end
local h = serialize.hash(serialize.dump(World.snapshot(w)))
local L = w.riders[1].laps
local times = {}
for i, t in ipairs(L.lapTimes) do times[i] = string.format("%.3f", World.seconds(t)) end
print(string.format("ticks=%d laps=%d [%s] best=%s", w.tick, L.lap, table.concat(times, " "),
  L.bestLap and string.format("%.3f", World.seconds(L.bestLap)) or "-"))
print(string.format("hash %s (recorded %s) -> %s", h, data.final, h == data.final and "MATCH" or "MISMATCH"))
os.exit(h == data.final and 0 or 1)
