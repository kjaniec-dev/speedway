-- How many headings are enough? Renders the same riding pose at N = 32 / 48 / 64 / 96 headings and
-- measures (a) the worst rotation error a frame can have against the true heading, (b) how far the
-- bike's extremities (about 1.15 m from the centre) are off in pixels at that error, and (c) how many
-- pixels change from one frame to the next (the visible "step" when the heading ticks over).
--   luajit tools/art/headings_eval.lua [pose=4] [px_per_metre=17]
package.path = "./?.lua;" .. package.path
local Model = require("tools.art.model")
local Render = require("tools.art.render")
local Poses = require("tools.art.poses")

local pi = tonumber(arg[1]) or 4
local S = tonumber(arg[2]) or 17
local pose = Poses.riding[pi]
local vox = Render.voxelize(Model.build({ body = true, rider = true, legOut = pose.legOut, crouch = pose.crouch,
  shift = pose.shift, lean = pose.lean }), 0.02)
local CELL = 64

print(("pose %s at %d px/m"):format(pose.name, S))
print("headings  step(deg)  max error(deg)  extremity error(px)  changed px per step (avg / max)  px of 'jump' at tips")
for _, N in ipairs({ 32, 48, 64, 96 }) do
  local prev, first
  local sum, mx, cnt = 0, 0, 0
  for h = 0, N do
    local idx = h % N
    local codes = Render.sprite(vox, { S = S, ss = 4, cell = CELL, lean = pose.lean, pitch = pose.pitch,
      heading = idx * 2 * math.pi / N })
    if h == 0 then first = codes end
    if prev then
      local d = 0
      for i = 1, CELL * CELL do if (codes[i] ~= 0) ~= (prev[i] ~= 0) then d = d + 1 end end
      sum, mx, cnt = sum + d, math.max(mx, d), cnt + 1
    end
    prev = codes
  end
  local step = 360 / N
  local err = step / 2
  local tip = 1.15 * S * math.sin(math.rad(err))
  print(("%5d     %6.2f     %6.2f          %6.2f              %6.1f / %-6d             %5.2f"):format(
    N, step, err, tip, sum / cnt, mx, 1.15 * S * math.sin(math.rad(step))))
  _ = first
end
