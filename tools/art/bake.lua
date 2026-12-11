-- Bakes the bike + rider sprite atlases used by the game.
--   luajit tools/art/bake.lua [m|s|all]        (from the repository root)
-- Output: assets/sprites/bike_<size>_<page>.png + assets/sprites/bike_<size>.lua (frame metadata).
-- Everything is generated from tools/art/model.lua; the PNGs are checked in so the game (and the
-- browser build) never needs the baker. Sets:
--   body_<team>   bike + rider, riding poses x HEADINGS          shadow       matching ground shadow
--   front         front wheel / fork / bars, pose x steer x HEADINGS (drawn over the body)
--   wreck_<team>  the bike lying on the ground, variant x HEADINGS   wreckshadow
--   rider_<team>  the fallen / getting-up rider, figure x RHEADINGS  ridershadow
package.path = "./?.lua;" .. package.path
local Model = require("tools.art.model")
local Render = require("tools.art.render")
local Poses = require("tools.art.poses")
local Palette = require("tools.art.palette")
local PNG = require("tools.art.png")

local N = 64 -- bike headings (5.6 degrees)
local NR = 32 -- rider-figure headings (11.25 degrees)
local STEERS = { -0.40, -0.20, 0, 0.20, 0.40 }
local SIZES = {
  m = { S = 17, cell = 48, shadowCell = 56, bigCell = 64 }, -- 640x512 layout
  s = { S = 13, cell = 40, shadowCell = 46, bigCell = 52 }, -- 512x384 layout
}
local PAGE = 2048

local function now() return os.clock() end

local function packAtlas(items)
  table.sort(items, function(a, b)
    if a.h ~= b.h then return a.h > b.h end
    return a.order < b.order
  end)
  local pages, page = {}, nil
  local function newPage()
    page = { w = PAGE, h = 0, x = 0, y = 0, rowH = 0, items = {} }
    pages[#pages + 1] = page
  end
  newPage()
  for _, it in ipairs(items) do
    if it.w > 0 then
      if page.x + it.w + 1 > PAGE then
        page.y = page.y + page.rowH + 1
        page.x, page.rowH = 0, 0
      end
      if page.y + it.h + 1 > PAGE then newPage() end
      it.page, it.x, it.y = #pages, page.x, page.y
      page.x = page.x + it.w + 1
      if it.h > page.rowH then page.rowH = it.h end
      page.h = math.max(page.h, page.y + it.h + 1)
      page.items[#page.items + 1] = it
    end
  end
  return pages
end

local function crop(rgba, cell, box)
  local x0, y0, x1, y1 = box[1], box[2], box[3], box[4]
  local w, h = x1 - x0 + 1, y1 - y0 + 1
  local out = {}
  for y = 0, h - 1 do
    for x = 0, w - 1 do
      local s = ((y0 + y) * cell + x0 + x) * 4
      local d = (y * w + x) * 4
      out[d + 1], out[d + 2], out[d + 3], out[d + 4] = rgba[s + 1], rgba[s + 2], rgba[s + 3], rgba[s + 4]
    end
  end
  return out, w, h
end

local function shadowRGBA(shadow, scell)
  local srgba = {}
  local x0, y0, x1, y1 = scell, scell, -1, -1
  for i = 1, scell * scell * 4 do srgba[i] = 0 end
  for y = 0, scell - 1 do
    for x = 0, scell - 1 do
      local v = shadow[y * scell + x + 1]
      if v > 0 then
        local o = (y * scell + x) * 4
        srgba[o + 1], srgba[o + 2], srgba[o + 3] = 0, 0, 0
        srgba[o + 4] = (v == 2) and 255 or 150
        if x < x0 then x0 = x end
        if y < y0 then y0 = y end
        if x > x1 then x1 = x end
        if y > y1 then y1 = y end
      end
    end
  end
  return srgba, x1 >= 0 and { x0, y0, x1, y1 } or nil
end

local function bakeSize(id, cfg)
  local t0 = now()
  local S, cell, scell, bcell = cfg.S, cfg.cell, cfg.shadowCell, cfg.bigCell
  local items = {}
  local order = 0
  local function add(set, idx, rgba, c, box)
    order = order + 1
    local it = { set = set, idx = idx, order = order, w = 0, h = 0 }
    if box then
      local data, w, h = crop(rgba, c, box)
      it.data, it.w, it.h = data, w, h
      it.ox, it.oy = box[1] - c / 2, box[2] - c / 2
    end
    items[#items + 1] = it
    return it
  end
  local function log(msg) io.stderr:write(("  [%s] %s %.0fs\n"):format(id, msg, now() - t0)) end

  -- riding poses: one body voxel model per pose, one front assembly per (pose, steer)
  local rp = Poses.riding
  for pi, pose in ipairs(rp) do
    local bodyVox = Render.voxelize(Model.build({ body = true, rider = true, legOut = pose.legOut, crouch = pose.crouch,
      shift = pose.shift, lean = pose.lean }), 0.02)
    local frontVox = {}
    for s, a in ipairs(STEERS) do
      frontVox[s] = Render.voxelize(Model.build({ body = false, rider = false, front = true, steer = a }), 0.02)
    end
    for h = 0, N - 1 do
      local heading = h * 2 * math.pi / N
      local ro = { S = S, ss = 4, cell = cell, lean = pose.lean, pitch = pose.pitch, heading = heading, shadow = true, shadowCell = scell }
      local codes, shadow, depths = Render.sprite(bodyVox, ro)
      codes = Render.clean(codes, cell)
      for _, team in ipairs(Palette.TEAM_ORDER) do
        local rgba, box = Render.colourize(codes, cell, team, depths)
        add("body_" .. team, (pi - 1) * N + h, rgba, cell, box)
      end
      local srgba, sbox = shadowRGBA(shadow, scell)
      add("shadow", (pi - 1) * N + h, srgba, scell, sbox)
      for s = 1, #STEERS do
        local fcodes, _, fdepths = Render.sprite(frontVox[s], { S = S, ss = 4, cell = cell, lean = pose.lean, pitch = pose.pitch, heading = heading })
        local rgba, box = Render.colourize(fcodes, cell, "red", fdepths) -- the front assembly has no team material
        add("front", ((pi - 1) * #STEERS + (s - 1)) * N + h, rgba, cell, box)
      end
    end
    log(("riding pose %d/%d (%s)"):format(pi, #rp, pose.name))
  end

  -- wrecks: the bike on the ground
  for wi, w in ipairs(Poses.wrecks) do
    local vox = Render.voxelize(Model.build({ body = true, rider = false, front = true, steer = w.steer }), 0.02)
    for h = 0, N - 1 do
      local heading = h * 2 * math.pi / N
      local codes, shadow, depths = Render.sprite(vox, { S = S, ss = 4, cell = bcell, lean = w.lean, oy = w.oy, oz = w.oz,
        heading = heading, shadow = true, shadowCell = bcell })
      codes = Render.clean(codes, bcell)
      for _, team in ipairs(Palette.TEAM_ORDER) do
        local rgba, box = Render.colourize(codes, bcell, team, depths)
        add("wreck_" .. team, (wi - 1) * N + h, rgba, bcell, box)
      end
      local srgba, sbox = shadowRGBA(shadow, bcell)
      add("wreckshadow", (wi - 1) * N + h, srgba, bcell, sbox)
    end
    log(("wreck %d/%d (%s)"):format(wi, #Poses.wrecks, w.name))
  end

  -- the fallen / getting-up rider
  for fi, name in ipairs(Poses.figures) do
    local vox = Render.voxelize(Model.build({ figure = name }), 0.02)
    for h = 0, NR - 1 do
      local heading = h * 2 * math.pi / NR
      local codes, shadow, depths = Render.sprite(vox, { S = S, ss = 4, cell = bcell, lean = 0, heading = heading, shadow = true, shadowCell = bcell })
      codes = Render.clean(codes, bcell)
      for _, team in ipairs(Palette.TEAM_ORDER) do
        local rgba, box = Render.colourize(codes, bcell, team, depths)
        add("rider_" .. team, (fi - 1) * NR + h, rgba, bcell, box)
      end
      local srgba, sbox = shadowRGBA(shadow, bcell)
      add("ridershadow", (fi - 1) * NR + h, srgba, bcell, sbox)
    end
    log(("figure %d/%d (%s)"):format(fi, #Poses.figures, name))
  end

  local pages = packAtlas(items)
  local meta = { "-- GENERATED by tools/art/bake.lua - do not edit.\nreturn {\n" }
  meta[#meta + 1] = ("  px = %d, n = %d, nr = %d, cell = %d, shadowCell = %d, k = %s,\n"):format(S, N, NR, cell, scell, tostring(Render.K))
  local function list(t, f)
    local o = {}
    for i, v in ipairs(t) do o[i] = f(v) end
    return table.concat(o, ", ")
  end
  meta[#meta + 1] = "  steers = { " .. list(STEERS, tostring) .. " },\n"
  meta[#meta + 1] = "  poses = { " .. list(rp, function(p)
    return ("{ name = %q, lean = %s, legOut = %s, pitch = %s }"):format(p.name, p.lean, p.legOut, p.pitch or 0)
  end) .. " },\n"
  meta[#meta + 1] = "  wrecks = { " .. list(Poses.wrecks, function(w) return ("%q"):format(w.name) end) .. " },\n"
  meta[#meta + 1] = "  figures = { " .. list(Poses.figures, function(n) return ("%q"):format(n) end) .. " },\n"
  meta[#meta + 1] = "  pages = { "
  os.execute("mkdir -p assets/sprites")
  for pi, pg in ipairs(pages) do
    local file = ("bike_%s_%d.png"):format(id, pi)
    meta[#meta + 1] = ("%q%s "):format(file, pi < #pages and "," or "")
    -- compose the page image
    local H = math.min(PAGE, math.ceil(pg.h / 4) * 4)
    local img = {}
    for i = 1, PAGE * H * 4 do img[i] = 0 end
    for _, it in ipairs(pg.items) do
      for y = 0, it.h - 1 do
        for x = 0, it.w - 1 do
          local s = (y * it.w + x) * 4
          local d = ((it.y + y) * PAGE + it.x + x) * 4
          img[d + 1], img[d + 2], img[d + 3], img[d + 4] = it.data[s + 1], it.data[s + 2], it.data[s + 3], it.data[s + 4]
        end
      end
    end
    pg.H = H
    PNG.write("assets/sprites/" .. file, PAGE, H, img)
    -- the writer stores uncompressed blocks: recompress losslessly when ImageMagick is around
    os.execute(("convert assets/sprites/%s -strip -define png:compression-level=9 assets/sprites/%s 2>/dev/null"):format(file, file))
  end
  meta[#meta + 1] = "},\n  pageSize = { "
  for pi, pg in ipairs(pages) do meta[#meta + 1] = ("{ %d, %d }%s "):format(PAGE, pg.H, pi < #pages and "," or "") end
  meta[#meta + 1] = "},\n  sets = {\n"
  -- frames per set: flat { page, x, y, w, h, ox, oy } * count
  local bySet = {}
  for _, it in ipairs(items) do
    bySet[it.set] = bySet[it.set] or {}
    bySet[it.set][it.idx] = it
  end
  local names = {}
  for name in pairs(bySet) do names[#names + 1] = name end
  table.sort(names)
  for _, name in ipairs(names) do
    local lst = bySet[name]
    local count = 0
    for idx in pairs(lst) do if idx + 1 > count then count = idx + 1 end end
    meta[#meta + 1] = ("    %s = { n = %d, f = {"):format(name, count)
    for idx = 0, count - 1 do
      local it = lst[idx]
      if it and it.w > 0 then
        meta[#meta + 1] = ("%d,%d,%d,%d,%d,%d,%d,"):format(it.page, it.x, it.y, it.w, it.h, it.ox, it.oy)
      else
        meta[#meta + 1] = "0,0,0,0,0,0,0,"
      end
      if idx % 4 == 3 then meta[#meta + 1] = "\n      " end
    end
    meta[#meta + 1] = "} },\n"
  end
  meta[#meta + 1] = "  },\n}\n"
  local f = assert(io.open("assets/sprites/bike_" .. id .. ".lua", "w"))
  f:write(table.concat(meta))
  f:close()
  io.stderr:write(("[%s] %d frames, %d page(s), %.0fs\n"):format(id, #items, #pages, now() - t0))
end

local which = arg[1] or "all"
for _, id in ipairs({ "m", "s" }) do
  if which == "all" or which == id then bakeSize(id, SIZES[id]) end
end
