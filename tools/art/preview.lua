-- Contact sheet of the baked poses for quick art iteration (no atlas needed):
--   luajit tools/art/preview.lua out.png [set] [team] [zoom] [px_per_metre] ["h1,h2,..."] ["i1,i2,.."]
--     set      riding (default) | wreck | figure
--     team     red | blue | white | yellow
--     headings in degrees, pose / variant / figure indexes (1-based)
-- Rows = poses, columns = headings; drawn on a dirt-coloured background at an integer zoom.
package.path = "./?.lua;" .. package.path
local Model = require("tools.art.model")
local Render = require("tools.art.render")
local Poses = require("tools.art.poses")
local PNG = require("tools.art.png")

local out = arg[1] or "preview.png"
local set = arg[2] or "riding"
local team = arg[3] or "red"
local zoom = tonumber(arg[4]) or 3
local S = tonumber(arg[5]) or 17
local CELL = (S >= 16) and 64 or 52
local headings = { 0, 45, 90, 135, 180, 225, 270, 315 }
if arg[6] and arg[6] ~= "" then headings = {}; for n in arg[6]:gmatch("%-?%d+") do headings[#headings + 1] = tonumber(n) end end
local only
if arg[7] and arg[7] ~= "" then only = {}; for n in arg[7]:gmatch("%d+") do only[#only + 1] = tonumber(n) end end

local t0 = os.clock()
local entries = {}
if set == "riding" then
  for i, p in ipairs(Poses.riding) do entries[i] = { name = p.name, opts = { lean = p.lean, pitch = p.pitch }, build = {
    body = true, rider = true, legOut = p.legOut, crouch = p.crouch, shift = p.shift, lean = p.lean }, front = true } end
elseif set == "wreck" then
  for i, w in ipairs(Poses.wrecks) do entries[i] = { name = w.name, opts = { lean = w.lean, oy = w.oy, oz = w.oz },
    build = { body = true, rider = false, front = true, steer = w.steer } } end
else
  for i, n in ipairs(Poses.figures) do entries[i] = { name = n, opts = { lean = 0 }, build = { figure = n } } end
end
local list = only or {}
if not only then for i = 1, #entries do list[i] = i end end
for _, i in ipairs(list) do
  local e = entries[i]
  e.vox = Render.voxelize(Model.build(e.build), 0.02)
  if e.front then e.fvox = Render.voxelize(Model.build({ body = false, rider = false, front = true, steer = 0 }), 0.02) end
end
local cols, rows = #headings, #list
local W, H = cols * CELL * zoom, rows * CELL * zoom
local img = {}
local bg = { 150, 104, 70 }
for y = 0, H - 1 do
  for x = 0, W - 1 do
    local o = (y * W + x) * 4
    local n = ((math.floor(x / zoom / 4) + math.floor(y / zoom / 4)) % 2 == 0) and 0 or -4
    img[o + 1], img[o + 2], img[o + 3], img[o + 4] = bg[1] + n, bg[2] + n, bg[3] + n, 255
  end
end

local function blit(rgba, cx, cy, alphaMul)
  for y = 0, CELL - 1 do
    for x = 0, CELL - 1 do
      local o = (y * CELL + x) * 4
      local a = rgba[o + 4]
      if a > 0 then
        for dy = 0, zoom - 1 do
          for dx = 0, zoom - 1 do
            local q = (((cy + y) * zoom + dy) * W + (cx + x) * zoom + dx) * 4
            local aa = (a / 255) * (alphaMul or 1)
            img[q + 1] = img[q + 1] * (1 - aa) + rgba[o + 1] * aa
            img[q + 2] = img[q + 2] * (1 - aa) + rgba[o + 2] * aa
            img[q + 3] = img[q + 3] * (1 - aa) + rgba[o + 3] * aa
          end
        end
      end
    end
  end
end

for r, i in ipairs(list) do
  local e = entries[i]
  for c, hd in ipairs(headings) do
    local heading = math.rad(hd)
    local cx, cy = (c - 1) * CELL, (r - 1) * CELL
    local ro = { S = S, ss = 4, cell = CELL, heading = heading, shadow = true }
    for k, v in pairs(e.opts) do ro[k] = v end
    local body, shadow, depths = Render.sprite(e.vox, ro)
    body = Render.clean(body, CELL)
    local sh = {}
    for j = 1, CELL * CELL * 4 do sh[j] = 0 end
    for j = 1, CELL * CELL do
      local v = shadow[j]
      if v > 0 then sh[(j - 1) * 4 + 1], sh[(j - 1) * 4 + 2], sh[(j - 1) * 4 + 3], sh[(j - 1) * 4 + 4] = 20, 10, 10, (v == 2) and 255 or 150 end
    end
    blit(sh, cx, cy, 0.42)
    if e.fvox then
      local fo = { S = S, ss = 4, cell = CELL, heading = heading }
      for k, v in pairs(e.opts) do fo[k] = v end
      local front, _, fd = Render.sprite(e.fvox, fo)
      blit(Render.colourize(front, CELL, team, fd), cx, cy)
    end
    blit(Render.colourize(body, CELL, team, depths), cx, cy)
  end
end

PNG.write(out, W, H, img)
io.stderr:write(("wrote %s (%dx%d) in %.1fs\n"):format(out, W, H, os.clock() - t0))
