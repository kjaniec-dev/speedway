-- The audio baker's shared library: WAV round trip, deterministic generator, filters, SHA-256.
local Wav = require("tools.audio.lib.wav")
local DSP = require("tools.audio.lib.dsp")

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("audio baker library", function()
    it("round-trips a 16-bit mono WAV within two LSB", function()
      local b = {}
      for i = 1, 1000 do b[i] = 0.7 * math.sin(i * 0.05) end
      local back, rate, ch = Wav.decode(Wav.encode(b, 22050))
      expect.eq(rate, 22050)
      expect.eq(ch, 1)
      expect.eq(#back, 1000)
      for i = 1, 1000 do expect.near(back[i], b[i], 2 / 32767, "sample " .. i) end
    end)

    it("clips out-of-range samples instead of wrapping", function()
      local back = Wav.decode(Wav.encode({ 2, -2, 0.5 }, 8000))
      expect.near(back[1], 1, 0.001)
      expect.near(back[2], -1, 0.001)
    end)

    it("the generator is deterministic per seed and stays inside (0, 1)", function()
      local a, b, c = DSP.rng(7), DSP.rng(7), DSP.rng(8)
      local diff = false
      for _ = 1, 200 do
        local x, y, z = a:next(), b:next(), c:next()
        expect.eq(x, y)
        expect.truthy(x > 0 and x < 1)
        if x ~= z then diff = true end
      end
      expect.truthy(diff, "different seeds must differ")
    end)

    it("a lowpass removes high frequencies and keeps low ones", function()
      local rate, n = 22050, 4000
      local lo, hi = {}, {}
      for i = 1, n do lo[i] = math.sin(DSP.TAU * 200 * i / rate); hi[i] = math.sin(DSP.TAU * 8000 * i / rate) end
      DSP.filter(lo, "lowpass", rate, 1000, 0.7071)
      DSP.filter(hi, "lowpass", rate, 1000, 0.7071)
      expect.gt(DSP.rms(lo, 500, n), 0.6)
      expect.lt(DSP.rms(hi, 500, n), 0.05)
    end)

    it("normalize hits the requested peak", function()
      local b = { 0.1, -0.25, 0.05 }
      DSP.normalize(b, -6)
      expect.near(DSP.peak(b), 10 ^ (-6 / 20), 1e-9)
    end)
  end)
end
