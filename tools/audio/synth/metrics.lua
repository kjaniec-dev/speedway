-- Measurable properties of baked audio (used by tools/audio/content_report.lua and the content tests).
-- Pure Lua 5.1. Nothing here judges taste: it only reports peaks, levels, spectrum balance and loop seams.
local DSP = require("tools.audio.lib.dsp")
local Wav = require("tools.audio.lib.wav")

local M = {}

M.BANDS = {
  { name = "low", lo = nil, hi = 200 },
  { name = "lowmid", lo = 200, hi = 800 },
  { name = "mid", lo = 800, hi = 3000 },
  { name = "high", lo = 3000, hi = 8000 },
  { name = "air", lo = 8000, hi = nil },
}

-- Energy per band in dB relative to the whole signal (cascaded biquads, order 2; indicative only).
function M.bands(samples, rate, maxFrames)
  local src = samples
  if maxFrames and #samples > maxFrames then
    src = {}
    for i = 1, maxFrames do src[i] = samples[i] end
  end
  local total = DSP.rms(src)
  local out = {}
  for _, b in ipairs(M.BANDS) do
    local x = DSP.copy(src)
    if b.lo then DSP.filter(x, "highpass", rate, b.lo, 0.7071, nil, 2) end
    if b.hi then DSP.filter(x, "lowpass", rate, b.hi, 0.7071, nil, 2) end
    out[b.name] = DSP.db(DSP.rms(x) / math.max(total, 1e-9))
  end
  return out
end

-- Loop seam: the step across the wrap point relative to the typical sample-to-sample step of the file (about 1 for a
-- seamless noise bed, large for a click), and the level jump across the seam over a 20 ms window on each side.
function M.seam(samples, rate, first, last)
  first, last = first or 1, last or #samples
  local n = last - first + 1
  local sumD, cnt = 0, 0
  for i = first + 1, last do
    local d = samples[i] - samples[i - 1]
    sumD = sumD + d * d
    cnt = cnt + 1
  end
  local typical = math.sqrt(sumD / math.max(cnt, 1))
  local w = math.min(math.floor(rate * 0.02), math.floor(n / 4))
  local a, b = DSP.rms(samples, last - w + 1, last), DSP.rms(samples, first, first + w - 1)
  return {
    stepRatio = math.abs(samples[first] - samples[last]) / math.max(typical, 1e-9),
    levelJumpDb = DSP.db(a) - DSP.db(b),
  }
end

-- Crest factor in dB (peak / rms)
function M.crest(samples)
  return DSP.db(DSP.peak(samples)) - DSP.db(DSP.rms(samples))
end

-- samples, rate, channels of a WAV file on disk (nil when missing)
function M.readFile(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a")
  f:close()
  return Wav.decode(s)
end

return M
