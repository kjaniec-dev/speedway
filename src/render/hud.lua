-- In-game HUD drawn on the logical canvas with the pixel font (G0: practice timing).
local PixelFont = require("src.render.pixelfont")
local Bigfont = require("src.render.bigfont")
local Ui = require("src.render.ui")
local World = require("src.sim.world")
local Laps = require("src.sim.laps")

local Hud = {}

local WHITE = { 1, 1, 1, 1 }
local DIM = { 0.7, 0.72, 0.78, 1 }
local GREEN = { 0.35, 1, 0.45, 1 }
local YELLOW = { 1, 0.85, 0.25, 1 }
local PURPLE = { 0.85, 0.45, 1, 1 }

Hud.PROFILE_COLORS = {
  arcade = { 1, 0.55, 0.15, 1 },
  simulation = { 0.3, 0.85, 1, 1 },
}

local function fmtTime(ticks)
  if not ticks then return "--.--" end
  return string.format("%.2f", World.seconds(ticks))
end

function Hud.draw(L, world, opts)
  local rider = world.riders[1]
  local laps = rider.laps
  local b = rider.bike
  Ui.gradient(0, 0, L.w, L.hudTop - 4, { 0.09, 0.12, 0.24 }, { 0.02, 0.03, 0.08 }, 0.96)
  Ui.gradient(0, L.h - L.hudBottom + 3, L.w, L.hudBottom - 3, { 0.05, 0.07, 0.15 }, { 0.02, 0.03, 0.07 }, 0.96)

  local y = 4
  local cur = laps.started and (world.tick - laps.lapStart) or nil
  -- lap number and the running lap time in big numerals
  PixelFont.print("LAP", 6, y - 1, DIM, 1, false)
  Bigfont.print("numi", tostring(laps.lap + 1), 28, y - 2, WHITE, { outline = false, shadow = true })
  Bigfont.print("num", fmtTime(cur), 46, y + 1, laps.valid and WHITE or DIM,
    { outline = false, shadow = true })
  PixelFont.print("LAST " .. fmtTime(laps.lastLap), 126, y, DIM)
  PixelFont.print("BEST " .. fmtTime(laps.bestLap), 126, y + 10, PURPLE)

  -- sector splits of the current lap vs personal best
  local x = 232
  for s = 1, Laps.SECTORS do
    local t = laps.currentSectors[s]
    local best = laps.bestSectors[s]
    local col = DIM
    if t and best then col = (t <= best) and GREEN or YELLOW end
    PixelFont.print("S" .. s, x, y, DIM)
    PixelFont.print(t and string.format("%.2f", World.seconds(t)) or "--", x, y + 10, col)
    x = x + (L.w >= 640 and 44 or 36)
  end

  local kmh = b.speed * 3.6 * (opts.speedScale or 1)
  local sp = string.format("%3d KM/H", math.floor(kmh + 0.5))
  PixelFont.print(sp, L.w - PixelFont.width(sp) - 6, y, WHITE)
  local prof = (opts.profileName or ""):upper()
  local pc = Hud.PROFILE_COLORS[opts.profileId] or WHITE
  PixelFont.print(prof, L.w - PixelFont.width(prof) - 6, y + 10, pc)

  -- profile colour strip (clear Arcade vs Simulation distinction)
  love.graphics.setColor(pc)
  love.graphics.rectangle("fill", 0, L.hudTop - 5, L.w, 1)

  local hint = opts.hint or "<> STEER   A THROTTLE   B SLIDE"
  PixelFont.printCentered(hint, L.w / 2, L.h - L.hudBottom + 3 + math.floor((L.hudBottom - 10) / 2), DIM)

  if opts.banner then
    PixelFont.printCentered(opts.banner, L.w / 2, L.hudTop + 8, YELLOW, 2)
  end
end

return Hud
