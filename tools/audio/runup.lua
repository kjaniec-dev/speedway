-- Offline engine run-up render: plays a REAL heat (the real Session, simulation and AI steering) through the SAME
-- runtime audio code the game uses (src/audio/*: observe, engine model, engine voices, mix, voices) on the recording
-- null backend with real sample data, and writes what that would sound like to a mono 22.05 kHz WAV, plus a level report.
--
--   luajit tools/audio/runup.lua solo  [out.wav]   one bike (slot 1) driven by a script: idle, blips, revving on the
--                                                  clutch, launch, acceleration, throttle lifts and overrun, a crash
--                                                  and the restart (the other three engines are muted)
--   luajit tools/audio/runup.lua heat  [out.wav]   a real 4-bike heat start, AI riders, all engines
--   options: --png file.png (spectrogram)  --seed n  --seconds n  --normalise (scale the written file to peak -1 dBFS;
--            the report above it always describes the level the game itself would output)
--
-- It uses only the engine group (the sfx/crowd/music groups are baked by another stream): effect cues of a heat that
-- have no file are skipped by the loader and counted as missing.
package.path = "./?.lua;./?/init.lua;" .. package.path
local Wav = require("tools.audio.lib.wav")
local A = require("tools.audio.analysis")
local Scenario = require("tools.audio.scenario")
local Audio = require("src.audio")
local Null = require("src.audio.backend_null")

local mode = arg[1] or "solo"
local out = arg[2] or ("/tmp/engine_" .. mode .. ".wav")
local pngPath, seed, seconds, normalise
do
  local i = 3
  while arg[i] do
    if arg[i] == "--png" then pngPath = arg[i + 1]; i = i + 1
    elseif arg[i] == "--seed" then seed = tonumber(arg[i + 1]); i = i + 1
    elseif arg[i] == "--seconds" then seconds = tonumber(arg[i + 1]); i = i + 1
    elseif arg[i] == "--normalise" then normalise = true end
    i = i + 1
  end
end
seed = seed or 3

local manifest = dofile("assets/audio/manifest.lua")
local cache = {}
local backend = Null.new{
  manifest = manifest,
  data = function(path)
    if not cache[path] then
      local s, r = Wav.read(path)
      cache[path] = { s, r }
    end
    return cache[path][1], cache[path][2]
  end,
}
local audio = Audio.new{ backend = backend, manifest = manifest, config = { max_sources = 32 }, seed = 11,
  settings = { master = 10, engines = 10, effects = 10, crowd = 10, music = 10 } }

local sc = Scenario.new(mode, seed)
local s = sc.session
local humans = sc.humans

local dt = 1 / 60
local frames = math.floor((seconds or sc.seconds) * 60)
local samples = {}
local maxPk = 0
local track = {} -- per frame: expected pulse rate of bike 1 (model rpm x detune / 120) and the frame's first sample index
for frame = 1, frames do
  local evs = {}
  for _ = 1, 2 do
    local e = sc:step()
    if e then for _, x in ipairs(e) do evs[#evs + 1] = x end end
  end
  audio:update(dt, { mode = "race", session = s, events = evs, humans = humans, silentSlots = sc.silentSlots })
  local chunk = backend.render(dt)
  do
    local r1 = audio.riders[1]
    track[frame] = { hz = r1.model.rpm * Audio.RIDERS[1].detune * r1.model.pitchMul / 120, at = #samples + 1, n = #chunk, alive = r1.model.alive }
  end
  for i = 1, #chunk do
    local v = chunk[i]
    samples[#samples + 1] = v
    if math.abs(v) > maxPk then maxPk = math.abs(v) end
  end
  if s.state ~= "heat" then break end
end

local pk, rms = A.peakRms(samples)
print(string.format("%s: %.1f s, peak %.1f dBFS, rms %.1f dBFS, peak sources %d, backend sources created %d, errors %d", mode,
  #samples / 22050, A.db(pk), A.db(rms), audio:stats().peakSources, backend.created, audio:stats().errors + audio:stats().frameErrors))
local rw = A.rmsWindows(samples, 22050, 1.0)
local cells = {}
for i, v in ipairs(rw) do cells[i] = string.format("%.0f", v) end
print("rms dBFS per second: " .. table.concat(cells, " "))
-- pitch of the loudest component per second is shown by the spectrogram; here: per-second spectral centroid
local cen = {}
for sec = 0, math.floor(#samples / 22050) - 1 do
  local seg = {}
  for i = 1, 2048 do seg[i] = samples[sec * 22050 + i] or 0 end
  cen[#cen + 1] = string.format("%.0f", A.centroid(seg, 22050))
end
print("spectral centroid Hz per second: " .. table.concat(cen, " "))
-- pitch tracking proof: in windows where the wanted pulse rate is steady, the autocorrelation of the rendered output
-- must peak at that rate (the whole chain: model, anchor choice, pitch, backend mixing)
if mode == "solo" then
  local errs, n = {}, 0
  local win = 24 -- frames (0.4 s)
  for f0 = 1, #track - win, 12 do
    local lo, hi = math.huge, 0
    local alive = true
    for f = f0, f0 + win - 1 do
      lo, hi = math.min(lo, track[f].hz), math.max(hi, track[f].hz)
      alive = alive and track[f].alive
    end
    if alive and hi / lo < 1.02 and track[f0].hz > 22 then
      local seg = {}
      for i = track[f0].at, track[f0 + win - 1].at + track[f0 + win - 1].n - 1 do seg[#seg + 1] = samples[i] end
      local hz, strength = A.pulseRate(seg, 22050, track[f0].hz)
      if hz and strength > 0.15 then
        n = n + 1
        errs[#errs + 1] = math.abs(hz / ((lo + hi) / 2) - 1)
      end
    end
  end
  table.sort(errs)
  if n > 0 then
    print(string.format("pitch tracking: %d steady windows, median |error| %.2f %%, 90th percentile %.2f %%", n, errs[math.ceil(n / 2)] * 100,
      errs[math.max(1, math.floor(n * 0.9))] * 100))
  end
end
if maxPk > 0.999 then print("WARNING: clipping in the offline mix") end
if normalise and pk > 0 then
  local k = 10 ^ (-1 / 20) / pk
  for i = 1, #samples do samples[i] = samples[i] * k end
  print(string.format("written file normalised by %+.1f dB to peak -1 dBFS", 20 * math.log(k) / math.log(10)))
end
Wav.write(out, samples, 22050)
print("wrote " .. out .. " (" .. math.floor(#samples * 2 / 1024) .. " KB)")
if pngPath then
  local w, h, px = A.spectrogram(samples, 22050, { fft = 1024, hop = 256, height = 200, range = 70 })
  A.writePng(pngPath, w, h, px)
  print("spectrogram " .. pngPath .. " " .. w .. "x" .. h)
end
