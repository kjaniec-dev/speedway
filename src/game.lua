-- Race game (G1): a competition of 1-15 heats for 1-4 human riders plus AI, on one stadium.
-- Wraps the pure Session (rules, AI, competition) with input, rendering, pause handling
-- and the result screens between heats (render/screens.lua). Practice (the G0 prototype) lives in
-- src/practice.lua.
local Session = require("src.app.session")
local World = require("src.sim.world")
local Heat = require("src.sim.heat")
local Params = require("src.sim.params")
local Devices = require("src.input.devices")
local Layout = require("src.render.layout")
local Stadium = require("src.render.stadium")
local Bikes = require("src.render.bikes")
local Effects = require("src.render.effects")
local RaceView = require("src.render.raceview")
local Screens = require("src.render.screens")
local Post = require("src.render.post")
local Screen = require("src.platform.screen")
local Track = require("src.sim.track")

local Game = {}
Game.__index = Game

local MAX_FRAME = 0.25
local MIN_SCREEN_TIME = 0.9 -- seconds a result screen cannot be skipped (held buttons)
Screens.PROMPT_AT = MIN_SCREEN_TIME -- the screens light their prompt when a press starts to count

-- opts: dev, res, profile, humans (slots), heats, difficulty, tieBreak, seed, track,
--       slideMode, ffwd (ticks), stop (state name), demo
function Game.new(opts)
  local self = setmetatable({}, Game)
  self.opts = opts
  self.dev = opts.dev
  self.trackId = opts.track or "classic"
  self.trackDef = require("tracks." .. self.trackId)
  self.speedScale = self.trackDef.display_speed_scale or 1.8
  self.profileIds = { "arcade", "simulation" }
  self.timeScale = 1
  self.paused = false
  self.pauseReason = nil
  self.stepOnce = false
  self.autopilot = false
  self.postEnabled = true
  self.acc = 0
  self.animTime = 0 -- drives the stadium animation (crowd, flags, lamps); never touches the simulation
  self.screenTime = 0
  self.prevPressed = true
  self.trackBuilt = Track.build(self.trackDef)
  self.drawOrder, self.drawKey = {}, {}
  self.heartbeat = love.system.getOS() == "Web"
  self.look = opts.look == "night" and "night" or "day"
  self.hosted = opts.hosted == true -- arcade-hosted: src/arcade/app.lua owns the flow (screens, pause, new sessions)
  self.frameEvents = {}
  self:newSession(opts.profile or "arcade")
  self:setResolution(opts.res or "640x512")
  if opts.ffwd then self:fastForward(opts.ffwd, opts.stop) end
  if self.dev then self:devPresentation() end
  return self
end

-- Dev only, for presentation work and documentation captures (see src/dev/hudfake.lua):
--   SPEEDWAY_HUD_FAKE=CODE[:slot][@age],...   referee decisions on the HUD
--   SPEEDWAY_SCREENTIME=SECONDS               time already spent on the result screen (animation progress)
function Game:devPresentation()
  local fake = os.getenv("SPEEDWAY_HUD_FAKE")
  if fake and fake ~= "" then require("src.dev.hudfake").apply(self, fake) end
  local st = tonumber(os.getenv("SPEEDWAY_SCREENTIME") or "")
  if st and self.session.state ~= "heat" then self.screenTime = st end
end

function Game:newSession(profileId)
  local o = self.opts
  local humans = o.humans or { 1 }
  if o.demo then humans = {} end
  local overrides
  if self.dev then overrides = require("src.dev.tuning").load(profileId) end
  self.session = Session.new({
    profile = profileId, heats = o.heats or "mini", humans = humans, difficulty = o.difficulty or 0.5,
    tieBreak = o.tieBreak, seed = o.seed or 1, track = self.trackId, overrides = overrides,
  })
  if o.slideMode then self.session.params.slide_mode = o.slideMode end
  self.profile = self.session.profile
  self.params = self.session.params
  self.baseParams = Params.build(self.profile)
  self.world = self.session.heat.world
  self.lastState = "heat"
  if self.effects then self.effects:clear(true) end
  self.acc = 0
  -- a new competition (first start, rematch, profile change): whatever is held right now (the
  -- button that confirmed the rematch) must be let go before it can act as a gameplay input
  Devices.requireRelease()
end

-- Arcade-hosted mode (G3). The app builds the session for the arcade machine; this keeps the stadium, canvases and
-- effects (a look change switches the cached look). It does NOT latch the buttons: the machine's `requireRelease`
-- command does.
-- sopts = Session.new options (see Setup.sessionOpts); look = "day" | "night" | nil (keep).
function Game:hostSession(sopts, look)
  local overrides
  if self.dev then overrides = require("src.dev.tuning").load(sopts.profile or "arcade") end
  sopts.track = sopts.track or self.trackId
  sopts.overrides = overrides
  self.session = Session.new(sopts)
  self.profile = self.session.profile
  self.params = self.session.params
  self.baseParams = Params.build(self.profile)
  self.world = self.session.heat.world
  self.lastState = "heat"
  self.screenTime = 0
  self.paused, self.pauseReason, self.lostSlots = false, nil, nil
  if look and look ~= self.look and (look == "day" or look == "night") and self.layout then self:useLook(look) end
  if self.effects then self.effects:clear(true) end
  self.acc = 0
end

-- Arcade-hosted update: only the simulation. Screens, pausing and what happens when a heat ends belong to the machine.
function Game:hostedUpdate(dt, paused)
  self.animTime = self.animTime + math.min(dt, MAX_FRAME)
  local s = self.session
  self.hostedPaused = paused or false
  if s.state ~= self.lastState then self:enterState(s.state) end
  if s.state ~= "heat" then
    self.screenTime = self.screenTime + dt
    return
  end
  if paused then
    self.acc = 0
    return
  end
  self.acc = self.acc + math.min(dt, MAX_FRAME) * self.timeScale
  local guard = 0
  while self.acc >= World.DT and s.state == "heat" and guard < 60 do
    self:simStep()
    self.acc = self.acc - World.DT
    guard = guard + 1
  end
  if s.state ~= "heat" then self:enterState(s.state) end
end

function Game:setResolution(res)
  Screen.init(res)
  if not love.window.getFullscreen() then Screen.fitWindow() end
  self.res = res
  self.layout = Layout.fit(self.trackBuilt.bounds, res)
  Bikes.setResolution(res)
  self:rebuildCanvases()
  self.post = Post.load(Screen.w, Screen.h)
end

-- Both looks (day / night) are cached: a look change costs a table lookup, not a stadium rebuild (about a second on
-- software GL), so the arcade demo can rotate looks without a hitch. A resolution or window change drops the cache.
function Game:buildLook(look)
  local art = Stadium.build(self.trackBuilt, self.layout, { look = look })
  if self.dev then
    print(("stadium (%s, %s): built in %.0f ms, %d animated items"):format(self.res, look, art.buildMs,
      #art.anim.items))
  end
  local fx = Effects.new(self.layout, {
    dirt = art.dirt, vscale = Bikes.pxPerMetre() / self.layout.ppm, shake = not self.opts.noshake,
  })
  self.looks[look] = { art = art, effects = fx }
end

function Game:useLook(look)
  if not self.looks[look] then self:buildLook(look) end
  local e = self.looks[look]
  self.look = look
  self.art, self.stadium, self.effects = e.art, e.art.base, e.effects
end

-- Build the other look in advance (the arcade does it behind the boot screen).
function Game:prebuildLook(look)
  if not self.looks[look] then self:buildLook(look) end
end

function Game:rebuildCanvases()
  self.looks = {}
  self:useLook(self.look)
end

function Game:resized()
  Screen.resize()
  self:rebuildCanvases()
end

-- Input -------------------------------------------------------------------------------------

function Game:humanActions()
  local acts = {}
  local s = self.session
  for slot = 1, 4 do
    if s.human[slot] then acts[slot] = Devices.action(slot) end
  end
  return acts
end

function Game:anyHuman()
  for slot = 1, 4 do if self.session.human[slot] then return true end end
  return false
end

-- Slots of humans whose gamepad has disappeared.
function Game:lostPads()
  local out = {}
  for _, slot in ipairs(Devices.missing()) do
    if self.session.human[slot] and not self.padAcknowledged then out[#out + 1] = slot end
  end
  return out
end

-- Simulation ---------------------------------------------------------------------------------

function Game:startedHeat()
  self.world = self.session.heat.world
  if self.effects then self.effects:clear() end
  self.acc = 0
  -- the next heat begins with the button that dismissed the standings possibly still down
  Devices.requireRelease()
end

-- A pause ends before the tape rises: the button that resumed (or was held meanwhile) must not
-- turn into a start input. During the race itself nothing is latched: a rider keeps the throttle.
function Game:resumedFromPause()
  local phase = self.session.heat.phase
  if phase == "grid" or phase == "ready" or phase == "tape" then Devices.requireRelease() end
end

-- Dev only (--fallat): force one fall at a given world tick, to look at crash art on demand.
function Game:devFall()
  local f = self.fallAt
  if not f then
    local spec = self.opts.fallAt
    if type(spec) ~= "string" then return end
    local t, r, sev = spec:match("^(%d+),?(%d*),?(%a*)$")
    f = { tick = tonumber(t), rider = tonumber(r) or 2, serious = sev == "serious", done = false }
    self.fallAt = f
  end
  local w = self.session.heat.world
  if not f.done and w.tick >= f.tick then
    f.done = true
    require("src.sim.crash").fall(w, f.rider, "slide", nil, f.serious and 14 or 8)
  end
end

function Game:simStep()
  if self.dev then self:devFall() end
  local s = self.session
  local events = Session.step(s, self:humanActions())
  self.effects:tick(s.heat.world, World.DT, events)
  if self.hosted and self.stepHook then self.stepHook(events, s) end
  return events
end

-- Dev frame-sequence capture: exactly `ticks` simulation steps per drawn frame, no real time.
function Game:advanceFixed(ticks)
  self.fixedStep = true
  self.animTime = self.animTime + ticks * World.DT
  local s = self.session
  -- result screens animate on screen time: step it by the same amount of simulated time
  if s.state ~= "heat" then self.screenTime = self.screenTime + ticks * World.DT end
  for _ = 1, ticks do
    if s.state ~= "heat" then break end
    self:simStep()
  end
end

function Game:fastForward(ticks, stop)
  local s = self.session
  local n = 0
  -- stop = "standings" or "standings@3" (stop at the third time the state is reached)
  local stopState, stopNth = stop, 1
  if stop then
    local name, nth = tostring(stop):match("^(%a+)@(%d+)$")
    if name then stopState, stopNth = name, tonumber(nth) end
  end
  local seen = 0
  local lastSeen
  while n < ticks do
    if s.state ~= lastSeen then
      lastSeen = s.state
      if s.state == stopState then seen = seen + 1 end
    end
    if s.state == stopState and seen >= stopNth then break end
    if s.state == "heat" then
      if self.dev then self:devFall() end
      local events = Session.step(s, nil)
      n = n + 1
      -- dev captures: let the visual effects see the last few seconds so dust and marks exist
      if n > ticks - 600 and s.state == "heat" then self.effects:tick(s.heat.world, World.DT, events) end
    else
      Session.advance(s)
      if s.state == "heat" then self:startedHeat() end
    end
  end
  self.world = s.heat.world
  self.lastState = s.state
  self.screenTime = stop and 0 or 5
end

function Game:enterState(state)
  self.screenTime = 0
  self.lastState = state
end

-- Screens advance on a fresh button press from any player (or automatically with no humans).
function Game:updateScreens(dt)
  local s = self.session
  self.screenTime = self.screenTime + dt
  local pressed = Devices.anyPressed()
  local edge = pressed and not self.prevPressed
  self.prevPressed = pressed
  if self.screenTime < MIN_SCREEN_TIME then return end
  local auto = not self:anyHuman() and self.screenTime > 3.5
  if edge or auto then
    if s.state == "final" then
      if auto then return end -- demo stays on the final table
      self:newSession(s.profileId)
      self:startedHeat()
      return
    end
    local before = s.state
    Session.advance(s)
    if before == "standings" then self:startedHeat() end
    self:enterState(s.state)
  end
end

function Game:updatePauseState()
  -- controller lost: pause until it is back, or let the AI take over (Enter)
  local lost = self:lostPads()
  if #lost > 0 then
    self.paused, self.pauseReason, self.lostSlots = true, "controller", lost
    return true
  elseif self.pauseReason == "controller" then
    self.paused, self.pauseReason = false, nil
    self:resumedFromPause()
  end
  return self.paused
end

-- Browser smoke test (tools/web): a console line every two seconds of real time.
function Game:heartbeatUpdate(dt)
  self.beatT = (self.beatT or 0) + dt
  if self.beatT >= 2 then
    self.beatT = 0
    local fx = self.effects
    print(string.format("[web] fps %d tick %d state %s particles %d res %s look %s", love.timer.getFPS(),
      self.world.tick, self.session.state, fx and fx.n or 0, self.res, self.look))
  end
end

function Game:update(dt)
  if self.heartbeat then self:heartbeatUpdate(dt) end
  local s = self.session
  self.animTime = self.animTime + math.min(dt, MAX_FRAME)
  Devices.update() -- ends a release latch as soon as its button is let go, on any screen
  if s.state ~= self.lastState then self:enterState(s.state) end
  if s.state ~= "heat" then
    self:updateScreens(dt)
    return
  end
  if self.pauseReason == "focus" then
    -- resume with a fresh button press once the window is back
    local pressed = Devices.anyPressed()
    if self.focused ~= false and pressed and not self.prevPressed then
      self.paused, self.pauseReason = false, nil
      self:resumedFromPause()
    end
    self.prevPressed = pressed
    return
  end
  if self.pauseReason ~= "dev" and self:updatePauseState() then return end
  if self.paused then
    if self.stepOnce then
      self.stepOnce = false
      self:simStep()
    end
    self.acc = 0
    return
  end
  self.acc = self.acc + math.min(dt, MAX_FRAME) * self.timeScale
  local guard = 0
  while self.acc >= World.DT and s.state == "heat" and guard < 60 do
    self:simStep()
    self.acc = self.acc - World.DT
    guard = guard + 1
  end
  if s.state ~= "heat" then self:enterState(s.state) end
end

function Game:focus(f)
  self.focused = f
  Devices.setFocus(f)
  if not f and self.session.state == "heat" and self:anyHuman() and not self.paused then
    self.paused, self.pauseReason = true, "focus"
  end
end

-- Drawing ----------------------------------------------------------------------------------------

function Game:drawRace(alpha)
  local L = self.layout
  local s = self.session
  local heat = s.heat
  local fx = self.effects
  love.graphics.setColor(1, 1, 1)
  -- the stadium, surface and riders shake together on a crash; the HUD and overlay stay still
  love.graphics.push()
  local dx, dy = fx:shakeOffset()
  love.graphics.translate(dx, dy)
  love.graphics.draw(self.stadium, 0, 0)
  if self.art.drawAnimated then self.art.drawAnimated(self.animTime) end
  fx:drawMarks()
  fx:drawDust()
  RaceView.drawGates(L, heat)
  -- lying machines and fallen riders first so riders pass over them
  for i, hr in ipairs(heat.riders) do
    local rr = heat.world.riders[i]
    if not rr.out and rr.fall then
      local bd = fx:body(i, rr)
      local sctx = self:shadowCtx(rr.bike, alpha)
      if rr.fall.t < 10 then -- the first instants: the bike is still toppling with the rider on it
        Bikes.draw(L, { bike = rr.bike, color = hr.color, ghost = nil }, i, alpha, sctx)
      else
        Bikes.drawWreck(L, { bike = rr.bike, color = hr.color, fall = rr.fall, variant = bd.variant }, alpha, sctx)
      end
      Bikes.drawBody(L, bd, hr.color, alpha, sctx)
    end
  end
  -- standing riders back to front: the one lower on the screen is nearer and covers the one above
  local order, n = self.drawOrder, 0
  for i = 1, #heat.riders do
    local rr = heat.world.riders[i]
    if not rr.out and not rr.fall then
      n = n + 1
      order[n] = i
      self.drawKey[i] = rr.bike.y -- world y grows up the screen: smaller y = lower on the screen = nearer
    end
  end
  for k = n + 1, #order do order[k] = nil end
  for k = 2, n do -- insertion sort, descending world y (4 elements)
    local v = order[k]
    local j = k - 1
    while j >= 1 and self.drawKey[order[j]] < self.drawKey[v] do order[j + 1] = order[j]; j = j - 1 end
    order[j + 1] = v
  end
  for k = 1, n do
    local i = order[k]
    local rr, hr = heat.world.riders[i], heat.riders[i]
    Bikes.draw(L, { bike = rr.bike, color = hr.color, ghost = rr.ghost }, i, alpha, self:shadowCtx(rr.bike, alpha))
  end
  fx:drawAir()
  RaceView.drawTape(L, heat)
  self:drawLighting()
  love.graphics.pop()
  if self.dev and require("src.dev.overlay").showTelemetry then
    for _, rider in ipairs(heat.world.riders) do Bikes.drawVectors(L, rider, alpha) end
  end
  local pause
  if self.paused then
    pause = (self.pauseReason == "focus" and "focus") or (self.pauseReason == "controller" and "controller") or "pause"
  end
  RaceView.drawOverlay(L, heat, alpha, { pause = pause, lostSlots = self.lostSlots })
  RaceView.drawBars(L, s, { hint = self.hint })
end

-- Shadow settings for the sprite of a bike under the current light (sun by day, the floodlights at
-- night): { shadowAlpha, extraShadows } as Bikes.draw takes them. The table is reused, never allocated.
function Game:shadowCtx(bike, alpha)
  local art = self.art
  if not art.shadowAt then return nil end
  local x, y = Bikes.pose(bike, alpha)
  local sx, sy = Layout.toScreen(self.layout, x, y)
  return art.shadowAt(sx, sy)
end

-- Lighting pass (stadium module): daylight depth, or the floodlit look with ambient + light pools
-- multiplied over the scene and lamp glow added on top.
function Game:drawLighting()
  local art = self.art
  if art.drawLighting then art.drawLighting(self.animTime) end
end

-- The race scene and, in the heat-result / standings states, the result screens (no Screen.begin / finish).
-- `withScreens = false` draws the race only (arcade demo, podium backdrop).
function Game:drawContent(withScreens)
  local s = self.session
  local L = self.layout
  local alpha = (self.paused or self.hostedPaused or self.fixedStep or s.state ~= "heat") and 1 or (self.acc / World.DT)
  love.graphics.setColor(1, 1, 1)
  self:drawRace(alpha)
  if withScreens == false then return end
  if s.state == "result" then
    Screens.heatResult(L, s, self:anyHuman(), self.screenTime)
  elseif s.state == "standings" then
    Screens.standings(L, s, false, self:anyHuman(), self.screenTime)
  elseif s.state == "final" then
    Screens.standings(L, s, true, self:anyHuman(), self.screenTime)
  end
end

function Game:draw()
  Screen.begin()
  self:drawContent(true)
  Screen.finish(self.postEnabled and self.post or nil)
  if self.dev then require("src.dev.overlay").draw(self) end
end

-- Dev & keys ---------------------------------------------------------------------------------------

function Game:cycleProfile()
  local idx = 1
  for i, id in ipairs(self.profileIds) do if id == self.profile.id then idx = i end end
  self:newSession(self.profileIds[idx % #self.profileIds + 1])
end

function Game:cycleSlideMode()
  local modes = Params.SLIDE_MODES
  local idx = 1
  for i, m in ipairs(modes) do if m == self.params.slide_mode then idx = i end end
  self.params.slide_mode = modes[idx % #modes + 1]
end

function Game:keypressed(key)
  if key == "escape" then
    if not self.hosted then love.event.quit() end -- arcade-hosted: the app applies D6 (production ignores Escape)
    return
  end
  if key == "f9" then Screen.toggleMode() return end
  if key == "f11" or (key == "return" and love.keyboard.isDown("lalt", "ralt")) then
    Screen.toggleFullscreen()
    self:resized()
    return
  end
  if key == "return" and self.pauseReason == "controller" then
    for _, slot in ipairs(self.lostSlots or {}) do Session.handOverToAI(self.session, slot) end
    self.paused, self.pauseReason = false, nil
    self:resumedFromPause()
    return
  end
  if not self.dev then return end
  local Overlay = require("src.dev.overlay")
  if Overlay.keypressed(self, key) then return end
  if key == "f3" then self.timeScale = (self.timeScale < 1) and 1 or 0.25
  elseif key == "f4" then Session.handOverToAI(self.session, 1)
  elseif key == "f5" then print("tuning saved to " .. require("src.dev.tuning").save(self.profile, self.params))
  elseif key == "f6" then self:cycleProfile()
  elseif key == "f7" then self:cycleSlideMode()
  elseif key == "f8" then self:setResolution(self.res == "640x512" and "512x384" or "640x512")
  elseif key == "f10" then self.postEnabled = not self.postEnabled
  elseif key == "p" then
    self.paused = not self.paused
    self.pauseReason = self.paused and "dev" or nil
  elseif key == "." then self.stepOnce = true
  elseif key == "r" then self:newSession(self.profile.id)
  end
end

function Game:gamepadpressed() end

function Game:joystickAdded(j) Devices.joystickAdded(j) end
function Game:joystickRemoved(j) Devices.joystickRemoved(j) end

Game.Heat = Heat

return Game
