-- Dev tool: renders every arcade screen (src/render/arcade_screens.lua) at both logical resolutions with fake or
-- real machine states (tests/screens/fixtures.lua) and saves PNGs. A standalone LÖVE project: it is NOT part of
-- the game and main.lua of the game is untouched.
--
--   sh tools/shots_arcade.sh [--out=DIR] [--only=NAME[,NAME]] [--res=640x512]      (wraps xvfb-run)
--   xvfb-run -a love tools/shots_arcade [options]                                  (the same, by hand)
--
-- Output: <DIR>/<screen>_<res>.png (default docs/g3/shots), the title also as title_f<n>_<res>.png (animation frames).
-- How it reaches the repository: LÖVE 11.5 cannot mount an arbitrary directory, so `require` goes through
-- package.path (the plain Lua loader reads real files) and `love.graphics.newImage` is wrapped to read the repo's
-- image files with io.open when love.filesystem cannot see them (the bike atlas).
-- luacheck: globals love
local source = love.filesystem.getSource()
if source:sub(1, 1) ~= "/" then source = (os.getenv("PWD") or ".") .. "/" .. source end
local root = source:gsub("/+$", ""):gsub("/tools/shots_arcade$", "")

package.path = root .. "/?.lua;" .. root .. "/?/init.lua;" .. package.path

local realNewImage = love.graphics.newImage
love.graphics.newImage = function(path, ...)
  if type(path) == "string" and not love.filesystem.getInfo(path) then
    local f = io.open(root .. "/" .. path, "rb")
    if f then
      local bytes = f:read("*a")
      f:close()
      return realNewImage(love.filesystem.newFileData(bytes, path), ...)
    end
  end
  return realNewImage(path, ...)
end

local function parseArgs(list)
  local out = {}
  for _, a in ipairs(list or {}) do
    local k, v = tostring(a):match("^%-%-([%w_]+)=(.*)$")
    if k then out[k] = v end
  end
  return out
end

local function save(canvas, path)
  local data = canvas:newImageData()
  local fd = data:encode("png")
  local f = assert(io.open(path, "wb"))
  f:write(fd:getString())
  f:close()
end

function love.load(arglist)
  local args = parseArgs(arglist)
  local out = args.out or (root .. "/docs/g3/shots")
  os.execute("mkdir -p '" .. out .. "'")
  local only
  if args.only then
    only = {}
    for n in args.only:gmatch("[^,]+") do only[n] = true end
  end

  love.graphics.setDefaultFilter("nearest", "nearest")
  local PixelFont = require("src.render.pixelfont")
  PixelFont.load()
  local Bikes = require("src.render.bikes")
  local Layout = require("src.render.layout")
  local AS = require("src.render.arcade_screens")
  local F = require("tests.screens.fixtures")

  local scenes = F.scenes()
  local count = 0
  for _, res in ipairs({ "640x512", "512x384" }) do
    if not args.res or args.res == res then
      local r = Layout.RESOLUTIONS[res]
      local L = { w = r.w, h = r.h, res = res, hudTop = r.hudTop, hudBottom = r.hudBottom, ppm = 1, ox = 0, oy = r.h }
      Bikes.setResolution(res)
      local canvas = love.graphics.newCanvas(r.w, r.h)
      canvas:setFilter("nearest", "nearest")
      local bg
      local bgFile = io.open(root .. "/docs/g2b/final/race-day-" .. res .. ".png", "rb")
      if bgFile then
        bg = realNewImage(love.filesystem.newFileData(bgFile:read("*a"), "bg.png"))
        bgFile:close()
      end
      AS.prepare(L)
      local function shot(sc, name, frame)
        local m, env = sc.build()
        if frame then
          m.pageT = frame
          env.time, env.anim = frame, frame
        end
        love.graphics.setCanvas(canvas)
        love.graphics.clear(0, 0, 0, 1)
        love.graphics.setColor(1, 1, 1, 1)
        if sc.o.bg == "race" and bg then
          love.graphics.draw(bg, 0, 0, 0, r.w / bg:getWidth(), r.h / bg:getHeight())
        end
        local ok, err = pcall(AS.draw, L, m, env)
        love.graphics.setCanvas()
        if not ok then
          print("FAIL " .. name .. "_" .. res .. ": " .. tostring(err))
        else
          save(canvas, out .. "/" .. name .. "_" .. res .. ".png")
          count = count + 1
        end
      end
      for _, sc in ipairs(scenes) do
        if not only or only[sc.name] then
          shot(sc, sc.name)
          for i, f in ipairs(sc.o.frames or {}) do shot(sc, sc.name .. "_f" .. i, f) end
        end
      end
    end
  end
  print("shots written: " .. count .. " to " .. out)
  love.event.quit()
end
