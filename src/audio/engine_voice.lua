-- Engine voice: plays one rider's engine from the baked loop family. Per frame it takes the model's rpm / load /
-- gain / rasp and turns them into sources:
--   * the anchor loop nearest (in log rpm, with hysteresis) to the wanted rpm, played as an ON and an OFF source whose
--     pitch is (wanted pulse rate) x (the loop's pulse period), so the pitch moves smoothly with rpm;
--   * ON gain = sqrt(load), OFF gain = sqrt(1 - load): the two layers are phase locked (same length and pulse
--     positions) so the crossfade between firing and overrun has no flam;
--   * when the anchor changes, the new loop starts at the SAME PULSE PHASE (seek to the pulse index and fraction of
--     the old loop mapped into the new one) and the old one fades out over about 120 ms (equal power). If seek is
--     unreliable the double pulse is accepted (backend.seekWorks = false in the null backend tests that path);
--   * rasp adds a small random pitch and gain flutter (the rough, tearing sound of a slide or wheelspin), a slow
--     per-rider drift keeps two bikes that happen to be at the same rpm from beating forever;
--   * a layer whose gain stays below a threshold gives its source back (about 2 sources per rider in steady state).
-- Pure Lua 5.1, no LÖVE; backends are injected through `voices`.
local EngineVoice = {}
EngineVoice.__index = EngineVoice

local log, sqrt, sin, max, min, floor = math.log, math.sqrt, math.sin, math.max, math.min, math.floor

EngineVoice.PARAMS = {
  xfade = 0.12,        -- s: crossfade when the anchor changes
  hysteresis = 0.05,   -- share of rpm beyond the log midpoint before the anchor changes
  onThreshold = 0.012, -- gain below which a layer is closed (after lingerClose)
  openThreshold = 0.02,
  lingerClose = 0.20,  -- s below the threshold before the source is given back
  flutterPitch = 0.022,
  flutterGain = 0.14,
  driftPitch = 0.004,
  syncEvery = 0.25,    -- s between position re-syncs from tell()
  fadeOut = 0.35,      -- s: fade-out when the engine is switched off (state change)
}

function EngineVoice.new(opts)
  local P = opts.params or EngineVoice.PARAMS
  local list = opts.bank.engine[opts.character]
  local v = opts.voices
  local self = setmetatable({
    P = P, voices = v, list = list, n = list and #list or 0, rng = opts.rng, detune = opts.detune or 1,
    character = opts.character,
    curIdx = nil, pos = 0, sync = 0,
    fl = 0, fl2 = 0, dphase = (opts.rng and opts.rng:next() or 0) * 6.2832,
    fadeMul = 0,
    sets = {}, cur = nil, fades = {}, nFades = 0,
    lastPitch = 1, lastGOn = 0, lastGOff = 0, switches = 0,
  }, EngineVoice)
  for i = 1, 3 do
    self.sets[i] = { on = v:channel(), off = v:channel(), lowOn = 0, lowOff = 0, mul = 1, t = 0, idx = nil,
      inUse = false }
  end
  return self
end

local function setClose(s, fade)
  s.on:close(fade)
  s.off:close(fade)
  s.inUse = false
end

function EngineVoice:freeSet()
  for i = 1, #self.sets do
    if not self.sets[i].inUse then return self.sets[i] end
  end
  -- recycle the oldest fading set
  local oldest, oi = nil, nil
  for i = 1, self.nFades do
    local s = self.fades[i]
    if not oldest or s.t > oldest.t then oldest, oi = s, i end
  end
  if oldest then
    setClose(oldest)
    table.remove(self.fades, oi)
    self.nFades = self.nFades - 1
    return oldest
  end
  return self.sets[1]
end

function EngineVoice:chooseIdx(rpm)
  local list, n = self.list, self.n
  local i = self.curIdx
  if not i then
    i = 1
    local best = math.huge
    for k = 1, n do
      local d = math.abs(log(rpm / list[k].rpm))
      if d < best then best, i = d, k end
    end
    return i
  end
  local h = 1 + self.P.hysteresis
  while i < n and rpm > sqrt(list[i].rpm * list[i + 1].rpm) * h do i = i + 1 end
  while i > 1 and rpm < sqrt(list[i - 1].rpm * list[i].rpm) / h do i = i - 1 end
  return i
end

-- Switch to anchor idx at the same pulse phase.
function EngineVoice:switchTo(idx)
  local old = self.cur
  local oldEntry = self.curIdx and self.list[self.curIdx]
  local new = self.list[idx]
  local newPos = 0
  if oldEntry then
    local nIdx = floor(self.pos / oldEntry.period)
    local phase = self.pos / oldEntry.period - nIdx
    newPos = ((nIdx % new.pulses) + phase) * new.period
    if newPos >= new.duration then newPos = newPos - new.duration end
  end
  if old and old.inUse and (old.on:isOpen() or old.off:isOpen()) then
    -- keep the old loop for the crossfade (at most two fading sets)
    old.t, old.mul = 0, 1
    old.on:setPriority(3)
    old.off:setPriority(3)
    self.nFades = self.nFades + 1
    self.fades[self.nFades] = old
    if self.nFades > 2 then
      setClose(self.fades[1])
      table.remove(self.fades, 1)
      self.nFades = self.nFades - 1
    end
  elseif old then
    setClose(old)
  end
  local s = self:freeSet()
  s.inUse, s.idx, s.lowOn, s.lowOff, s.t = true, idx, 0, 0, 0
  s.mul = oldEntry and 0 or 1 -- the first loop of an engine fades in through the model's own gain envelope
  self.cur = s
  self.curIdx = idx
  self.pos = newPos
  self.switches = self.switches + 1
  return s
end

-- Keep one layer of one set at (gain, pitch): open it when it is wanted, give it back when it has been quiet.
local function drive(self, s, layer, rec, gain, pitch, pan, dt, prio)
  local ch = layer == "on" and s.on or s.off
  local lowKey = layer == "on" and "lowOn" or "lowOff"
  local P = self.P
  if ch:isOpen() then
    if gain < P.onThreshold then
      s[lowKey] = s[lowKey] + dt
      if s[lowKey] >= P.lingerClose then ch:close(); return end
    else
      s[lowKey] = 0
    end
    ch:set(gain, pitch, pan)
  elseif gain > P.openThreshold then
    s[lowKey] = 0
    -- phase lock to the sibling layer when it is running, else to the tracked position
    local other = layer == "on" and s.off or s.on
    local seek = self.pos
    if other:isOpen() then
      local t = other:tell()
      if type(t) == "number" then seek = t end
    end
    ch:open(layer == "on" and rec.on.id or rec.off.id, gain, pitch, pan, seek, prio)
  end
end

-- m: engine model; p = { gainMul, pan, active, prio }
function EngineVoice:update(dt, m, p)
  if self.n == 0 or dt <= 0 then return end
  local P = self.P
  if dt > 0.1 then dt = 0.1 end

  -- flutter and drift
  self.fl = self.fl + (self.rng:noise() - self.fl) * min(1, dt * 28)
  self.fl2 = self.fl2 + (self.rng:noise() - self.fl2) * min(1, dt * 20)
  self.dphase = self.dphase + dt * 2.3
  local rasp = m.rasp
  local flutter = 1 + P.flutterPitch * rasp * self.fl * 2 + P.driftPitch * sin(self.dphase)
  local rpmEff = m.rpm * self.detune * m.pitchMul * flutter

  -- on/off of the whole engine (state changes fade, they do not cut)
  if p.active then
    self.fadeMul = min(1, self.fadeMul + dt / 0.12)
  else
    self.fadeMul = max(0, self.fadeMul - dt / P.fadeOut)
  end
  local level = m.gain * (p.gainMul or 1) * self.fadeMul * (1 + P.flutterGain * rasp * self.fl2)
  local load = max(0, min(1, m.load))
  local gOn, gOff = level * sqrt(load), level * sqrt(1 - load)
  self.lastGOn, self.lastGOff = gOn, gOff

  local silent = level < P.onThreshold * 0.5
  if silent and not self.cur then return end

  -- anchor choice and switch
  local idx = self:chooseIdx(rpmEff)
  if idx ~= self.curIdx and not silent then self:switchTo(idx) end
  local s = self.cur
  if not s then return end
  local entry = self.list[s.idx]
  local pitch = max(0.4, min(2.2, (rpmEff / 120) * entry.period))
  self.lastPitch = pitch

  -- track the loop position (re-synced from the source now and then)
  self.pos = (self.pos + dt * pitch) % entry.duration
  self.sync = self.sync + dt
  if self.sync >= P.syncEvery then
    self.sync = 0
    local ch = s.on:isOpen() and s.on or (s.off:isOpen() and s.off or nil)
    if ch then
      local t = ch:tell()
      if type(t) == "number" and t >= 0 and t < entry.duration then self.pos = t end
    end
  end

  -- crossfade
  local xf = P.xfade
  if s.mul < 1 then
    s.t = s.t + dt
    s.mul = min(1, s.t / xf)
  end
  local pan = p.pan or 0
  local prio = p.prio or 6
  local mulIn = sin(s.mul * 1.5708)
  drive(self, s, "on", entry, gOn * mulIn, pitch, pan, dt, prio)
  drive(self, s, "off", entry, gOff * mulIn, pitch, pan, dt, prio)

  local i = 1
  while i <= self.nFades do
    local f = self.fades[i]
    f.t = f.t + dt
    local x = f.t / xf
    if x >= 1 then
      setClose(f)
      table.remove(self.fades, i)
      self.nFades = self.nFades - 1
    else
      local fe = self.list[f.idx]
      local fp = max(0.4, min(2.2, (rpmEff / 120) * fe.period))
      local mulOut = sin((1 - x) * 1.5708)
      if f.on:isOpen() then f.on:set(gOn * mulOut, fp, pan) end
      if f.off:isOpen() then f.off:set(gOff * mulOut, fp, pan) end
      i = i + 1
    end
  end

  -- engine fully faded out: give every source back
  if silent then self:stop() end
end

-- Silence at once and forget the anchor (next start picks it afresh).
function EngineVoice:stop()
  for i = 1, #self.sets do
    local s = self.sets[i]
    s.on:close()
    s.off:close()
    s.inUse = false
  end
  self.fades, self.nFades = {}, 0
  self.cur, self.curIdx = nil, nil
end

function EngineVoice:openCount()
  local n = 0
  for i = 1, #self.sets do
    local s = self.sets[i]
    if s.on:isOpen() then n = n + 1 end
    if s.off:isOpen() then n = n + 1 end
  end
  return n
end

return EngineVoice
