-- Audio: the game's whole sound layer behind one small API (docs/g3/CONTRACTS.md section 2). Pure Lua 5.1; the backend
-- (real love.audio or the recording fake) is injected, so everything here runs headless in the tests.
--
--   local Audio = require("src.audio")
--   local a = Audio.new{ backend = <backend>, manifest = <assets/audio/manifest>, config = <config/arcade.lua table>,
--                        settings = <volumes: { master=, engines=, ... } or an object with :get("volume_master")>,
--                        seed = <int> }
--   a:update(dt, ctx)       once per rendered frame AFTER the simulation steps. ctx = { mode, session, events, humans,
--                           paused, screenT, demo } (see CONTRACTS 2)
--   a:cue(name, params)     UI / machine cues
--   a:setVolumes(t)  a:focus(has)  a:stats()  a:stopAll()
--
-- The audio layer is a read-only observer: it reads ctx.session (heat, world, riders) and never writes to it, has its
-- own seeded generator, and creates no source after Audio.new returns (pools are built by loader.lua).
--
-- Crowd and music logic belong to other modules (src/audio/crowd.lua, music.lua). They are optional and loaded with
-- pcall(require): Crowd.new(opts) / Music.new(opts) with :update(dt, state) -> list of commands and an optional
-- :cue(name, params) -> list of commands. A command is { cue = <catalogue id>, gain = 0..1, pitch = 1, pan = 0,
-- layer = <key>, stop = true, fade = secs, duck = { db = -6, hold = 1.5 } }: for a looping cue the command SETS the
-- named layer (starts it when gain > 0, stops it at gain 0 or with stop = true), for a one-shot cue it triggers it.
local Catalog = require("src.audio.catalog")
local Loader = require("src.audio.loader")
local Voices = require("src.audio.voices")
local Mix = require("src.audio.mix")
local Prng = require("src.audio.prng")
local EngineModel = require("src.audio.engine_model")
local EngineVoice = require("src.audio.engine_voice")
local Observe = require("src.audio.observe")
local Cues = require("src.audio.cues")

local Audio = {}
Audio.__index = Audio

-- Slot -> engine character and fixed detune (four riders stay tellable apart besides their own rpm).
Audio.RIDERS = {
  { character = "tight", detune = 0.96 },
  { character = "deep", detune = 1.04 },
  { character = "tight", detune = 1.07 },
  { character = "deep", detune = 0.93 },
}

local ENGINE_PRIO_HUMAN, ENGINE_PRIO_AI = 8, 6

local function tryNew(modName, opts)
  local ok, mod = pcall(require, modName)
  if not ok or type(mod) ~= "table" or type(mod.new) ~= "function" then return nil end
  local ok2, inst = pcall(mod.new, opts)
  if ok2 and type(inst) == "table" then return inst end
  return nil
end

function Audio.new(opts)
  opts = opts or {}
  local config = opts.config or {}
  local self = setmetatable({
    backend = opts.backend, config = config, mode = "silent", frameErrors = 0, lastError = nil,
    rng = Prng.new(opts.seed or 1), t = 0, hookCh = {}, nUnknownCues = 0,
    masterApplied = -1,
  }, Audio)
  self.mix = Mix.new{ config = config, settings = opts.settings }
  self.voices = Voices.new{ backend = opts.backend, cap = config.max_sources or 32,
    watchdog = config.watchdog_period or 0.5 }
  self.bank = Loader.load{ backend = opts.backend, manifest = opts.manifest, root = opts.root, config = config }
  self.voices:register(self.bank)
  self.voices.busGain = self.mix.busGain
  self.observe = Observe.new()
  self.cues = Cues.new{ rng = self.rng }
  self.cues:reset()

  self.riders = {}
  for slot = 1, 4 do
    local def = Audio.RIDERS[slot]
    local r = {
      model = EngineModel.new(), inp = EngineModel.blank(), limiterT = -9,
      voice = self.bank.hasEngine and EngineVoice.new{
        voices = self.voices, bank = self.bank, character = def.character, detune = def.detune,
        rng = Prng.new((opts.seed or 1) * 31 + slot),
      } or nil,
      layers = { slide = self.voices:channel(), gravel = self.voices:channel(), scrape = self.voices:channel() },
      p = { gainMul = 1, pan = 0, active = false, prio = ENGINE_PRIO_AI },
    }
    self.riders[slot] = r
  end

  self.state = { riders = {}, order = {}, humans = {} } -- handed to crowd / music
  local seed = opts.seed or 1
  self.crowd = tryNew("src.audio.crowd", { rng = Prng.new(seed * 977 + 3), seed = seed * 977 + 3, config = config,
    bank = self.bank, manifest = opts.manifest })
  self.music = tryNew("src.audio.music", { rng = Prng.new(seed * 977 + 7), seed = seed * 977 + 7, config = config,
    bank = self.bank, manifest = opts.manifest })

  self:applyMaster(true)
  return self
end

-- Master volume goes to the backend (only when it moved).
function Audio:applyMaster(force)
  local g = self.mix:master()
  if force or math.abs(g - self.masterApplied) > 0.002 then
    self.masterApplied = g
    local ok = pcall(self.backend.master, g)
    if not ok then self.frameErrors = self.frameErrors + 1 end
  end
end

-- Layers (slide / gravel / scrape / hook loops) ----------------------------------------------------------------
local LAYER_FILE = { slide = "slide_loop", gravel = "gravel_loop", scrape = "scrape_loop" }

local function layer(self, ch, fileId, g, pitch, pan, prio)
  local rec = self.bank.files[fileId]
  if not rec then return end
  if g > 0.03 then
    if not ch:isOpen() then
      ch:open(fileId, g, pitch, pan, self.rng:next() * rec.duration, prio)
    else
      ch:set(g, pitch, pan)
    end
  elseif ch:isOpen() then
    if g < 0.012 then ch:close(0.08) else ch:set(g, pitch, pan) end
  end
end

-- One-shot cue by catalogue id with the ducking the catalogue asks for.
function Audio:play(cue, gain, pitch, pan, boost)
  local c = Catalog.byId[cue]
  if not c then
    self.nUnknownCues = self.nUnknownCues + 1
    return false
  end
  local ok = self.voices:oneShot(cue, gain or 1, pitch or 1, pan or 0, boost or 0)
  if ok and c.duck then self.mix:duck(-6, 1.5) end
  return ok
end

-- Execute commands from the crowd / music modules. Accepted shapes (crowd.lua and music.lua headers):
--   { cue|track = id, gain, pitch, pan, loop, stop, fade|fadeOut, layer, duck }  and  { duck = db, hold, release }
-- A one-shot id may carry a variant suffix ("crowd_cheer_2"): the pool rotates variants itself, so the base cue plays.
local function baseCue(self, id)
  if self.bank.cues[id] then return id end
  local base = type(id) == "string" and id:match("^(.-)_%d+$")
  if base and self.bank.cues[base] then return base end
  return nil
end

function Audio:runCommands(cmds)
  if type(cmds) ~= "table" then return end
  for i = 1, #cmds do
    local c = cmds[i]
    if type(c) == "table" then
      if c.duck then
        local d = type(c.duck) == "table" and c.duck or { db = c.duck, hold = c.hold }
        self.mix:duck(d.db or -6, d.hold or 1.5)
      end
      local id = c.cue or c.track
      local name = id and baseCue(self, id)
      local cue = name and self.bank.cues[name]
      local looped = cue and (c.loop == true or (c.loop == nil and cue.cue.loop))
      if cue and looped then
        local key = c.layer or id
        local ch = self.hookCh[key]
        if not ch then ch = self.voices:channel(); self.hookCh[key] = ch end
        local g = c.gain or 1
        if c.stop or g <= 0.003 then
          if ch:isOpen() then ch:close(c.fade or c.fadeOut or 0.15) end
        elseif not ch:isOpen() then
          local rec = cue.files[1]
          ch:open(rec.id, g, c.pitch or 1, c.pan or 0, c.seek, cue.cue.prio)
        else
          ch:set(g, c.pitch or 1, c.pan or 0)
        end
      elseif cue and not c.stop then
        self:play(name, c.gain or 1, c.pitch or 1, c.pan or 0, 0)
      elseif c.stop and id then
        local ch = self.hookCh[c.layer or id] or self.hookCh[type(c.stop) == "string" and c.stop or id]
        if ch and ch:isOpen() then ch:close(c.fade or c.fadeOut or 0.15) end
      end
    end
  end
end

local function hooks(self, dt, ctx, snap)
  local st = self.state
  st.dt, st.mode, st.demo, st.paused, st.screenT = dt, ctx.mode, ctx.demo, ctx.paused, ctx.screenT or 0
  st.session, st.events, st.humans = ctx.session, ctx.events, ctx.humans
  st.snap, st.valid = snap, snap.valid
  st.phase, st.flag, st.tapeState, st.raceT = snap.phase, snap.flag, snap.tapeState, snap.raceT
  st.riders, st.order, st.nRiders, st.lastLap = snap.riders, snap.order, snap.nRiders, snap.lastLap
  st.volumes = self.mix.vol
  st.music_in_race = self.mix.vol.music_in_race
  st.page, st.jingles = ctx.page, ctx.jingles
  if self.crowd and self.crowd.update then
    local ok, cmds = pcall(self.crowd.update, self.crowd, dt, st)
    if ok then self:runCommands(cmds) else self.frameErrors = self.frameErrors + 1; self.lastError = tostring(cmds) end
  end
  if self.music and self.music.update then
    local ok, cmds = pcall(self.music.update, self.music, dt, st)
    if ok then self:runCommands(cmds) else self.frameErrors = self.frameErrors + 1; self.lastError = tostring(cmds) end
  end
end

-- Engines -------------------------------------------------------------------------------------------------------
local function updateEngines(self, dt, snap, ctx, activeHeat)
  for slot = 1, 4 do
    local r = self.riders[slot]
    local sr
    if snap.valid then
      for i = 1, snap.nRiders do
        if snap.riders[i].slot == slot then sr = snap.riders[i]; break end
      end
    end
    local inp, m = r.inp, r.model
    if sr then
      inp.speed, inp.throttle, inp.revs, inp.clutch = sr.speed, sr.throttle, sr.revs, sr.clutch
      inp.launching, inp.spin, inp.gripUse = sr.launching, sr.spin, sr.gripUse
      inp.alphaR, inp.sliding = sr.alphaR, sr.sliding
      inp.fallen, inp.out, inp.finished, inp.finishT = sr.fallen, sr.out, sr.finished, sr.finishT
      inp.stopped = snap.phase == "stopped" or snap.phase == "done"
    else
      inp.fallen = false
      inp.out = true -- no rider in this slot: a dead engine
    end
    EngineModel.update(m, dt, inp)
    local p = r.p
    p.active = (sr ~= nil) and activeHeat and not ctx.paused and not (ctx.silentSlots and ctx.silentSlots[slot])
    p.gainMul = sr and Cues.riderGain(snap, sr) or 1
    p.pan = sr and sr.pan or 0
    p.prio = (sr and sr.human) and ENGINE_PRIO_HUMAN or ENGINE_PRIO_AI
    if r.voice then r.voice:update(dt, m, p) end
    -- the rev limiter chatters (ignition cut) while the engine sits on it with the clutch held
    if sr and p.active and m.limiter and sr.clutch and self.t - r.limiterT > 0.9 and m.alive then
      r.limiterT = self.t
      self:play("limiter_stutter", 0.55, 1, p.pan, 0)
    end
  end
end

local function updateLayers(self, snap, out, ctx, activeHeat)
  for slot = 1, 4 do
    local r = self.riders[slot]
    local idx
    if snap.valid and out then
      for i = 1, snap.nRiders do
        if snap.riders[i].slot == slot then idx = i; break end
      end
    end
    local L = idx and out.layers[idx]
    local boost = (L and L.human) and 1 or 0
    if L and activeHeat and not ctx.paused then
      layer(self, r.layers.slide, LAYER_FILE.slide, L.slide, L.slideP, L.pan, 5 + boost)
      layer(self, r.layers.gravel, LAYER_FILE.gravel, L.gravel, L.gravelP, L.pan, 4 + boost)
      layer(self, r.layers.scrape, LAYER_FILE.scrape, L.scrape, L.scrapeP, L.pan, 6 + boost)
    else
      for _, ch in pairs(r.layers) do ch:close(0.1) end
    end
  end
end

-- Public API ----------------------------------------------------------------------------------------------------
function Audio:update(dt, ctx)
  local ok, err = pcall(self.updateInner, self, dt or 0, ctx or {})
  if not ok then
    self.frameErrors = self.frameErrors + 1
    self.lastError = tostring(err)
  end
end

function Audio:updateInner(dt, ctx)
  if dt > 0.25 then dt = 0.25 end
  self.t = self.t + dt
  local mode = ctx.mode or "silent"
  if mode ~= self.mode then
    local prev = self.mode
    self.mode = mode
    if mode == "silent" then
      self:stopAll()
    elseif (prev == "race" or prev == "attract") and mode ~= "race" and mode ~= "attract" then
      self.cues:reset() -- the heat left the screen: forget its edges (engines fade through `active`)
    end
  end
  self.mix:update(dt, { mode = mode, demo = ctx.demo, paused = ctx.paused })
  self:applyMaster(false)

  local session = ctx.session
  local wantsHeat = (mode == "race" or mode == "attract") and session ~= nil
  local snap = self.observe:read(wantsHeat and session or nil, ctx.events, ctx.humans, dt)
  local activeHeat = snap.valid and session.state == "heat"

  updateEngines(self, dt, snap, ctx, activeHeat)

  local out
  if wantsHeat then
    out = self.cues:update(dt, snap, ctx.events)
    for i = 1, out.n do
      local s = out.shots[i]
      self:play(s.cue, s.gain, s.pitch, s.pan, s.prioBoost)
    end
  elseif self.cues.heat then
    self.cues:update(dt, snap, nil) -- clears its state
  end
  updateLayers(self, snap, out, ctx, activeHeat)

  hooks(self, dt, ctx, snap)
  self.voices:update(dt, self.mix.busGain)
end

function Audio:cue(name, params)
  params = params or {}
  local ok, err = pcall(function()
    if name == "heat_start" then
      self.cues:reset()
      for _, r in ipairs(self.riders) do r.model = EngineModel.new(); r.limiterT = -9 end
    elseif name == "session_end" then
      self:stopAll()
    elseif Catalog.byId[name] then
      self:play(name, params.gain or 1, params.pitch or 1, params.pan or 0, params.boost or 0)
    else
      self.nUnknownCues = self.nUnknownCues + 1
    end
    -- the crowd / music modules may react to machine cues (result, podium, record, ...)
    if self.music and self.music.jingle and name ~= "session_end" then self.music:jingle(name) end
    if self.music and self.music.cue then self:runCommands(self.music:cue(name, params)) end
    if self.crowd and self.crowd.cue then self:runCommands(self.crowd:cue(name, params)) end
  end)
  if not ok then
    self.frameErrors = self.frameErrors + 1
    self.lastError = tostring(err)
  end
end

function Audio:setVolumes(t) self.mix:setVolumes(t) end
function Audio:focus(has) self.mix:setFocus(has) end

function Audio:stopAll()
  self.voices:stopAll()
  for _, r in ipairs(self.riders) do
    if r.voice then r.voice:stop() end
    r.model = EngineModel.new()
  end
  self.cues:reset()
end

function Audio:stats()
  local s = self.voices:stats()
  s.frameErrors = self.frameErrors
  s.lastError = self.lastError or self.voices.lastError
  s.missing = #self.bank.missing
  s.unknownCues = self.nUnknownCues
  s.mode = self.mode
  return s
end

return Audio
