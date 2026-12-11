-- Recording fake audio backend: what every audio test (and the offline run-up render) plays through. Pure Lua 5.1.
-- It implements the backend interface of docs/g3/CONTRACTS.md section 2.1 with a virtual clock, counts every
-- source created, can inject failures, and can optionally mix real sample data into an output buffer (render()).
--
--   local b = Null.new{ manifest = <assets/audio manifest>, root = "assets/audio/", maxPlaying = 64,
--                       data = function(path) -> samples, rate | nil   -- optional, enables render() }
--   b.load(path, kind) -> source | nil     b.master(v)     b.now()
--   b.advance(dt)                          move the virtual clock (positions, one-shot endings)
--   b.render(dt) -> array of mono samples  advance AND mix (needs `data`)
--   b.created / b.playing() / b.peakPlaying / b.calls / b.failNext = n (the next n source calls raise an error)
local Null = {}

local floor = math.floor

local Source = {}
Source.__index = Source

local function fail(b)
  if b.failNext > 0 then
    b.failNext = b.failNext - 1
    b.failures = b.failures + 1
    error("null backend: injected failure")
  end
end

function Source:clone()
  local b = self.b
  b.calls.clone = b.calls.clone + 1
  fail(b)
  local c = setmetatable({
    b = b, path = self.path, kind = self.kind, duration = self.duration, data = self.data, rate = self.rate,
    volume = 1, pitch = 1, looping = false, playing = false, pos = 0, x = 0, y = 0, z = 0, relative = false,
    plays = 0, id = b.created + 1,
  }, Source)
  b.created = b.created + 1
  b.sources[#b.sources + 1] = c
  return c
end

function Source:play()
  local b = self.b
  b.calls.play = b.calls.play + 1
  fail(b)
  if self.playing then return true end
  if b.playingCount >= b.maxPlaying then return false end -- like OpenAL running out of hardware sources
  self.playing = true
  self.plays = self.plays + 1
  b.playingCount = b.playingCount + 1
  if b.playingCount > b.peakPlaying then b.peakPlaying = b.playingCount end
  if b.record then
    b.log[#b.log + 1] = { t = b.clock, op = "play", path = self.path, id = self.id, vol = self.volume,
      pitch = self.pitch, pos = self.pos }
  end
  return true
end

function Source:stop()
  local b = self.b
  b.calls.stop = b.calls.stop + 1
  fail(b)
  if self.playing then
    self.playing = false
    b.playingCount = b.playingCount - 1
    if b.record then b.log[#b.log + 1] = { t = b.clock, op = "stop", path = self.path, id = self.id } end
  end
  self.pos = 0
end

function Source:pause()
  local b = self.b
  b.calls.pause = b.calls.pause + 1
  fail(b)
  if self.playing then
    self.playing = false
    b.playingCount = b.playingCount - 1
  end
end

function Source:isPlaying()
  self.b.calls.isPlaying = self.b.calls.isPlaying + 1
  fail(self.b)
  return self.playing
end

function Source:setVolume(v)
  self.b.calls.setVolume = self.b.calls.setVolume + 1
  fail(self.b)
  self.volume = v
end
function Source:getVolume() return self.volume end

function Source:setPitch(p)
  self.b.calls.setPitch = self.b.calls.setPitch + 1
  fail(self.b)
  if p ~= p or p <= 0 then error("invalid pitch") end
  self.pitch = p
end
function Source:getPitch() return self.pitch end

function Source:setLooping(l)
  fail(self.b)
  self.looping = l and true or false
end
function Source:isLooping() return self.looping end

function Source:seek(sec)
  self.b.calls.seek = self.b.calls.seek + 1
  fail(self.b)
  if not self.b.seekWorks then return end
  if sec < 0 or sec > self.duration then error("seek out of range") end
  self.pos = sec
end
function Source:tell()
  self.b.calls.tell = self.b.calls.tell + 1
  fail(self.b)
  return self.pos
end
function Source:getDuration() return self.duration end

function Source:setPosition(x, y, z)
  self.b.calls.setPosition = self.b.calls.setPosition + 1
  fail(self.b)
  self.x, self.y, self.z = x, y, z
end
function Source:setRelative(r) self.relative = r and true or false end
function Source:setRolloff() end

function Null.new(opts)
  opts = opts or {}
  local b = {
    created = 0, playingCount = 0, peakPlaying = 0, clock = 0, masterVolume = 1,
    maxPlaying = opts.maxPlaying or 64, failNext = 0, failures = 0, record = opts.record or false, log = {},
    sources = {}, byPath = {}, loads = 0, seekWorks = opts.seekWorks ~= false,
    calls = { clone = 0, play = 0, stop = 0, pause = 0, isPlaying = 0, setVolume = 0, setPitch = 0, seek = 0, tell = 0,
      setPosition = 0 },
    manifest = opts.manifest, root = opts.root or "assets/audio/", dataFn = opts.data, cache = {},
  }
  local byFile
  if b.manifest then
    byFile = {}
    for _, e in pairs(b.manifest.entries) do byFile[b.root .. e.file] = e end
  end

  function b.load(path, kind)
    b.loads = b.loads + 1
    local entry = byFile and byFile[path]
    if byFile and not entry then return nil end
    local data, rate
    if b.dataFn then
      if not b.cache[path] then
        local s, r = b.dataFn(path)
        b.cache[path] = { s = s, r = r }
      end
      local c = b.cache[path]
      data, rate = c.s, c.r
    end
    local frames = entry and entry.frames or (data and #data) or 22050
    rate = rate or (entry and entry.rate) or 22050
    local s = setmetatable({
      b = b, path = path, kind = kind or "static", duration = frames / rate, data = data, rate = rate,
      volume = 1, pitch = 1, looping = false, playing = false, pos = 0, x = 0, y = 0, z = 0, relative = false,
      plays = 0, id = b.created + 1,
    }, Source)
    b.created = b.created + 1
    b.sources[#b.sources + 1] = s
    b.byPath[path] = s
    return s
  end

  function b.master(v) b.masterVolume = v end
  function b.now() return b.clock end
  function b.playing() return b.playingCount end

  -- Move the clock: advance playing sources (loops wrap, one-shots end).
  function b.advance(dt)
    b.clock = b.clock + dt
    for i = 1, #b.sources do
      local s = b.sources[i]
      if s.playing then
        s.pos = s.pos + dt * s.pitch
        if s.pos >= s.duration then
          if s.looping then
            s.pos = s.pos % s.duration
          else
            s.playing = false
            b.playingCount = b.playingCount - 1
            s.pos = 0
          end
        end
      end
    end
  end

  -- Advance and mix: returns the mono output samples (rate `rate`, default 22050) for this dt.
  function b.render(dt, rate)
    rate = rate or 22050
    b.carry = (b.carry or 0) + dt * rate
    local n = floor(b.carry)
    b.carry = b.carry - n
    local out = {}
    for i = 1, n do out[i] = 0 end
    local mv = b.masterVolume
    for i = 1, #b.sources do
      local s = b.sources[i]
      if s.playing and s.data then
        local d = s.data
        local len = #d
        local step = s.pitch * (s.rate / rate)
        local pos = s.pos * s.rate -- in samples (0-based)
        local vol = s.volume * mv
        local loop = s.looping
        local alive = true
        for k = 1, n do
          local idx = floor(pos)
          if idx >= len then
            if loop then pos = pos - len; idx = floor(pos) else alive = false; break end
          end
          local f = pos - idx
          local a = d[idx + 1]
          local c = d[(idx + 1 >= len) and (loop and 1 or len) or (idx + 2)]
          out[k] = out[k] + (a + (c - a) * f) * vol
          pos = pos + step
        end
        s.pos = pos / s.rate
        if not alive or (not loop and s.pos >= s.duration) then
          s.playing = false
          b.playingCount = b.playingCount - 1
          s.pos = 0
        elseif loop then
          s.pos = s.pos % s.duration
        end
      elseif s.playing then
        s.pos = s.pos + dt * s.pitch
        if s.pos >= s.duration then
          if s.looping then
            s.pos = s.pos % s.duration
          else
            s.playing = false
            b.playingCount = b.playingCount - 1
            s.pos = 0
          end
        end
      end
    end
    b.clock = b.clock + dt
    return out
  end

  return b
end

return Null
