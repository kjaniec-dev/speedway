-- The arcade application (G3): runs the whole machine loop (attract, join, menus, race, podium, rematch) around the
-- race host `Game` (arcade-hosted mode). LÖVE glue only: the decisions are made by the pure Machine, Nav, Setup and
-- eligibility modules; this file reads devices, executes the machine's commands, feeds records, audio and drawing.
-- It offers the same interface as Game to main.lua (update, draw, keypressed, resized, focus, ...).
--
--   per frame:  Devices -> Nav events -> Machine.update(ctx) -> execute commands -> step the race -> records -> audio
--   docs/g3/ARCADE.md describes the contract, docs/g3/RECORDS.md the records.
local build = require("config.build")
local Config = require("config.arcade")
local Devices = require("src.input.devices")
local Session = require("src.app.session")
local Setup = require("src.arcade.setup")
local Nav = require("src.arcade.nav")
local Machine = require("src.arcade.machine")
local Eligibility = require("src.arcade.eligibility")
local Recorder = require("src.arcade.recorder")
local Records = require("src.store.records")
local Settings = require("src.store.settings")
local lfs = require("src.store.love_fs")
local Screen = require("src.platform.screen")
local Game = require("src.game")

local App = {}
App.__index = App

-- optional modules (other streams): the app runs, silent or with plain fallback screens, without them
local function try(name)
  local ok, mod = pcall(require, name)
  if ok then return mod end
  if not tostring(mod):find("module '" .. name .. "' not found", 1, true) then
    print("[arcade] " .. name .. " failed to load: " .. tostring(mod))
  end
  return nil
end

local VOLUME_KEYS = { master = "volume_master", engines = "volume_engines", effects = "volume_effects",
  crowd = "volume_crowd", music = "volume_music" }

local function audioFromSettings(settings)
  local a = { muted = settings:get("muted"), music_in_race = settings:get("music_in_race") }
  for field, key in pairs(VOLUME_KEYS) do a[field] = settings:get(key) end
  return a
end

-- args: the sanitized command line (src/app/launch.lua)
function App.new(args)
  local self = setmetatable({}, App)
  self.args = args
  self.allowDev = build.allow_dev
  self.dev = self.allowDev and args.dev == true
  self.time = 0
  self.focused = true
  self.stadiumId = "classic"
  self.cfg = Config
  if self.allowDev and tonumber(args.arcade_scale) then self.cfg = Config.scale(Config, tonumber(args.arcade_scale)) end

  self.settings = Settings.new({ fs = lfs, now = os.time, path = "settings.dat" }):load()
  self.records = Records.new({ fs = lfs, now = os.time, path = "records.dat" }):load()
  local setup = self.settings:get("setup")
  if args.look == "day" or args.look == "night" then
    setup = setup or Setup.default()
    setup.look = args.look
  end

  self.game = Game.new({
    dev = self.dev, res = args.res, hosted = true, humans = {}, heats = "quick",
    look = setup and setup.look or args.look,
    noshake = args.noshake,
  })
  self.game.stepHook = function(events, s) self:onStep(events, s) end
  self.dev = self.game.dev

  self.nav = Nav.new(self.cfg.nav)
  local baseSeed = tonumber(args.seed) or os.time()
  self.baseSeed = baseSeed
  self.machine = Machine.new({ config = self.cfg, setup = setup, audio = audioFromSettings(self.settings),
    baseSeed = baseSeed })
  self.seenChange = self.machine.stateChanged
  self.sessionLive = false
  self.demo = false
  self.humans = {}
  self.recorder = Recorder.new({
    records = self.records, stadiumId = self.stadiumId,
    actionOf = function(slot) return self.game:humanActions()[slot] end,
    ctx = function() return self:eligibilityCtx() end,
    onNew = function() if self.audio then self.audio:cue("record") end end,
  })
  self.newRecords = self.recorder.newRecords
  self.operatorQuit = false
  self.flushT = 0
  self.frameEvents = {}
  self.audioMode = "silent"
  self.AS = try("src.render.arcade_screens")
  if self.AS then self.AS.prepare(self.game.layout) end
  local Audio = try("src.audio")
  local BackendLove = try("src.audio.backend_love")
  local manifest = try("assets.audio.manifest")
  if Audio and BackendLove and manifest and love.audio then
    local ok, a = pcall(Audio.new, { backend = BackendLove.new(love), manifest = manifest, config = self.cfg,
      settings = self.machine.audio, seed = baseSeed })
    if ok then
      self.audio = a
      a:setVolumes(self.machine.audio)
    else
      print("[arcade] audio disabled: " .. tostring(a))
    end
  end
  print(("[arcade] start: base seed %d, %s build%s"):format(baseSeed, self.allowDev and "development" or "production",
    self.audio and ", audio on" or ", no audio module"))
  return self
end

-- Execution of the machine's commands -------------------------------------------------------------------------------

function App:newObserver()
  local slots = {}
  for slot in pairs(self.humans) do slots[#slots + 1] = slot end
  table.sort(slots)
  self.obs = Eligibility.observer(slots)
  self.recorder:begin(self.obs, self.humans)
end

-- Called after EVERY actual simulation tick. Session.step moves the session to "result" before this hook runs, so the
-- terminal heat -> result tick arrives with s.state == "result": the observer must see it too. `events` is nil exactly
-- when Session.step did not step (the session was not in a heat), which is the only case that is not a tick.
function App:onStep(events, s)
  if self.obs and events ~= nil then self.obs:onEvents(events, s.heat) end
  if self.audio then
    for i = 1, #events do self.frameEvents[#self.frameEvents + 1] = events[i] end
  end
end

function App:startSession(c)
  self.recorder:flush(self.game.session)
  local sopts = Setup.sessionOpts(c.setup, c.seats, c.seed)
  self.game:hostSession(sopts, c.look)
  self.sessionLive = true
  self.demo = c.demo == true
  self.humans = {}
  for _, slot in ipairs(c.seats) do self.humans[slot] = true end
  self.recorder.newRecords = {}
  self.newRecords = self.recorder.newRecords
  self:newObserver()
  local seats = #c.seats > 0 and table.concat(c.seats, ",") or "-"
  print(("[arcade] session %s: seats %s, %s, seed %d"):format(c.reason, seats, tostring(sopts.heats), c.seed))
end

function App:advance()
  self.recorder:flush(self.game.session)
  local s = self.game.session
  local before = s.state
  Session.advance(s)
  if before == "standings" and s.state == "heat" then
    self.game:startedHeat() -- the gameplay latch for the next heat (P1-02)
    self:newObserver()
  end
  self.game:enterState(s.state)
end

function App:persist()
  local m = self.machine
  self.settings:set("setup", m.setup)
  for field, key in pairs(VOLUME_KEYS) do self.settings:set(key, m.audio[field]) end
  self.settings:set("muted", m.audio.muted and true or false)
  self.settings:set("music_in_race", m.audio.music_in_race and true or false)
  self.settings:save()
end

function App:execute(c)
  local name = c.cmd
  if name == "newSession" then
    self:startSession(c)
  elseif name == "endSession" then
    self.recorder:flush(self.game.session)
    self.sessionLive = false
    if self.audio then self.audio:cue("session_end") end
  elseif name == "advance" then
    self:advance()
  elseif name == "handOver" then
    Session.handOverToAI(self.game.session, c.slot)
  elseif name == "requireRelease" then
    Devices.requireRelease()
  elseif name == "persist" then
    self:persist()
  elseif name == "cue" then
    if self.audio then self.audio:cue(c.name) end
  elseif name == "mode" then
    self.audioMode = c.mode
  elseif name == "setVolumes" then
    if self.audio then self.audio:setVolumes(c.volumes) end
  elseif name == "look" then
    self.look = c.look
  elseif name == "quit" then
    love.event.quit()
  end
end

-- Records: a heat just ended -> everything it may record, once --------------------------------------------------------

function App:eligibilityCtx()
  local m = self.machine
  local ctx = { demo = self.demo, devUsed = self.dev or m.session.devUsed, handedOver = m.session.handedOver,
    humans = self.humans }
  local n = 0
  for _ in pairs(self.humans) do n = n + 1 end
  ctx.players = math.max(1, n)
  return ctx
end

-- Frame ---------------------------------------------------------------------------------------------------------

function App:update(dt)
  local game, m = self.game, self.machine
  self.time = self.time + dt
  if game.heartbeat then game:heartbeatUpdate(dt) end
  self:applyFocus(dt)
  Devices.update()
  local physical = {}
  for slot = 1, 4 do physical[slot] = Devices.physical(slot) end
  local events = self.nav:update(dt, physical, self.focused)
  local active, anyHeld, held = self.nav:context()
  local s = game.session
  local ctx = {
    active = active, focused = self.focused, padsLost = Devices.missing(), held = held,
    assetsReady = true, operatorQuit = self.operatorQuit, devUsed = self.dev, handOverLost = self.handOverLost,
    records = { saved = not self.records:persistFailed() },
  }
  if self.sessionLive then
    ctx.race = { state = s.state, phase = s.heat.phase, humansActive = anyHeld }
    if self.demo then ctx.demoFinished = s.state ~= "heat" end
  end
  self.operatorQuit, self.handOverLost = false, false
  local cmds = Machine.update(m, dt, events, ctx)
  for _, c in ipairs(cmds) do self:execute(c) end
  if m.stateChanged ~= self.seenChange then
    self.seenChange = m.stateChanged
    self.nav:disarmAll(physical)
  end
  if self.sessionLive then
    game:hostedUpdate(dt, m.paused or (game.paused and game.pauseReason == "dev"))
    self.recorder:update(dt, game.session, m.paused)
  else
    game.animTime = game.animTime + math.min(dt, 0.25)
  end
  if not self.prebuilt and self.bootFrames == 2 then
    -- behind the boot screen: the other look, so the demo can rotate day and night without a stall
    self.prebuilt = true
    game:prebuildLook(game.look == "day" and "night" or "day")
  end
  self.bootFrames = (self.bootFrames or 0) + 1
  self.flushT = self.flushT + dt
  if self.flushT >= 1 then
    self.flushT = 0
    self.records:flush()
    self.settings:flush()
  end
  if self.audio then
    local aok, err = pcall(self.audio.update, self.audio, dt, {
      mode = self.audioMode, session = self.sessionLive and game.session or nil, events = self.frameEvents,
      humans = self.humans, paused = m.paused, screenT = m.t, demo = self.demo, page = m.page,
    })
    if not aok and not self.audioErr then self.audioErr = err; print("[arcade] audio error: " .. tostring(err)) end
  end
  for i = #self.frameEvents, 1, -1 do self.frameEvents[i] = nil end
end

function App:env()
  local env = self.drawEnv
  if not env then
    env = { records = {}, settings = self.settings }
    self.drawEnv = env
  end
  env.time, env.anim = self.time, self.game.animTime
  env.session = self.sessionLive and self.game.session or nil
  env.art = self.game.art
  env.newRecords = self.newRecords
  env.records.saved = not self.records:persistFailed()
  env.records.top = function(kind, profile, n) return self.records:top(self.stadiumId, profile, kind, n or 5) end
  env.machine = self.machine
  return env
end

local function drawFallback(L, m)
  local PixelFont = require("src.render.pixelfont")
  love.graphics.setColor(0, 0, 0, 0.7)
  love.graphics.rectangle("fill", 0, 0, L.w, L.h)
  love.graphics.setColor(1, 1, 1, 1)
  PixelFont.print(("ARCADE: %s %s"):format(m.state, m.page or ""), 12, 12, { 1, 1, 1, 1 }, 2)
end

function App:draw()
  local game, m = self.game, self.machine
  local L = game.layout
  Screen.begin()
  local scene = (m.state == "race") or (m.state == "attract" and m.page == "demo" and self.sessionLive)
  if scene then
    game:drawContent(m.state == "race")
  end
  if self.AS then
    self.AS.draw(L, m, self:env()) -- also draws overlays, notices, transitions and the demo marquee
  elseif not scene then
    drawFallback(L, m)
  end
  Screen.finish(game.postEnabled and game.post or nil)
  if self.dev then require("src.dev.overlay").draw(game) end
end

-- Pass-throughs -------------------------------------------------------------------------------------------------

function App:keypressed(key)
  if key == "escape" then
    -- D6: a production machine ignores Escape unless the operator enabled it (config/arcade.lua: operator_quit)
    if self.allowDev then love.event.quit() else self.operatorQuit = true end
    return
  end
  if key == "return" and self.machine.overlay and self.machine.overlay.kind == "controller_lost" then
    self.handOverLost = true -- optional operator shortcut, not needed for recovery
  end
  self.game:keypressed(key)
end

function App:resized()
  self.game:resized()
  if self.AS then self.AS.prepare(self.game.layout) end
end
-- Focus changes are applied after 0.2 s of a stable value: the browser fires focus true/false/true in its first frame.
function App:focus(f)
  self.focusWanted, self.focusT = f and true or false, 0
end

function App:applyFocus(dt)
  if self.focusWanted == nil then return end
  self.focusT = self.focusT + dt
  if self.focusT >= 0.2 and self.focusWanted ~= self.focused then
    self.focused = self.focusWanted
    self.game.focused = self.focused
    if self.audio then self.audio:focus(self.focused) end
  end
end
function App:gamepadpressed() end
function App:joystickAdded(j) Devices.joystickAdded(j) end
function App:joystickRemoved(j) Devices.joystickRemoved(j) end

function App:advanceFixed(ticks) -- dev frame-sequence capture
  if self.sessionLive then self.game:advanceFixed(ticks) end
  self.time = self.time + ticks / 120
end

return App
