-- Arcade presentation (G3 stream E): every screen of the arcade machine (src/arcade/machine.lua) drawn from its
-- view model. Pure drawing: reads `m` and `env`, never writes either; no canvas is created after the first
-- frame of a resolution (the title canvases are built by `AS.prepare` or lazily on the first title frame).
--
--   AS.prepare(L)                 build the title canvases (call once per resolution, e.g. during the boot screen)
--   AS.draw(L, m, env) -> bool    draws the body of the current state, then the DEMO marquee (demo page), overlays,
--                                 notice and transition. Returns false when the body is the race (the heat of a
--                                 session, or the attract demo): the integrator draws that FIRST, then calls this.
--   AS.drawDemoOverlay(L, m, env) the DEMO marquee alone (AS.draw already calls it on the demo page)
--
-- L = { w, h } logical size (640x512 or 512x384); env = { time, anim, records, settings, session, art,
-- podiumRecords }. See docs/g3/SCREENS.md.
local C = require("src.render.arcade.common")

local AS = {}

local Title = require("src.render.arcade.title")
local Pages = require("src.render.arcade.pages")
local Join = require("src.render.arcade.join")
local Menus = require("src.render.arcade.menus")
local Podium = require("src.render.arcade.podium")
local Overlays = require("src.render.arcade.overlays")

function AS.prepare(L) Title.prepare(L) end

local function clockOf(env) return env and (env.anim or env.time) or 0 end

-- Returns true when a full-screen body was drawn.
local function body(L, g, m, env)
  local clock = clockOf(env)
  local st = m.state
  if st == "boot" then
    Pages.boot(L, g, m, env, clock)
    return true
  elseif st == "attract" then
    local page = m.page
    if page == "title" then
      Title.draw(L, g, m.pageT or 0, clock)
      return true
    elseif page == "records" then
      Pages.records(L, g, m, env, clock)
      return true
    elseif page == "howto" then
      Pages.howto(L, g, m, env, clock)
      return true
    end
    return false -- demo: the integrator draws the AI race
  elseif st == "join" then
    Join.draw(L, g, m, env, clock)
    return true
  elseif st == "mode" then
    Menus.mode(L, g, m, env, clock)
    return true
  elseif st == "options" then
    if m.menu and m.menu.audioOpen then Menus.audio(L, g, m, env, clock) else Menus.options(L, g, m, env, clock) end
    return true
  elseif st == "podium" or st == "rematch" then
    Podium.draw(L, g, m, env, clock)
    return true
  end
  return false -- race
end

function AS.drawDemoOverlay(L, m, env)
  Overlays.demo(L, C.geom(L), m, env, clockOf(env))
end

function AS.draw(L, m, env)
  local g = C.geom(L)
  local clock = clockOf(env)
  local drew = body(L, g, m, env)
  if m.state == "attract" and m.page == "demo" then Overlays.demo(L, g, m, env, clock) end
  Overlays.draw(L, g, m, env, clock)
  Overlays.notice(L, g, m, env, clock)
  Overlays.transition(L, g, m, env, clock)
  return drew
end

return AS
