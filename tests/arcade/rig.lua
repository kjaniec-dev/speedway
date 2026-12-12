-- Test rig for the arcade machine: the REAL Router (fake keyboard and fake pads), the real Nav and Machine, and a
-- session driver that plays the integrator's role (it executes the machine's commands). Two session kinds:
--   fake  a scripted heat (grid -> racing -> result -> standings ... -> final), fast and deterministic: for the policy
--         and fuzz tests;
--   real  src/app/session.lua with the real input path (Router:action) and the release latch: for the P1-02
--         carry-over scenarios replayed through the arcade flow.
-- Not a test module (it is not listed in tests/arcade/index.lua).
local Router = require("src.input.router")
local Nav = require("src.arcade.nav")
local Machine = require("src.arcade.machine")
local Setup = require("src.arcade.setup")
local Config = require("config.arcade")
local bindings = require("config.bindings")

local Rig = {}
Rig.__index = Rig

local TICK = 1 / 120

local nextPad = 0
local function fakePad()
  nextPad = nextPad + 1
  local pad = { connected = true, buttons = {}, axes = { leftx = 0, lefty = 0 }, guid = "pad" .. nextPad }
  function pad:isConnected() return self.connected end
  function pad:isGamepad() return true end
  function pad:isGamepadDown(b) return self.buttons[b] == true end
  function pad:getGamepadAxis(a) return self.axes[a] or 0 end
  function pad:getGUID() return self.guid end
  return pad
end

local function keyFor(slot, ctl) return bindings.players[slot].keys[ctl][1] end
Rig.keyFor = keyFor

-- o = { cfg, setup, baseSeed, audio, real = bool, laps = n, heatRacing = seconds, graceFrames }
function Rig.new(o)
  o = o or {}
  local r = setmetatable({}, Rig)
  r.down = {}
  r.router = Router.new(bindings, { keyDown = function(k) return r.down[k] == true end })
  r.cfg = o.cfg or Config
  r.nav = Nav.new(r.cfg.nav)
  r.m = Machine.new({ config = r.cfg, setup = o.setup, baseSeed = o.baseSeed or 100, audio = o.audio })
  r.real = o.real
  r.laps = o.laps or 1
  r.heatRacing = o.heatRacing or 40
  r.focused = true
  r.assetsReady = true
  r.devUsed = false
  r.records = { saved = true }
  r.log = {}
  r.frames, r.time = 0, 0
  r.sess = nil
  r.pads = {}
  r.seenChange = r.m.stateChanged
  r.acc = 0
  r.demoFinished = false
  r.actionsSeen = {} -- real mode: slot -> list of per-tick actions of the last frame (for latch checks)
  return r
end

-- Controls ---------------------------------------------------------------------------------------------------------

function Rig:press(slot, ctl)
  if self.pads[slot] and self.padMode and self.padMode[slot] then
    local map = { a = "a", b = "b", up = "dpup", down = "dpdown", left = "dpleft", right = "dpright" }
    self.pads[slot].buttons[map[ctl]] = true
  else
    self.down[keyFor(slot, ctl)] = true
  end
end

function Rig:release(slot, ctl)
  self.down[keyFor(slot, ctl)] = nil
  if self.pads[slot] then
    local map = { a = "a", b = "b", up = "dpup", down = "dpdown", left = "dpleft", right = "dpright" }
    self.pads[slot].buttons[map[ctl]] = nil
  end
end

function Rig:releaseAll()
  self.down = {}
  for _, p in pairs(self.pads) do p.buttons = {} end
end

-- Plug a fake gamepad into player `slot` (pads are attached in slot order, so plug slot 1 first).
function Rig:plug(slot, usePad)
  local pad = fakePad()
  self.pads[slot] = pad
  self.padMode = self.padMode or {}
  self.padMode[slot] = usePad ~= false
  self.router:joystickAdded(pad)
  return pad
end

function Rig:unplug(slot)
  local pad = self.pads[slot]
  pad.connected = false
  self.router:joystickRemoved(pad)
end

function Rig:replug(slot)
  local pad = self.pads[slot]
  pad.connected = true
  self.router:joystickAdded(pad)
end

-- Session driver -------------------------------------------------------------------------------------------------------

function Rig:sessState()
  local s = self.sess
  if not s then return nil end
  if s.fake then return s.state end
  return s.real.state
end

function Rig:sessPhase()
  local s = self.sess
  if not s then return nil end
  if s.fake then return s.phase end
  return s.real.heat.phase
end

function Rig:newSession(c)
  local opts = Setup.sessionOpts(c.setup, c.seats, c.seed)
  local s = { demo = c.demo, cmd = c, opts = opts }
  if self.real then
    local Session = require("src.app.session")
    opts.rulesOverride = { laps = self.laps }
    s.real = Session.new(opts)
  else
    s.fake = true
    s.state, s.phase, s.t = "heat", "grid", 0
    s.heatNo = 1
    s.heats = c.demo and 1 or Setup.heatsOf(c.setup)
    s.human = {}
    for _, slot in ipairs(c.seats) do s.human[slot] = true end
  end
  self.sess = s
  self.demoFinished = false
  self.acc = 0
end

function Rig:advance()
  local s = self.sess
  if not s then return end
  if s.fake then
    if s.state == "result" then
      s.state = (s.heatNo >= s.heats) and "final" or "standings"
    elseif s.state == "standings" then
      s.heatNo = s.heatNo + 1
      s.state, s.phase, s.t = "heat", "grid", 0
      self.router:requireRelease() -- Game:startedHeat
    end
  else
    local Session = require("src.app.session")
    Session.advance(s.real)
    if s.real.state == "heat" then self.router:requireRelease() end -- Game:startedHeat
    self.acc = 0
  end
end

function Rig:apply(cmds)
  for _, c in ipairs(cmds) do
    self.log[#self.log + 1] = { frame = self.frames, time = self.time, cmd = c }
    if c.cmd == "newSession" then
      if self.sess and c.reason ~= "rematch" then error("newSession while a session is live (" .. tostring(c.reason) .. ")") end
      self:newSession(c)
    elseif c.cmd == "endSession" then
      if not self.sess then error("endSession without a session") end
      self.sess = nil
    elseif c.cmd == "advance" then
      self:advance()
    elseif c.cmd == "handOver" then
      local s = self.sess
      if not s then error("handOver without a session") end
      if s.fake then s.human[c.slot] = nil
      else require("src.app.session").handOverToAI(s.real, c.slot) end
    elseif c.cmd == "requireRelease" then
      self.router:requireRelease()
    end
  end
end

function Rig:simulate(dt)
  local s = self.sess
  if not s or self.m.paused then return end
  if s.fake then
    if s.state ~= "heat" then return end
    s.t = s.t + dt
    if s.phase == "grid" and s.t >= 2 then s.phase, s.t = "racing", 0
    elseif s.phase == "racing" and s.t >= self.heatRacing then
      s.phase, s.state = "done", "result"
      if s.demo then self.demoFinished = true end
    end
    return
  end
  local Session = require("src.app.session")
  local real = s.real
  self.acc = self.acc + math.min(dt, 0.25)
  local acts
  while self.acc >= TICK and real.state == "heat" do
    acts = {}
    for slot = 1, 4 do
      if real.human[slot] then acts[slot] = self.router:action(slot) end
    end
    self.lastActs = acts
    Session.step(real, acts)
    self.acc = self.acc - TICK
    if self.onTick then self.onTick(self, real, acts) end
  end
  if real.state == "result" and s.demo then self.demoFinished = true end
end

function Rig:raceCtx(anyHeld)
  local st = self:sessState()
  if not st then return nil end
  return { state = st, phase = self:sessPhase(), humansActive = anyHeld }
end

-- One frame ------------------------------------------------------------------------------------------------------------

function Rig:frame(dt)
  dt = dt or 1 / 60
  self.router:setFocus(self.focused)
  self.router:update()
  local phys = {}
  for slot = 1, 4 do phys[slot] = self.router:physical(slot) end
  local events = self.nav:update(dt, phys, self.focused)
  local active, anyHeld, held = self.nav:context()
  local ctx = {
    active = active, focused = self.focused, padsLost = self.router:missing(), held = held,
    assetsReady = self.assetsReady, devUsed = self.devUsed, records = self.records,
    operatorQuit = self.operatorQuit, race = self:raceCtx(anyHeld), demoFinished = self.demoFinished,
  }
  self.operatorQuit = false
  local cmds = Machine.update(self.m, dt, events, ctx)
  self:apply(cmds)
  if self.m.stateChanged ~= self.seenChange then
    self.seenChange = self.m.stateChanged
    self.nav:disarmAll(phys)
  end
  self:simulate(dt)
  self.frames = self.frames + 1
  self.time = self.time + dt
  return cmds, events
end

function Rig:run(seconds, dt)
  dt = dt or 1 / 60
  local n = math.ceil(seconds / dt - 1e-9)
  for _ = 1, n do self:frame(dt) end
end

-- Run until pred(rig) is true (checked before each frame); returns true when it became true within `maxSeconds`.
function Rig:runUntil(pred, maxSeconds, dt)
  dt = dt or 1 / 60
  local n = math.ceil(maxSeconds / dt)
  for _ = 1, n do
    if pred(self) then return true end
    self:frame(dt)
  end
  return pred(self)
end

-- Press a control for one frame, then let go (the machine sees one fresh edge).
function Rig:tap(slot, ctl, dt)
  self:press(slot, ctl)
  self:frame(dt)
  self:release(slot, ctl)
  self:frame(dt)
end

function Rig:cmds(name)
  local out = {}
  for _, e in ipairs(self.log) do
    if e.cmd.cmd == name then out[#out + 1] = e.cmd end
  end
  return out
end

function Rig:cues()
  local out = {}
  for _, e in ipairs(self.log) do
    if e.cmd.cmd == "cue" then out[#out + 1] = e.cmd.name end
  end
  return out
end

function Rig:clearLog() self.log = {} end

function Rig:state() return self.m.state end

return Rig
