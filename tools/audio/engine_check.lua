-- Engine loop quality report: prove what a sandbox can prove about the baked engine loops (no ears needed for
-- these): pulse rate by autocorrelation, loop-seam metrics, peak/RMS, spectral balance per band, spectral
-- centroid, ON/OFF phase lock, size. Run from the repo root with LuaJIT:
--
--   luajit tools/audio/engine_check.lua                 report on the checked-in files (assets/audio/engine)
--   luajit tools/audio/engine_check.lua --fresh         bake in memory and report (does not touch assets/)
--   luajit tools/audio/engine_check.lua --png DIR       also write spectrogram PNGs (one per loop) into DIR
--   luajit tools/audio/engine_check.lua --only tight_6400   restrict to ids containing the text
package.path = "./?.lua;" .. package.path
local Wav = require("tools.audio.lib.wav")
local DSP = require("tools.audio.lib.dsp")
local A = require("tools.audio.analysis")
local Catalog = require("src.audio.catalog")

local fresh, pngDir, only = false, nil, nil
do
  local i = 1
  while arg[i] do
    if arg[i] == "--fresh" then fresh = true
    elseif arg[i] == "--png" then pngDir = arg[i + 1]; i = i + 1
    elseif arg[i] == "--only" then only = arg[i + 1]; i = i + 1 end
    i = i + 1
  end
end

local items = {}
if fresh then
  local t0 = os.clock()
  local list = require("tools.audio.synth.engine")({ DSP = DSP, rate = 22050 })
  io.write(string.format("baked %d items in memory in %.1f s\n", #list, os.clock() - t0))
  for _, it in ipairs(list) do items[it.id] = it end
else
  local manifest = dofile("assets/audio/manifest.lua")
  for id, e in pairs(manifest.entries) do
    if e.group == "engine" then
      local f = assert(io.open("assets/audio/" .. e.file, "rb"))
      local s, rate = Wav.decode(f:read("*a"))
      f:close()
      items[id] = { id = id, samples = s, rate = rate, loop = e.loop, meta = e.meta }
    end
  end
end

local function fmt(x, w) return string.format("%" .. (w or 6) .. ".1f", x) end

print("\nloop family: id, frames, pulses, expected Hz, measured Hz (err %), acf peak / half-period peak, seam step ratio / spectral jump dB, peak dBFS, rms dBFS, centroid Hz")
local totalBytes = 0
for _, ch in ipairs(Catalog.ENGINE.characters) do
  for _, anchor in ipairs(Catalog.ENGINE.anchors) do
    for _, layer in ipairs(Catalog.ENGINE.layers) do
      local id = Catalog.engineId(ch, anchor, layer)
      local it = items[id]
      if it and (not only or id:find(only, 1, true)) then
        local x = it.samples
        local K = it.meta and it.meta.pulses
        local exp = K * it.rate / #x
        local hz, strength, half = A.pulseRate(x, it.rate, exp)
        local seam = A.seam(x, it.rate)
        local pk, rms = A.peakRms(x)
        print(string.format("%-26s %6d K=%2d  %6.2f Hz  meas %6.2f (%+.2f%%)  acf %.2f/%.2f  seam %.2f/%.1fdB  pk %s rms %s  cen %5.0f",
          id, #x, K, exp, hz or 0, hz and (hz / exp - 1) * 100 or 0, strength or 0, half or 0, seam.stepRatio, seam.specJumpDb,
          fmt(A.db(pk)), fmt(A.db(rms)), A.centroid(x, it.rate)))
        totalBytes = totalBytes + #x * 2
      end
    end
  end
end

print("\nband energy (dB re total) per band: " .. table.concat((function()
  local t = {}
  for b = 1, #A.BAND_EDGES - 1 do t[b] = A.BAND_EDGES[b] .. "-" .. A.BAND_EDGES[b + 1] end
  return t
end)(), " | "))
for _, ch in ipairs(Catalog.ENGINE.characters) do
  for _, anchor in ipairs(Catalog.ENGINE.anchors) do
    for _, layer in ipairs(Catalog.ENGINE.layers) do
      local id = Catalog.engineId(ch, anchor, layer)
      local it = items[id]
      if it and (not only or id:find(only, 1, true)) then
        local db = A.bands(it.samples, it.rate)
        local cells = {}
        for b = 1, #db do cells[b] = fmt(db[b], 6) end
        print(string.format("%-26s %s", id, table.concat(cells, " ")))
      end
    end
  end
end

print("\none-shots")
for _, cue in ipairs({ "launch_bark_1", "launch_bark_2", "stall", "restart_bark", "limiter_stutter" }) do
  local it = items[cue]
  if it then
    local pk, rms = A.peakRms(it.samples)
    print(string.format("%-18s %6d frames (%.2f s)  pk %s rms %s  cen %5.0f", cue, #it.samples, #it.samples / it.rate,
      fmt(A.db(pk)), fmt(A.db(rms)), A.centroid(it.samples, it.rate)))
    totalBytes = totalBytes + #it.samples * 2
  end
end
print(string.format("\ntotal engine PCM: %.3f MB (budget 1.2 MB)", totalBytes / 1048576))

if pngDir then
  os.execute("mkdir -p " .. pngDir)
  for id, it in pairs(items) do
    if (not only or id:find(only, 1, true)) then
      -- three loop repetitions so the seam is visible in the middle
      local x = {}
      local reps = #it.samples < 4000 and 1 or 3
      for _ = 1, reps do for i = 1, #it.samples do x[#x + 1] = it.samples[i] end end
      local w, h, px = A.spectrogram(x, it.rate, { fft = 512, hop = 128, height = 140 })
      A.writePng(pngDir .. "/" .. id .. ".png", w, h, px)
    end
  end
  print("spectrograms written to " .. pngDir)
end
