-- Development-only telemetry and tuning overlay (drawn in window space at native
-- resolution so it stays readable). Never loaded unless dev mode is enabled.
local World = require("src.sim.world")
local Laps = require("src.sim.laps")
local Params = require("src.sim.params")

local Overlay = {
  showTelemetry = true,
  showTuning = false,
  selected = 1,
}

local deg = math.deg
local font

local function t(ticks)
  return ticks and string.format("%.3f", World.seconds(ticks)) or "-"
end

local function panel(x, y, w, h)
  love.graphics.setColor(0, 0, 0, 0.72)
  love.graphics.rectangle("fill", x, y, w, h, 4, 4)
end

function Overlay.draw(game)
  font = font or love.graphics.newFont(13)
  love.graphics.setFont(font)
  local lh = font:getHeight() + 1
  local world = game.world
  local rider = world.riders[1]
  local b = rider.bike
  local p = world.params

  if Overlay.showTelemetry then
    local L = rider.laps
    local lines = {
      string.format("profile %s  slide mode %s  %s", p.profile, p.slide_mode, game.autopilot and "[AUTOPILOT]" or ""),
      string.format("speed     %6.2f m/s  (%5.1f km/h shown)", b.speed, b.speed * 3.6 * game.speedScale),
      string.format("heading   %7.1f deg", deg(b.heading)),
      string.format("velocity  %7.1f deg", deg(math.atan2(b.vy, b.vx))),
      string.format("slip (body) %5.1f deg   front %5.1f  rear %5.1f", deg(b.beta), deg(b.alphaF), deg(b.alphaR)),
      string.format("grip use  %5.2f   surface mu %4.2f  %s", b.gripUse, b.mu, b.onGrass and "GRASS" or ""),
      string.format("throttle  %4.2f   steer %5.2f   front angle %5.1f deg", b.throttle, b.steer, deg(b.steerAngle)),
      string.format("state     %s%s%s   lat %4.2f g", b.sliding and "SLIDING " or "grip ",
        b.spin and "WHEELSPIN " or "", b.slideHeld and "[B] " or "", b.latG),
      string.format("track     s %6.1f / %.1f   u %5.2f   impact %4.1f", b.s, world.track.length, b.u, b.impact),
      string.format("lap %d  current %s  last %s  best %s %s", L.lap + 1,
        L.started and t(world.tick - L.lapStart) or "-", t(L.lastLap), t(L.bestLap), L.valid and "" or "(INVALID)"),
    }
    local sec = {}
    for s = 1, Laps.SECTORS do
      sec[#sec + 1] = string.format("S%d %s/%s", s, t(L.currentSectors[s]), t(L.bestSectors[s]))
    end
    lines[#lines + 1] = table.concat(sec, "  ")
    lines[#lines + 1] = string.format("fps %d   tick %d   %s", love.timer.getFPS(), world.tick,
      game.paused and "PAUSED (. = step)" or (game.timeScale < 1 and "SLOW-MO" or ""))
    local w = 470
    local y0 = love.graphics.getHeight() - (#lines * lh + 10) - lh - 14
    panel(8, y0, w, #lines * lh + 10)
    love.graphics.setColor(1, 1, 1)
    for i, s in ipairs(lines) do love.graphics.print(s, 14, y0 + 5 + (i - 1) * lh) end
  end

  if Overlay.showTuning then
    local spec = Params.spec()
    local vh = love.graphics.getHeight()
    local rows = math.max(5, math.floor((vh - 60) / lh))
    local first = math.max(1, math.min(Overlay.selected - math.floor(rows / 2), #spec - rows + 1))
    local x = love.graphics.getWidth() - 400
    panel(x - 6, 8, 398, rows * lh + 34)
    love.graphics.setColor(1, 0.85, 0.3)
    love.graphics.print("TUNING  [ ] select  - = adjust (shift x10)  F5 save", x, 12)
    for r = 0, rows - 1 do
      local i = first + r
      local e = spec[i]
      if not e then break end
      local key = e[1]
      local v = p[key]
      local def = game.baseParams[key]
      local sel = (i == Overlay.selected)
      if sel then
        love.graphics.setColor(1, 1, 1, 0.15)
        love.graphics.rectangle("fill", x - 4, 30 + r * lh, 392, lh)
      end
      love.graphics.setColor(v ~= def and { 1, 0.6, 0.3 } or { 0.85, 0.85, 0.9 })
      love.graphics.print(string.format("%-18s %9.4g", key, v), x, 30 + r * lh)
      love.graphics.setColor(0.6, 0.6, 0.65)
      love.graphics.print(e[4], x + 190, 30 + r * lh)
    end
  end

  if not Overlay.showTelemetry and not Overlay.showTuning then return end -- --clean: nothing but the game
  love.graphics.setColor(1, 1, 1, 0.55)
  love.graphics.print("DEV: F1 telemetry F2 tuning F3 slow-mo F4 autopilot F6 profile F7 slide mode " ..
    "F8 resolution F9 save replay F10 shader P pause R reset", 10, love.graphics.getHeight() - lh - 6)
end

function Overlay.keypressed(game, key)
  local spec = Params.spec()
  if key == "f1" then Overlay.showTelemetry = not Overlay.showTelemetry return true end
  if key == "f2" then Overlay.showTuning = not Overlay.showTuning return true end
  if not Overlay.showTuning then return false end
  local shift = love.keyboard.isDown("lshift", "rshift")
  if key == "[" then Overlay.selected = math.max(1, Overlay.selected - 1) return true end
  if key == "]" then Overlay.selected = math.min(#spec, Overlay.selected + 1) return true end
  if key == "-" or key == "=" then
    local e = spec[Overlay.selected]
    local step = e[3] * (shift and 10 or 1) * (key == "-" and -1 or 1)
    local v = game.world.params[e[1]] + step
    game.world.params[e[1]] = math.floor(v / e[3] * 1000 + 0.5) * e[3] / 1000
    return true
  end
  if key == "backspace" then
    local e = spec[Overlay.selected]
    game.world.params[e[1]] = game.baseParams[e[1]]
    return true
  end
  return false
end

return Overlay
