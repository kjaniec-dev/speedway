-- Speedway — LÖVE entry point. Keeps platform glue only; gameplay lives in src/.
--
-- Command line (after the game folder):
--   --dev                 dev tools (telemetry, tuning, debug keys); ignored when
--                         config/build.lua sets allow_dev = false
--   --res=640x512|512x384 logical resolution
--   --profile=arcade|simulation
--   --slide=hybrid|natural|assisted
--   --autopilot           test driver controls player 1
--   --fullscreen
--   --test                run the automated test suite inside LÖVE and quit
--   --shot=N              (dev) save a screenshot after N frames and quit
local build = require("config.build")
local PixelFont = require("src.render.pixelfont")
local Screen = require("src.platform.screen")
local Devices = require("src.input.devices")
local Game = require("src.game")

local game
local args = {}
local frames = 0

local function parseArgs(list)
  local out = {}
  for _, a in ipairs(list or {}) do
    local k, v = a:match("^%-%-([%w_]+)=(.*)$")
    if k then out[k] = v else
      k = a:match("^%-%-([%w_]+)$")
      if k then out[k] = true end
    end
  end
  return out
end

function love.load(arglist)
  args = parseArgs(arglist)
  if args.test then
    local T = require("tests.run")
    local ok = T.run(args.filter)
    love.event.quit(ok and 0 or 1)
    return
  end
  love.graphics.setDefaultFilter("nearest", "nearest")
  love.keyboard.setKeyRepeat(false)
  PixelFont.load()
  local dev = build.allow_dev and args.dev == true
  game = Game.new({
    dev = dev,
    res = args.res,
    profile = args.profile,
    slideMode = args.slide,
    autopilot = args.autopilot == true,
    track = args.track,
  })
  if args.fullscreen then
    love.window.setFullscreen(true, "desktop")
    game:resized()
  end
end

function love.update(dt)
  if not game then return end
  game:update(dt)
end

function love.draw()
  if not game then return end
  game:draw()
  frames = frames + 1
  local shot = game.dev and tonumber(args.shot)
  if shot and frames == shot then
    love.graphics.captureScreenshot(function(img)
      img:encode("png", "shot.png")
      print("screenshot: " .. love.filesystem.getSaveDirectory() .. "/shot.png")
      love.event.quit(0)
    end)
  end
end

function love.resize()
  if game then game:resized() else Screen.resize() end
end

function love.keypressed(key)
  if game then game:keypressed(key) end
end

function love.gamepadpressed(j, button)
  if game then game:gamepadpressed(j, button) end
end

function love.focus(f)
  Devices.setFocus(f) -- releasing focus releases all inputs (no stuck throttle)
end
