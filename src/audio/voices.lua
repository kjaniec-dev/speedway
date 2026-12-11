-- Voices: pre-allocated source pools, one-shot cues with polyphony caps, loop channels, priorities, stealing and a
-- global source cap. Pure Lua 5.1; the backend is injected. No source or table-per-play is created while playing: a
-- "slot" wraps each pre-made source once, and play/stop only flip it.
--
-- Rules:
--   * global cap (config.max_sources: 32 desktop, 24 web): when reached, the lowest-priority active slot (oldest
--     first) is stolen for a new sound of equal or higher priority; otherwise the new sound is dropped;
--   * per-cue polyphony (catalogue `voices`): beyond it the oldest voice of that cue is stolen (same priority rule);
--   * every backend call is wrapped: an error is counted (stats), the call is skipped, and after a burst of errors
--     the voices back off for a second instead of hammering a broken backend;
--   * a watchdog (every 0.5 s) re-plays loop slots that should be running but are not (a suspended or restarted
--     audio context, a source the OS took away).
local Voices = {}
Voices.__index = Voices

local max, min, abs = math.max, math.min, math.abs

function Voices.new(opts)
  local v = setmetatable({
    backend = opts.backend,
    cap = opts.cap or 32,
    bank = nil,
    all = {},                  -- every slot
    active = 0, peak = 0, byBus = {}, nCue = {},
    dropped = 0, stolen = 0, errors = 0, backoffs = 0, restarts = 0, playFailed = 0,
    errBurst = 0, errWindowStart = 0, mutedUntil = 0,
    token = 0, now = 0, wdT = 0, wdPeriod = opts.watchdog or 0.5,
    created = 0,
  }, Voices)
  return v
end

-- Backend call wrapper ------------------------------------------------------------------------------------------
function Voices:safe(fn, a, b, c, d)
  if self.now < self.mutedUntil then return nil end
  local ok, r = pcall(fn, a, b, c, d)
  if ok then
    if self.errBurst > 0 and self.now - self.errWindowStart > 1 then self.errBurst = 0 end
    return r, true
  end
  self.errors = self.errors + 1
  self.lastError = tostring(r)
  if self.now - self.errWindowStart > 1 then self.errWindowStart, self.errBurst = self.now, 0 end
  self.errBurst = self.errBurst + 1
  if self.errBurst >= 12 then
    self.mutedUntil = self.now + 1.0
    self.backoffs = self.backoffs + 1
    self.errBurst = 0
  end
  return nil, false
end

-- Pools ---------------------------------------------------------------------------------------------------------
-- Wraps every source of a loader bank in a slot.
function Voices:register(bank)
  self.bank = bank
  self.created = bank.created
  for _, rec in pairs(bank.files) do
    rec.slots = {}
    for i, src in ipairs(rec.sources) do
      local s = {
        src = src, file = rec, bus = rec.bus, cueId = rec.cueId, active = false, token = 0,
        gain = 1, mul = 1, pitch = 1, pan = 0, applied = -1, appliedPitch = -1, appliedPan = 9,
        loop = rec.isLoop, prio = (rec.cue and rec.cue.prio) or 5, start = 0, endT = 0, fade = 0,
        dirty = true, needsStop = false, index = i,
      }
      rec.slots[i] = s
      self.all[#self.all + 1] = s
    end
  end
  for id, c in pairs(bank.cues) do
    c.active, c.rr = 0, 1
    self.nCue[id] = c
  end
end

-- Internal: leave the slot (stop the source when `stop` is true).
function Voices:release(slot, stop)
  if not slot.active then return end
  slot.active = false
  slot.token = slot.token + 1 -- invalidates any channel still pointing here
  self.active = self.active - 1
  self.byBus[slot.bus] = (self.byBus[slot.bus] or 1) - 1
  local c = self.nCue[slot.cueId]
  if c then c.active = c.active - 1 end
  if stop then
    local _, ok = self:safe(slot.src.stop, slot.src)
    slot.needsStop = not ok -- a stop that failed (or fell into a back-off) is retried by update()
  else
    slot.needsStop = true
  end
end

-- Lowest priority, oldest first. Returns the slot and its priority.
function Voices:victim(filter, cueId)
  local best
  for i = 1, #self.all do
    local s = self.all[i]
    if s.active and (not filter or s.cueId == cueId) then
      if not best or s.prio < best.prio or (s.prio == best.prio and s.start < best.start) then best = s end
    end
  end
  return best
end

-- Take a free slot of this file, stealing if the cue or the global cap demands it. nil = the sound is dropped.
function Voices:acquire(rec, prio, cueRec)
  if self.now < self.mutedUntil then return nil end
  -- per-cue polyphony
  if cueRec and cueRec.active >= cueRec.cue.voices then
    local v = self:victim(true, cueRec.cue.id)
    if v and v.prio <= prio then
      self:release(v, true)
      self.stolen = self.stolen + 1
    else
      self.dropped = self.dropped + 1
      return nil
    end
  end
  local slot
  for i = 1, #rec.slots do
    if not rec.slots[i].active then slot = rec.slots[i]; break end
  end
  if not slot then
    -- every clone of this file is busy: steal its oldest if allowed
    local oldest
    for i = 1, #rec.slots do
      local s = rec.slots[i]
      if not oldest or s.start < oldest.start then oldest = s end
    end
    if oldest and oldest.prio <= prio then
      self:release(oldest, true)
      self.stolen = self.stolen + 1
      slot = oldest
    else
      self.dropped = self.dropped + 1
      return nil
    end
  end
  if self.active >= self.cap then
    local v = self:victim()
    if v and v.prio <= prio then
      self:release(v, true)
      self.stolen = self.stolen + 1
    else
      self.dropped = self.dropped + 1
      return nil
    end
  end
  return slot
end

-- Start a slot playing. busGain is applied by update(); gain here is the cue-level gain.
function Voices:start(slot, gain, pitch, pan, loop, seekSec, prio)
  local src = slot.src
  if slot.needsStop then self:safe(src.stop, src); slot.needsStop = false end
  slot.gain, slot.mul, slot.pitch, slot.pan, slot.loop = gain, 1, pitch, pan or 0, loop
  slot.prio = prio or slot.prio
  slot.fade = 0
  slot.start = self.now
  slot.active = true
  slot.token = slot.token + 1
  self.active = self.active + 1
  if self.active > self.peak then self.peak = self.active end
  self.byBus[slot.bus] = (self.byBus[slot.bus] or 0) + 1
  local c = self.nCue[slot.cueId]
  if c then c.active = c.active + 1 end
  if slot.looping ~= loop then
    self:safe(src.setLooping, src, loop)
    slot.looping = loop
  end
  local vol = gain * (self.busGain and (self.busGain(slot.bus) or 1) or 1)
  self:safe(src.setVolume, src, vol)
  slot.applied = vol
  self:safe(src.setPitch, src, pitch)
  slot.appliedPitch = pitch
  if pan and pan ~= 0 or slot.appliedPan ~= 9 then
    self:safe(src.setPosition, src, pan or 0, 0, -1)
    slot.appliedPan = pan or 0
  end
  if seekSec and seekSec > 0 then self:safe(src.seek, src, min(seekSec, max(0, slot.file.duration - 0.001))) end
  local _, ok = self:safe(src.play, src)
  if not ok then
    self.playFailed = self.playFailed + 1
    self:release(slot, false)
    return false
  end
  slot.endT = loop and math.huge or (self.now + slot.file.duration / max(pitch, 0.05) + 0.04)
  return true
end

-- One-shot cue by catalogue id. Returns true when it started.
function Voices:oneShot(cueId, gain, pitch, pan, prioBoost)
  local c = self.nCue[cueId]
  if not c then return false end
  local cue = c.cue
  local n = #c.files
  local startIdx = c.rr
  c.rr = c.rr % n + 1
  -- prefer a variant with a free clone
  local rec
  for k = 0, n - 1 do
    local f = c.files[(startIdx - 1 + k) % n + 1]
    for i = 1, #f.slots do
      if not f.slots[i].active then rec = f; break end
    end
    if rec then break end
  end
  rec = rec or c.files[startIdx]
  local prio = cue.prio + (prioBoost or 0)
  local slot = self:acquire(rec, prio, c)
  if not slot then return false end
  return self:start(slot, gain or 1, pitch or 1, pan or 0, false, nil, prio)
end

-- Loop channels -------------------------------------------------------------------------------------------------
local Channel = {}
Channel.__index = Channel

function Voices:channel()
  return setmetatable({ v = self, slot = nil, token = -1 }, Channel)
end

function Channel:isOpen()
  local s = self.slot
  return s ~= nil and s.active and s.token == self.token
end

-- Start the loop file `fileId` (a looping file of the bank) on this channel at an optional seek position.
function Channel:open(fileId, gain, pitch, pan, seekSec, prio)
  local v = self.v
  if self:isOpen() then self:close() end
  local rec = v.bank.files[fileId]
  if not rec then return false end
  local cueRec = rec.cueId and v.nCue[rec.cueId] or nil
  local slot = v:acquire(rec, prio or 5, cueRec)
  if not slot then return false end
  if not v:start(slot, gain, pitch, pan, true, seekSec, prio) then return false end
  self.slot, self.token = slot, slot.token
  return true
end

function Channel:set(gain, pitch, pan)
  if not self:isOpen() then return end
  local s = self.slot
  s.gain = gain
  if pitch then s.pitch = pitch end
  if pan then s.pan = pan end
  s.dirty = true
end

function Channel:close(fadeSec)
  if not self:isOpen() then self.slot = nil; return end
  local s = self.slot
  if fadeSec and fadeSec > 0 and s.gain > 0.01 then
    s.fade = s.gain / fadeSec
    s.prio = math.min(s.prio, 2) -- a fading voice is the first to be stolen
  else
    self.v:release(s, true)
  end
  self.slot = nil
end

function Channel:tell()
  if not self:isOpen() then return nil end
  local t = self.v:safe(self.slot.src.tell, self.slot.src)
  return t
end

function Channel:file()
  return self:isOpen() and self.slot.file or nil
end

function Channel:setPriority(p)
  if self:isOpen() then self.slot.prio = p end
end

-- Frame update --------------------------------------------------------------------------------------------------
-- busGain(bus) -> linear gain of the bus (mix); applies volumes, ends one-shots, fades, runs the watchdog.
function Voices:update(dt, busGain)
  self.busGain = busGain
  local ok, t = pcall(self.backend.now)
  self.now = ok and t or (self.now + dt)
  local all = self.all
  for i = 1, #all do
    local s = all[i]
    if not s.active then
      if s.needsStop and self.now >= self.mutedUntil then
        local _, ok3 = self:safe(s.src.stop, s.src)
        if ok3 then s.needsStop = false end
      end
    else
      if s.fade > 0 then
        s.gain = s.gain - s.fade * dt
        s.dirty = true
        if s.gain <= 0.002 then self:release(s, true) end
      end
    end
    if s.active then
      if not s.loop and self.now >= s.endT then
        self:release(s, false)
      else
        local vol = s.gain * s.mul * (busGain(s.bus) or 1)
        if vol < 0 then vol = 0 end
        if abs(vol - s.applied) > 0.0015 or (vol == 0) ~= (s.applied == 0) then
          self:safe(s.src.setVolume, s.src, vol)
          s.applied = vol
        end
        if abs(s.pitch - s.appliedPitch) > 0.0004 * s.appliedPitch then
          if s.pitch > 0 then self:safe(s.src.setPitch, s.src, s.pitch) end
          s.appliedPitch = s.pitch
        end
        if abs(s.pan - s.appliedPan) > 0.01 then
          self:safe(s.src.setPosition, s.src, s.pan, 0, -1)
          s.appliedPan = s.pan
        end
        s.dirty = false
      end
    end
  end
  -- watchdog
  self.wdT = self.wdT + dt
  if self.wdT >= self.wdPeriod then
    self.wdT = 0
    for i = 1, #all do
      local s = all[i]
      if s.active and s.loop and s.fade == 0 then
        local playing, ok2 = self:safe(s.src.isPlaying, s.src)
        if ok2 and not playing then
          self:safe(s.src.setLooping, s.src, true)
          self:safe(s.src.setVolume, s.src, s.applied)
          self:safe(s.src.setPitch, s.src, s.appliedPitch)
          self:safe(s.src.play, s.src)
          self.restarts = self.restarts + 1
        end
      end
    end
  end
end

-- Silence everything at once.
function Voices:stopAll()
  for i = 1, #self.all do
    local s = self.all[i]
    if s.active then self:release(s, true) end
  end
end

function Voices:stats()
  return {
    sources = self.active, peakSources = self.peak, byBus = self.byBus, created = self.created,
    clips = self.dropped + self.stolen, dropped = self.dropped, stolen = self.stolen, errors = self.errors,
    backoffs = self.backoffs, watchdogRestarts = self.restarts, playFailed = self.playFailed,
  }
end

return Voices
