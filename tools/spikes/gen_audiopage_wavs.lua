-- Generates the WAV files of the S0 audio spike game (tools/spikes/audiopage) with the shared
-- baker library tools/audio/lib/wav.lua.   luajit tools/spikes/gen_audiopage_wavs.lua
-- WAVLIB=<dir containing wav.lua> overrides the library location (defaults to tools/audio/lib).
-- Files (22050 Hz mono 16-bit):
--   loop1..loop4  0.8 s pulse trains (20, 28, 40, 56 pulses = 25, 35, 50, 70 Hz firing rate), different timbres
--   sine          0.8 s, exactly 352 cycles of 440 Hz (click/dropout detector: loop is gapless by construction)
--   shot          0.4 s decaying blip (one-shot)
--   music         30 s music-like loop (130 BPM arpeggio + bass + kick), whole number of bars
local here = arg and arg[0] and arg[0]:match("^(.*)/[^/]*$") or "."
local libdir = os.getenv("WAVLIB") or (here .. "/../audio/lib")
package.path = libdir .. "/?.lua;" .. package.path
local Wav = require("wav")
local outdir = (arg and arg[1]) or (here .. "/audiopage")

local RATE = 22050
local sin, exp, pi, floor = math.sin, math.exp, math.pi, math.floor

local seed = 12345
local function rnd() -- tiny LCG, deterministic, [-1, 1)
  seed = (seed * 1103515245 + 12345) % 2147483648
  return seed / 1073741824 - 1
end

local function pulseLoop(pulses, freq, brightness)
  local n = floor(RATE * 0.8 + 0.5)
  local out = {}
  for i = 1, n do out[i] = 0 end
  local period = n / pulses
  for p = 0, pulses - 1 do
    local start = floor(p * period)
    local amp = 0.8 + 0.2 * rnd()
    local len = floor(period * 0.9)
    local lp = 0
    for k = 0, len - 1 do
      local t = k / RATE
      local env = exp(-t * 90)
      local thump = sin(2 * pi * freq * t) * env
      lp = lp + (rnd() - lp) * brightness -- low-passed noise burst
      local v = amp * 0.55 * (thump + 0.6 * lp * exp(-t * 150))
      local idx = (start + k) % n + 1 -- wraps: the tail of the last pulse rings into the start
      out[idx] = out[idx] + v
    end
  end
  return out
end

local function sine()
  local n = floor(RATE * 0.8 + 0.5)
  local out = {}
  for i = 1, n do out[i] = 0.3 * sin(2 * pi * 440 * (i - 1) / RATE) end
  return out
end

local function blip()
  local n = floor(RATE * 0.4)
  local out = {}
  for i = 1, n do
    local t = (i - 1) / RATE
    out[i] = 0.5 * sin(2 * pi * (900 - 1200 * t) * t) * exp(-t * 9)
  end
  return out
end

local function music()
  local bpm = 130
  local beat = 60 / bpm
  local bars = 16 -- 16 * 4 * 0.4615 = 29.5 s -> pad to a whole number of bars: 65 bars would be longer
  local total = floor(bars * 4 * beat * RATE + 0.5)
  local out = {}
  for i = 1, total do out[i] = 0 end
  local scale = { 0, 3, 5, 7, 10, 12, 15, 17 } -- minor pentatonic-ish, semitones above A2
  local function hz(semi) return 110 * 2 ^ (semi / 12) end
  for step = 0, bars * 8 - 1 do -- eighth notes
    local t0 = step * beat / 2
    local note = scale[(step * 3) % #scale + 1] + ((step % 16 < 8) and 12 or 0)
    local f = hz(note + 12)
    local s0 = floor(t0 * RATE)
    local len = floor(beat / 2 * RATE * 0.9)
    for k = 0, len - 1 do
      local t = k / RATE
      local ph = (f * t) % 1
      local saw = (ph * 2 - 1) * 0.5 + 0.25 * sin(2 * pi * f * 2 * t)
      local v = 0.14 * saw * exp(-t * 7)
      local idx = s0 + k + 1
      if idx <= total then out[idx] = out[idx] + v end
    end
    if step % 2 == 0 then -- bass on the beat
      local fb = hz(scale[(floor(step / 4) % 4) * 2 % #scale + 1] - 12)
      for k = 0, len - 1 do
        local t = k / RATE
        local idx = s0 + k + 1
        if idx <= total then out[idx] = out[idx] + 0.22 * sin(2 * pi * fb * t) * exp(-t * 3) end
      end
    end
    if step % 2 == 0 then -- kick
      for k = 0, floor(0.15 * RATE) do
        local t = k / RATE
        local idx = s0 + k + 1
        if idx <= total then out[idx] = out[idx] + 0.4 * sin(2 * pi * (110 - 400 * t) * t) * exp(-t * 25) end
      end
    end
  end
  return out
end

local function write(name, samples)
  Wav.write(outdir .. "/" .. name .. ".wav", samples, RATE)
  print(("%-8s %6d samples %.3f s"):format(name, #samples, #samples / RATE))
end

write("loop1", pulseLoop(20, 70, 0.30))
write("loop2", pulseLoop(28, 90, 0.45))
write("loop3", pulseLoop(40, 120, 0.60))
write("loop4", pulseLoop(56, 160, 0.80))
write("sine", sine())
write("shot", blip())
write("music", music())
