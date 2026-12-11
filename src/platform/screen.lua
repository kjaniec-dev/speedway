-- Logical-resolution canvas with pixel-perfect integer scaling and letterboxing.
-- Everything in the game draws into the canvas at the logical resolution
-- (640x512 by default); the canvas is then scaled to the window.
local Layout = require("src.render.layout")

local Screen = {
  res = "640x512",
  -- "integer": whole-number scale factors only (letterboxed); "fit": the largest aspect-correct scale,
  -- fractional when needed, kept sharp by the presentation shader's sharp-bilinear sampling.
  mode = "integer",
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

-- Device pixels per logical pixel for a window of pw x ph device pixels (pure, unit-tested).
-- "integer" uses whole numbers once the window is at least the logical size; "fit" is the largest
-- aspect-correct scale, fractional when needed (the presentation shader keeps it sharp).
function Screen.scaleFor(pw, ph, lw, lh, mode)
  local s = math.min(pw / lw, ph / lh)
  if mode == "integer" and s >= 1 then s = math.floor(s) end
  return s
end

-- Centred letterbox offset (device pixels, whole numbers) of the scaled image.
function Screen.offsetFor(pw, ph, lw, lh, s)
  return math.floor((pw - lw * s) / 2), math.floor((ph - lh * s) / 2)
end

function Screen.resize()
  local pw, ph = love.graphics.getPixelDimensions()
  local dpi = love.graphics.getDPIScale()
  local s = Screen.scaleFor(pw, ph, Screen.w, Screen.h, Screen.mode)
  Screen.deviceScale = s
  scale = s / dpi
  local dx, dy = Screen.offsetFor(pw, ph, Screen.w, Screen.h, s)
  ox, oy = dx / dpi, dy / dpi
end

function Screen.canvas()
  return canvas
end

function Screen.begin()
  love.graphics.setCanvas(canvas)
  love.graphics.clear(0, 0, 0, 1)
end

-- Switch between integer and fit scaling; returns the new mode.
function Screen.toggleMode()
  Screen.mode = (Screen.mode == "integer") and "fit" or "integer"
  Screen.resize()
  return Screen.mode
end

function Screen.finish(shader)
  love.graphics.setCanvas()
  love.graphics.clear(0, 0, 0, 1)
  love.graphics.setColor(1, 1, 1, 1)
  -- the shader samples with its own sharpening, so it wants a linear canvas; without it stay nearest
  canvas:setFilter(shader and "linear" or "nearest", shader and "linear" or "nearest")
  if shader then
    local ds = Screen.deviceScale or 1
    shader:send("scale", ds)
    -- scanlines only line up with the pixel rows at whole-number scales; a fractional scale would beat
    shader:send("scan", (math.abs(ds - math.floor(ds + 0.5)) < 0.001) and 1.0 or 0.0)
    love.graphics.setShader(shader)
  end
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
