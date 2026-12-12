-- Small offline DSP toolkit for the audio baker. Pure Lua 5.1, deterministic: the only randomness is
-- the seeded generator below (Park-Miller, exact in doubles), so a bake is reproducible. Buffers are
-- plain arrays of floats; functions that end in `_` or are documented as in-place modify the buffer.
local DSP = {}

local sin, cos, pi, exp, abs, sqrt, floor, log10 = math.sin, math.cos, math.pi, math.exp, math.abs, math.sqrt,
  math.floor, math.log10 or function(x) return math.log(x) / math.log(10) end

DSP.TAU = 2 * pi

-- Seeded generator --------------------------------------------------------------------------------
local Rng = {}
Rng.__index = Rng

function DSP.rng(seed)
  local s = floor(abs(seed or 1)) % 2147483646 + 1
  local r = setmetatable({ s = s }, Rng)
  for _ = 1, 4 do r:next() end
  return r
end
function Rng:next() -- uniform in (0, 1)
  self.s = (self.s * 16807) % 2147483647
  return self.s / 2147483647
end
function Rng:noise() return self:next() * 2 - 1 end -- white, (-1, 1)
function Rng:range(a, b) return a + (b - a) * self:next() end
function Rng:int(a, b) return a + floor(self:next() * (b - a + 1)) end
function Rng:pick(list) return list[self:int(1, #list)] end

-- Buffers -----------------------------------------------------------------------------------------
function DSP.new(n)
  local b = {}
  for i = 1, n do b[i] = 0 end
  return b
end
function DSP.seconds(sec, rate) return floor(sec * rate + 0.5) end

function DSP.copy(b)
  local o = {}
  for i = 1, #b do o[i] = b[i] end
  return o
end

-- dst[offset + i] += src[i] * gain (offset in samples, 0-based; grows dst if needed when grow is true)
function DSP.add(dst, src, offset, gain, grow)
  offset, gain = offset or 0, gain or 1
  local n = #src
  if grow then for i = #dst + 1, offset + n do dst[i] = 0 end end
  for i = 1, n do
    local j = offset + i
    if j >= 1 and j <= #dst then dst[j] = dst[j] + src[i] * gain end
  end
  return dst
end

function DSP.scale(b, g)
  for i = 1, #b do b[i] = b[i] * g end
  return b
end

function DSP.peak(b)
  local p = 0
  for i = 1, #b do local a = abs(b[i]); if a > p then p = a end end
  return p
end
function DSP.rms(b, from, to)
  from, to = from or 1, to or #b
  local s, n = 0, 0
  for i = from, to do s = s + b[i] * b[i]; n = n + 1 end
  return n > 0 and sqrt(s / n) or 0
end
function DSP.db(x) return x > 1e-9 and 20 * log10(x) or -180 end
function DSP.fromDb(d) return 10 ^ (d / 20) end

-- scale so that the peak is `peakDb` dBFS (default -1)
function DSP.normalize(b, peakDb)
  local p = DSP.peak(b)
  if p > 1e-9 then DSP.scale(b, DSP.fromDb(peakDb or -1) / p) end
  return b
end

function DSP.fade(b, inN, outN)
  local n = #b
  for i = 1, math.min(inN or 0, n) do b[i] = b[i] * (i - 1) / inN end
  for i = 1, math.min(outN or 0, n) do b[n - i + 1] = b[n - i + 1] * (i - 1) / outN end
  return b
end

-- Filters -----------------------------------------------------------------------------------------
-- RBJ biquad. kind: lowpass highpass bandpass notch peak lowshelf highshelf. gainDb for peak/shelves.
function DSP.biquad(kind, rate, f, q, gainDb)
  f = math.min(f, rate * 0.49)
  local w0 = DSP.TAU * f / rate
  local cw, sw = cos(w0), sin(w0)
  local alpha = sw / (2 * (q or 0.7071))
  local A = 10 ^ ((gainDb or 0) / 40)
  local b0, b1, b2, a0, a1, a2
  if kind == "lowpass" then
    b0, b1, b2 = (1 - cw) / 2, 1 - cw, (1 - cw) / 2
    a0, a1, a2 = 1 + alpha, -2 * cw, 1 - alpha
  elseif kind == "highpass" then
    b0, b1, b2 = (1 + cw) / 2, -(1 + cw), (1 + cw) / 2
    a0, a1, a2 = 1 + alpha, -2 * cw, 1 - alpha
  elseif kind == "bandpass" then
    b0, b1, b2 = alpha, 0, -alpha
    a0, a1, a2 = 1 + alpha, -2 * cw, 1 - alpha
  elseif kind == "notch" then
    b0, b1, b2 = 1, -2 * cw, 1
    a0, a1, a2 = 1 + alpha, -2 * cw, 1 - alpha
  elseif kind == "peak" then
    b0, b1, b2 = 1 + alpha * A, -2 * cw, 1 - alpha * A
    a0, a1, a2 = 1 + alpha / A, -2 * cw, 1 - alpha / A
  elseif kind == "lowshelf" then
    local sa = 2 * sqrt(A) * alpha
    b0 = A * ((A + 1) - (A - 1) * cw + sa)
    b1 = 2 * A * ((A - 1) - (A + 1) * cw)
    b2 = A * ((A + 1) - (A - 1) * cw - sa)
    a0, a1, a2 = (A + 1) + (A - 1) * cw + sa, -2 * ((A - 1) + (A + 1) * cw), (A + 1) + (A - 1) * cw - sa
  elseif kind == "highshelf" then
    local sa = 2 * sqrt(A) * alpha
    b0 = A * ((A + 1) + (A - 1) * cw + sa)
    b1 = -2 * A * ((A - 1) + (A + 1) * cw)
    b2 = A * ((A + 1) + (A - 1) * cw - sa)
    a0, a1, a2 = (A + 1) - (A - 1) * cw + sa, 2 * ((A - 1) - (A + 1) * cw), (A + 1) - (A - 1) * cw - sa
  else
    error("unknown filter " .. tostring(kind))
  end
  local flt = { b0 = b0 / a0, b1 = b1 / a0, b2 = b2 / a0, a1 = a1 / a0, a2 = a2 / a0, x1 = 0, x2 = 0, y1 = 0, y2 = 0 }
  function flt.process(x)
    local y = flt.b0 * x + flt.b1 * flt.x1 + flt.b2 * flt.x2 - flt.a1 * flt.y1 - flt.a2 * flt.y2
    flt.x2, flt.x1, flt.y2, flt.y1 = flt.x1, x, flt.y1, y
    return y
  end
  return flt
end

-- filter a whole buffer in place (cascade `order` times for steeper slopes)
function DSP.filter(b, kind, rate, f, q, gainDb, order)
  for _ = 1, order or 1 do
    local flt = DSP.biquad(kind, rate, f, q, gainDb)
    local p = flt.process
    for i = 1, #b do b[i] = p(b[i]) end
  end
  return b
end

function DSP.onepoleLow(b, rate, f)
  local a = 1 - exp(-DSP.TAU * f / rate)
  local y = 0
  for i = 1, #b do y = y + a * (b[i] - y); b[i] = y end
  return b
end

-- Non-linear stages -------------------------------------------------------------------------------
function DSP.softclip(b, drive)
  drive = drive or 1
  local norm = math.tanh and math.tanh(drive) or ((exp(2 * drive) - 1) / (exp(2 * drive) + 1))
  for i = 1, #b do
    local x = b[i] * drive
    local e = exp(2 * x)
    b[i] = ((e - 1) / (e + 1)) / norm
  end
  return b
end
-- asymmetric saturation (even harmonics, "pipe" character)
function DSP.asym(b, drive, bias)
  bias = bias or 0.2
  for i = 1, #b do
    local x = b[i] * drive + bias
    local e = exp(2 * x)
    b[i] = (e - 1) / (e + 1) - (exp(2 * bias) - 1) / (exp(2 * bias) + 1)
  end
  return b
end

-- feedback comb (ringing resonator): y[n] = x[n] + fb * y[n - d]
function DSP.comb(b, delay, fb, mix)
  mix = mix or 1
  local out = {}
  for i = 1, #b do
    local fbv = (i > delay) and out[i - delay] or 0
    out[i] = b[i] + fb * fbv
  end
  if mix < 1 then for i = 1, #b do out[i] = b[i] * (1 - mix) + out[i] * mix end end
  return out
end

-- simple feedback delay (echo) with a lowpassed feedback path
function DSP.echo(b, delay, fb, mix, damp)
  local out, lp = {}, 0
  for i = 1, #b do
    local d = (i > delay) and out[i - delay] or 0
    lp = lp + (damp or 0.5) * (d - lp)
    out[i] = b[i] + fb * lp
  end
  for i = 1, #b do out[i] = b[i] * (1 - mix) + out[i] * mix end
  return out
end

-- Resampling --------------------------------------------------------------------------------------
-- linear-interpolated read of b at fractional 1-based position pos, wrapping when loop is true
function DSP.at(b, pos, loop)
  local n = #b
  local i = floor(pos)
  local f = pos - i
  local i0, i1 = i, i + 1
  if loop then
    i0 = (i0 - 1) % n + 1
    i1 = (i1 - 1) % n + 1
  else
    if i0 < 1 or i0 > n then return 0 end
    if i1 > n then i1 = n end
  end
  return b[i0] * (1 - f) + b[i1] * f
end

-- Resample by ratio (output length = floor(#b / ratio)); lowpasses first when decimating.
function DSP.resample(b, ratio, rate)
  local src = b
  if ratio > 1 and rate then
    src = DSP.copy(b)
    DSP.filter(src, "lowpass", rate, rate / ratio * 0.45, 0.7071, nil, 2)
  end
  local n = floor(#src / ratio)
  local out = {}
  for i = 1, n do out[i] = DSP.at(src, 1 + (i - 1) * ratio, false) end
  return out
end

-- Oscillators (phase in cycles) -------------------------------------------------------------------
function DSP.sine(phase) return sin(DSP.TAU * phase) end
function DSP.saw(phase) return 2 * (phase - floor(phase + 0.5)) end
function DSP.pulse(phase, width) return (phase - floor(phase)) < (width or 0.5) and 1 or -1 end
function DSP.tri(phase) return 4 * abs(phase - floor(phase + 0.75) + 0.25) - 1 end

-- Crossfade the tail of a loop into its head so that a rendered buffer loops without a click: the
-- last `n` samples are blended toward the samples that would follow them (the first `n`), and the
-- buffer is shortened by nothing. Use when a source is not already periodic.
function DSP.loopify(b, n)
  local len = #b
  n = math.min(n, floor(len / 2))
  for i = 1, n do
    local t = i / n
    local j = len - n + i
    b[j] = b[j] * (1 - t) + b[i] * t
  end
  return b
end

return DSP
