-- Contact sheet of the baked poses for quick art iteration:
--   luajit tools/art/preview.lua out.png [team] [scale] [px_per_metre]
-- Rows = poses, columns = headings; drawn on a dirt-coloured background at an integer zoom.
package.path = "./?.lua;" .. package.path
local Model = require("tools.art.model")
local Render = require("tools.art.render")
local Poses = require("tools.art.poses")
local PNG = require("tools.art.png")

local out = arg[1] or "preview.png"
local team = arg[2] or "red"
local zoom = tonumber(arg[3]) or 3
local S = tonumber(arg[4]) or 17
local CELL = (S >= 16) and 48 or 40
local headings = { 0, 45, 90, 135, 180, 225, 270, 315 }
if arg[5] then headings = {}; for n in arg[5]:gmatch("%-?%d+") do headings[#headings + 1] = tonumber(n) end end
local only
if arg[6] then only = {}; for n in arg[6]:gmatch("%d+") do only[#only + 1] = tonumber(n) end end

local t0 = os.clock()
local bodyVox = {}
local frontVox = {}
for i, p in ipairs(Poses) do
  bodyVox[i] = Render.voxelize(Model.build({ body = true, rider = true, legOut = p.legOut, crouch = p.crouch, shift = p.shift }), 0.02)
  frontVox[i] = Render.voxelize(Model.build({ body = false, rider = false, front = true, steer = 0 }), 0.02)
end
io.stderr:write(("voxelized in %.1fs (%d shell voxels in pose 1)\n"):format(os.clock() - t0, bodyVox[1].n))

local poseList = only or {}
if not only then for i = 1, #Poses do poseList[i] = i end end
local cols, rows = #headings, #poseList
local W, H = cols * CELL * zoom, rows * CELL * zoom
local img = {}
local bg = { 150, 104, 70 }
for y = 0, H - 1 do
  for x = 0, W - 1 do
    local o = (y * W + x) * 4
    local n = ((math.floor(x / zoom) + math.floor(y / zoom)) % 2 == 0) and 0 or -4
    img[o + 1], img[o + 2], img[o + 3], img[o + 4] = bg[1] + n, bg[2] + n, bg[3] + n, 255
  end
end

local function blit(rgba, cx, cy, alphaMul, tint)
  for y = 0, CELL - 1 do
    for x = 0, CELL - 1 do
      local o = (y * CELL + x) * 4
      local a = rgba[o + 4]
      if a > 0 then
        for dy = 0, zoom - 1 do
          for dx = 0, zoom - 1 do
            local q = (((cy + y) * zoom + dy) * W + (cx + x) * zoom + dx) * 4
            local aa = (a / 255) * (alphaMul or 1)
            img[q + 1] = img[q + 1] * (1 - aa) + (tint and tint[1] or rgba[o + 1]) * aa
            img[q + 2] = img[q + 2] * (1 - aa) + (tint and tint[2] or rgba[o + 2]) * aa
            img[q + 3] = img[q + 3] * (1 - aa) + (tint and tint[3] or rgba[o + 3]) * aa
          end
        end
      end
    end
  end
end

for r, pi in ipairs(poseList) do
  local p = Poses[pi]
  for c, hd in ipairs(headings) do
    local heading = math.rad(hd)
    local cx, cy = (c - 1) * CELL, (r - 1) * CELL
    local body, shadow = Render.sprite(bodyVox[pi], { S = S, ss = 4, cell = CELL, lean = p.lean, heading = heading, shadow = true })
    local front = Render.sprite(frontVox[pi], { S = S, ss = 4, cell = CELL, lean = p.lean, heading = heading })
    -- shadow
    local sh = {}
    for i = 1, CELL * CELL * 4 do sh[i] = 0 end
    for i = 1, CELL * CELL do
      local v = shadow[i]
      if v > 0 then sh[(i - 1) * 4 + 1], sh[(i - 1) * 4 + 2], sh[(i - 1) * 4 + 3], sh[(i - 1) * 4 + 4] = 20, 10, 10, (v == 2) and 255 or 150 end
    end
    blit(sh, cx, cy, 0.42)
    local frgba = Render.colourize(front, CELL, team)
    blit(frgba, cx, cy)
    local brgba = Render.colourize(body, CELL, team)
    blit(brgba, cx, cy)
  end
end

PNG.write(out, W, H, img)
io.stderr:write(("wrote %s (%dx%d) in %.1fs\n"):format(out, W, H, os.clock() - t0))
