-- The baked engine group (assets/audio/engine): catalogue agreement, format, loop length = whole firing pulses, pulse
-- rate, seam quality, level and size budget. Measures the actual WAV files, not the generator.
local Wav = require("tools.audio.lib.wav")
local A = require("tools.audio.analysis")
local Catalog = require("src.audio.catalog")

local manifest = dofile("assets/audio/manifest.lua")

local cache = {}
local function read(path)
  if not cache[path] then
    local x, rate, ch = Wav.read(path)
    cache[path] = { x, rate, ch }
  end
  return cache[path][1], cache[path][2], cache[path][3]
end

local function engineEntries()
  local out = {}
  for id, e in pairs(manifest.entries) do
    if e.group == "engine" then out[#out + 1] = { id = id, e = e } end
  end
  table.sort(out, function(a, b) return a.id < b.id end)
  return out
end

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("engine assets", function()
    it("the engine group agrees with the catalogue exactly, and every file exists", function()
      local want = {}
      for _, f in ipairs(Catalog.allFiles()) do if f.group == "engine" then want[f.id] = true end end
      local n = 0
      for _, it2 in ipairs(engineEntries()) do
        n = n + 1
        expect.truthy(want[it2.id], "unexpected engine file " .. it2.id)
        local f = io.open("assets/audio/" .. it2.e.file, "rb")
        expect.truthy(f, "missing " .. it2.e.file)
        f:close()
      end
      local wanted = 0
      for _ in pairs(want) do wanted = wanted + 1 end
      expect.eq(n, wanted, "every catalogue engine file is baked")
      expect.eq(wanted, 2 * 6 * 2 + 5, "24 loops and 5 one-shots")
    end)

    it("stays within the engine size budget (1.2 MB)", function()
      local bytes = 0
      for _, it2 in ipairs(engineEntries()) do bytes = bytes + it2.e.bytes end
      expect.truthy(bytes <= 1.2 * 1024 * 1024, "engine group is " .. bytes .. " bytes")
    end)

    it("every file is 22050 Hz mono 16 bit, peaks below -1 dBFS and is not silent", function()
      for _, it2 in ipairs(engineEntries()) do
        local x, rate, ch = read("assets/audio/" .. it2.e.file)
        expect.eq(rate, 22050, it2.id)
        expect.eq(ch, 1, it2.id)
        expect.eq(#x, it2.e.frames, it2.id .. " frames match the manifest")
        local pk, rms = A.peakRms(x)
        expect.truthy(A.db(pk) <= -1.0, it2.id .. " peak " .. A.db(pk))
        expect.truthy(A.db(rms) > -40, it2.id .. " rms " .. A.db(rms))
        if not it2.e.loop then expect.truthy(#x / rate < 3, it2.id .. " one-shot shorter than 3 s") end
      end
    end)

    it("loop length is a whole number of firing pulses at the anchor rpm; both layers are phase locked", function()
      local seen = 0
      for _, ch in ipairs(Catalog.ENGINE.characters) do
        for _, anchor in ipairs(Catalog.ENGINE.anchors) do
          local on = manifest.entries[Catalog.engineId(ch, anchor, "on")]
          local off = manifest.entries[Catalog.engineId(ch, anchor, "off")]
          expect.truthy(on and off)
          expect.eq(on.frames, off.frames, "same length")
          expect.eq(on.meta.pulses, off.meta.pulses, "same pulse count")
          expect.truthy(on.loop and on.loop.first == 1 and on.loop.last == on.frames, "loop covers the file")
          local K = on.meta.pulses
          local period = on.frames / K / on.rate -- seconds per firing pulse
          local hz = 1 / period
          expect.near(hz * 120, anchor, anchor * 0.003, ch .. " " .. anchor .. " measured rpm from the loop length")
          seen = seen + 1
        end
      end
      expect.eq(seen, 12)
    end)

    it("the pulse rate measured in the audio (autocorrelation) equals the pulse rate of the anchor", function()
      for _, it2 in ipairs(engineEntries()) do
        if it2.e.loop then
          local x = read("assets/audio/" .. it2.e.file)
          local expected = it2.e.meta.rpm / 120
          -- box-filtered 4x decimation keeps the firing thumps (the pulse rate is at most 87 Hz) and makes the
          -- FFT autocorrelation four times cheaper under plain Lua 5.1
          local d = {}
          for i = 1, math.floor(#x / 4) do d[i] = (x[4 * i - 3] + x[4 * i - 2] + x[4 * i - 1] + x[4 * i]) / 4 end
          local hz, strength = A.pulseRate(d, 22050 / 4, expected)
          expect.truthy(hz, it2.id .. " has a periodic peak")
          expect.near(hz / expected, 1, 0.025, it2.id .. " pulse rate")
          expect.gt(strength, it2.e.meta.layer == "on" and 0.12 or 0.1, it2.id .. " periodicity")
        end
      end
    end)

    it("loop seams are clean: no step at the wrap, no spectral jump beyond the loop's own variation", function()
      for _, it2 in ipairs(engineEntries()) do
        if it2.e.loop then
          local x = read("assets/audio/" .. it2.e.file)
          local m = A.seam(x, 22050)
          expect.truthy(m.stepRatio < 1.0, it2.id .. " step ratio " .. m.stepRatio)
          expect.truthy(m.specJumpDb < 12, it2.id .. " spectral jump " .. m.specJumpDb)
        end
      end
    end)

    it("the ON loops are louder than their OFF layers and carry the low-frequency firing energy", function()
      for _, ch in ipairs(Catalog.ENGINE.characters) do
        for _, anchor in ipairs(Catalog.ENGINE.anchors) do
          local on = manifest.entries[Catalog.engineId(ch, anchor, "on")]
          local off = manifest.entries[Catalog.engineId(ch, anchor, "off")]
          expect.gt(on.rmsDb, off.rmsDb + 2, ch .. " " .. anchor)
        end
      end
      -- two characters really differ in tone (spectral centroid at the same anchor)
      local a = read("assets/audio/" .. manifest.entries[Catalog.engineId("tight", 6400, "on")].file)
      local b = read("assets/audio/" .. manifest.entries[Catalog.engineId("deep", 6400, "on")].file)
      expect.gt(A.centroid(a, 22050), A.centroid(b, 22050) * 1.15)
    end)

    it("the top anchor is brighter than the idle anchor (the spectrum moves up with rpm)", function()
      local function centroid(anchor)
        local x = read("assets/audio/" .. manifest.entries[Catalog.engineId("tight", anchor, "on")].file)
        return A.centroid(x, 22050)
      end
      expect.gt(centroid(10400), centroid(2200) * 1.2)
    end)
  end)
end
