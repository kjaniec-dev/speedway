-- luacheck: globals love
-- S0 spike 4 driver: time the stadium build for both looks at both resolutions in the REAL game code
-- (Game:rebuildCanvases -> Stadium.build). Not a game by itself: tools/spikes/stadium_bench.sh copies the repository to a
-- scratch folder and puts this file there as main.lua, so `require("src.game")` and the assets resolve normally.
--   cold  = the first build in the process (what a boot or the very first look change pays)
--   warm  = repeated rebuilds in the same process after the look is toggled (what a look change during play pays)
local PixelFont = require("src.render.pixelfont")
local Devices = require("src.input.devices")

local function ms(f)
  local t0 = love.timer.getTime()
  f()
  return (love.timer.getTime() - t0) * 1000
end

function love.load(arg)
  local rounds = tonumber(arg[1]) or 4
  love.graphics.setDefaultFilter("nearest", "nearest")
  PixelFont.load()
  Devices.init()
  local Game = require("src.game")
  local g
  print(("[bench] renderer: %s"):format(table.concat({ love.graphics.getRendererInfo() }, " | ")))
  for _, res in ipairs({ "640x512", "512x384" }) do
    local first = ms(function()
      if g then g:setResolution(res)
      else g = Game.new({ dev = true, res = res, look = "day", humans = {}, demo = true, heats = "mini", seed = 1 }) end
    end)
    print(("[bench] %s: Game.new / setResolution total %.0f ms (includes track build, post shader, stadium); art.buildMs=%.0f (%s)")
      :format(res, first, g.art.buildMs, g.look))
    local list = {}
    for _ = 1, rounds do
      g.look = (g.look == "day") and "night" or "day"
      local t = ms(function() g:rebuildCanvases() end)
      list[#list + 1] = ("%s %.0f"):format(g.look, t)
    end
    print(("[bench] %s rebuild after look toggle (Game:rebuildCanvases, ms): %s"):format(res, table.concat(list, ", ")))
  end
  love.event.quit()
end
