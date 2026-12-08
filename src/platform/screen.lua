-- Logical-resolution canvas with pixel-perfect integer scaling and letterboxing.
-- Everything in the game draws into the canvas at the logical resolution
-- (640x512 by default); the canvas is then scaled to the window.
local Layout = require("src.render.layout")

local Screen = {
  res = "640x512",
  integer = true, -- integer scaling when the window is large enough
}

local canvas, scale, ox, oy

function Screen.init(resId)
  Screen.res = resId or Screen.res
  local r = Layout.RESOLUTIONS[Screen.res]
  Screen.w, Screen.h = r.w, r.h
  canvas = love.graphics.newCanvas(r.w, r.h)
  canvas:setFilter("nearest", "nearest")
  Screen.resize()
end

-- Largest window that is an integer multiple of the logical size and fits the desktop.
function Screen.fitWindow()
  if love.system.getOS() == "Web" then Screen.resize() return end -- the page owns the canvas size
  local dw, dh = love.window.getDesktopDimensions()
  local k = math.max(1, math.floor(math.min((dw - 40) / Screen.w, (dh - 100) / Screen.h)))
  love.window.updateMode(Screen.w * k, Screen.h * k,
    { resizable = true, minwidth = Screen.w / 2, minheight = Screen.h / 2 })
  Screen.resize()
end

function Screen.resize()
  local pw, ph = love.graphics.getPixelDimensions()
  local dpi = love.graphics.getDPIScale()
  local s = math.min(pw / Screen.w, ph / Screen.h)
  if Screen.integer and s >= 1 then s = math.floor(s) end
  scale = s / dpi
  ox = math.floor((pw - Screen.w * s) / 2) / dpi
  oy = math.floor((ph - Screen.h * s) / 2) / dpi
end

function Screen.canvas()
  return canvas
end

function Screen.begin()
  love.graphics.setCanvas(canvas)
  love.graphics.clear(0, 0, 0, 1)
end

function Screen.finish(shader)
  love.graphics.setCanvas()
  love.graphics.clear(0, 0, 0, 1)
  love.graphics.setColor(1, 1, 1, 1)
  if shader then love.graphics.setShader(shader) end
  love.graphics.draw(canvas, ox, oy, 0, scale, scale)
  love.graphics.setShader()
end

-- Window-space rectangle of the game image (for dev overlays drawn at native res).
function Screen.viewport()
  return ox, oy, Screen.w * scale, Screen.h * scale, scale
end

function Screen.toggleFullscreen()
  love.window.setFullscreen(not love.window.getFullscreen(), "desktop")
  Screen.resize()
end

return Screen
