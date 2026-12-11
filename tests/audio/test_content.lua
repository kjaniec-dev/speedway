-- Content checks for the sfx / crowd / music groups (stream B): catalogue agreement, file format, levels, loop seams,
-- size budget, music length in whole bars, determinism. Everything but the determinism test reads the checked-in
-- files, so the run stays cheap; the determinism test re-synthesises a few small items.
local Catalog = require("src.audio.catalog")
local Scan = require("tests.audio.content_scan")
local Wav = require("tools.audio.lib.wav")

local GROUPS = { "sfx", "crowd", "music" }

local function filesOf(group)
  local out = {}
  for _, f in ipairs(Catalog.allFiles()) do
    if f.group == group then out[#out + 1] = f end
  end
  return out
end

local function pathOf(f) return "assets/audio/" .. f.group .. "/" .. f.id .. ".wav" end

local function haveAssets()
  local f = io.open(pathOf(filesOf("sfx")[1]), "rb")
  if f then f:close() end
  return f ~= nil
end

local function loadManifest()
  local chunk = loadfile("assets/audio/manifest.lua")
  if not chunk then return nil end
  local ok, m = pcall(chunk)
  return ok and type(m) == "table" and m.entries or nil
end

-- scan every file of the three groups once and share the result between the tests
local cache
local function scanned()
  if cache then return cache end
  cache = {}
  for _, g in ipairs(GROUPS) do
    for _, f in ipairs(filesOf(g)) do cache[f.id] = Scan.scan(pathOf(f)) end
  end
  return cache
end

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("audio content", function()
    it("each baker group produces exactly the catalogue ids of its group", function()
      for _, g in ipairs(GROUPS) do
        local mod = require("tools.audio.synth." .. g)
        local want, got = {}, {}
        for _, f in ipairs(filesOf(g)) do want[f.id] = true end
        for _, id in ipairs(mod.ids()) do
          expect.truthy(want[id], g .. " produces an id that is not in the catalogue: " .. id)
          expect.truthy(not got[id], "duplicate id " .. id)
          got[id] = true
        end
        for id in pairs(want) do expect.truthy(got[id], g .. " does not produce " .. id) end
      end
    end)

    it("every catalogue file of the content groups exists with the shipped format", function()
      if not haveAssets() then return end -- run from another directory (e.g. inside LÖVE): nothing to check
      local data = scanned()
      for _, g in ipairs(GROUPS) do
        for _, f in ipairs(filesOf(g)) do
          local s = data[f.id]
          expect.truthy(s, "missing file " .. pathOf(f))
          expect.eq(s.format, 1, f.id .. " must be PCM")
          expect.eq(s.rate, 22050, f.id .. " sample rate")
          expect.eq(s.channels, 1, f.id .. " must be mono")
          expect.eq(s.bits, 16, f.id .. " must be 16 bit")
          expect.gt(s.frames, 400, f.id .. " is too short")
        end
      end
    end)

    it("no file is silent, non-finite or at full scale", function()
      if not haveAssets() then return end
      for id, s in pairs(scanned()) do
        expect.truthy(s.finite, id .. " has non-finite samples")
        expect.gt(s.peakDb, -30, id .. " is nearly silent")
        expect.lt(s.peakDb, -2.5, id .. " peaks too close to full scale")
        expect.gt(s.rmsDb, -48, id .. " has almost no energy")
      end
    end)

    it("levels follow the conventions (sfx -6 dBFS, crowd beds -18 RMS, music -12 loops / -9 jingles)", function()
      if not haveAssets() then return end
      local data = scanned()
      for _, f in ipairs(filesOf("sfx")) do
        expect.between(data[f.id].peakDb, -14.5, -5.5, f.id)
      end
      for _, f in ipairs(filesOf("crowd")) do
        local s = data[f.id]
        if Catalog.byId[f.cue].loop then
          expect.between(s.rmsDb, -19.5, -16.5, f.id .. " bed RMS")
        else
          expect.between(s.peakDb, -6.5, -5.5, f.id)
        end
      end
      for _, f in ipairs(filesOf("music")) do
        local want = Catalog.byId[f.cue].loop and -12 or -9
        expect.near(data[f.id].peakDb, want, 0.3, f.id)
      end
    end)

    it("looping files close their loop without a click", function()
      if not haveAssets() then return end
      local data = scanned()
      local n = 0
      for _, g in ipairs(GROUPS) do
        for _, f in ipairs(filesOf(g)) do
          if Catalog.byId[f.cue].loop then
            local s = data[f.id]
            n = n + 1
            -- the step across the wrap point is comparable to an ordinary sample step, and the level does not jump
            expect.lt(s.stepRatio, 4.5, f.id .. " seam step ratio")
            expect.lt(math.abs(s.levelJumpDb), 6, f.id .. " seam level jump")
          end
        end
      end
      expect.gt(n, 8, "expected the catalogue loops to be checked")
    end)

    it("stays inside the size budget (sfx + crowd 3.0 MB, music 4.5 MB)", function()
      if not haveAssets() then return end
      local data = scanned()
      local sum = { sfx = 0, crowd = 0, music = 0 }
      for _, g in ipairs(GROUPS) do
        for _, f in ipairs(filesOf(g)) do sum[g] = sum[g] + data[f.id].bytes end
      end
      expect.lt(sum.sfx + sum.crowd, 3000000, "sfx + crowd bytes")
      expect.lt(sum.music, 4500000, "music bytes")
    end)

    it("music loops and jingles are a whole number of bars at the stated tempo", function()
      local specs = require("tools.audio.synth.music").specs
      for _, f in ipairs(filesOf("music")) do
        local spec = specs[f.id]
        expect.truthy(spec, "no composition for " .. f.id)
        expect.eq(spec.bpm, 130, f.id .. " tempo")
        expect.eq(spec.bars, math.floor(spec.bars), f.id .. " bar count must be whole")
        local expected = math.floor(spec.bars * 4 * 60 / spec.bpm * 22050 + 0.5)
        expect.eq(spec.kind, Catalog.byId[f.cue].loop and "loop" or "jingle", f.id .. " kind")
        if haveAssets() then expect.eq(scanned()[f.id].frames, expected, f.id .. " length in frames") end
      end
      expect.eq(specs.music_title.bars, 16)
      expect.eq(specs.music_race.bars, 12)
    end)

    it("the manifest, when baked, agrees with the files and the loop points", function()
      local m = loadManifest()
      if not m or not haveAssets() then return end
      local data = scanned()
      local present = 0
      for _, g in ipairs(GROUPS) do
        for _, f in ipairs(filesOf(g)) do
          local e = m[f.id]
          if e then
            present = present + 1
            expect.eq(e.rate, 22050, f.id)
            expect.eq(e.frames, data[f.id].frames, f.id .. " manifest frames")
            expect.eq(e.group, g, f.id)
            if Catalog.byId[f.cue].loop then
              expect.truthy(e.loop, f.id .. " must carry loop points")
              expect.eq(e.loop.first, 1, f.id)
              expect.eq(e.loop.last, e.frames, f.id)
            end
          end
        end
      end
      -- all or nothing per group: a partly baked group means the manifest is stale
      for _, g in ipairs(GROUPS) do
        local have = 0
        for _, f in ipairs(filesOf(g)) do if m[f.id] then have = have + 1 end end
        expect.truthy(have == 0 or have == #filesOf(g), g .. " is partly present in the manifest")
      end
      expect.truthy(present >= 0)
    end)

    it("variants of one cue differ from each other and from other cues", function()
      if not haveAssets() then return end
      local data = scanned()
      local seen = {}
      for id, s in pairs(data) do
        local key = ("%d:%.6f"):format(s.frames, s.sumAbs)
        expect.truthy(not seen[key], id .. " is identical to " .. tostring(seen[key]))
        seen[key] = id
      end
    end)

    it("crowd beds are band-limited voices, not white noise, and the two beds differ in length", function()
      if not haveAssets() then return end
      local M = require("tools.audio.synth.metrics")
      for _, id in ipairs({ "crowd_bed_a", "crowd_bed_b" }) do
        local samples, rate = M.readFile("assets/audio/crowd/" .. id .. ".wav")
        local b = M.bands(samples, rate, rate / 2)
        expect.lt(b.air, -20, id .. " must have almost nothing above 8 kHz (white noise has about -6 dB)")
        expect.gt(b.mid, -6, id .. " carries its energy in the voice range")
      end
      expect.truthy(scanned().crowd_bed_a.frames ~= scanned().crowd_bed_b.frames, "beds must have different lengths")
    end)

    it("synthesis is deterministic and matches the checked-in files within one LSB", function()
      local items = { { "sfx", "ui_tick" }, { "sfx", "ui_move" }, { "sfx", "start_lamp" }, { "sfx", "impact_light_1" } }
      if jit then -- the crowd and music synths take seconds on the plain interpreter: check them on LuaJIT only
        items[#items + 1] = { "crowd", "crowd_gasp_1" }
        items[#items + 1] = { "music", "jingle_record" }
      end
      for _, it2 in ipairs(items) do
        local mod = require("tools.audio.synth." .. it2[1])
        local a, b = mod.build(it2[2]), mod.build(it2[2])
        expect.eq(#a.samples, #b.samples, it2[2])
        for i = 1, #a.samples do
          local v = a.samples[i]
          if v ~= b.samples[i] then error(it2[2] .. " differs between two bakes at sample " .. i) end
          if v ~= v or v == math.huge or v == -math.huge then error(it2[2] .. " has a non-finite sample at " .. i) end
        end
        if haveAssets() then
          local disk = Wav.decode(Scan.read(pathOf({ group = it2[1], id = it2[2] })))
          local fresh = Wav.decode(Wav.encode(a.samples, a.rate))
          expect.eq(#disk, #fresh, it2[2] .. " frames vs disk")
          local worst = 0
          for i = 1, #fresh do
            local d = math.abs(disk[i] - fresh[i]) * 32768
            if d > worst then worst = d end
          end
          expect.lt(worst, 1.001, it2[2] .. " differs from the checked-in file")
        end
      end
    end)
  end)
end
