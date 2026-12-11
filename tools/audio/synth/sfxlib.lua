-- Shared building blocks for the sfx and crowd generators (stream B). Pure Lua 5.1, deterministic: every random
-- number comes from DSP.rng seeded from the item id, so a bake is reproducible. All buffers are plain float arrays
-- at L.RATE (22050 Hz mono).
local DSP = require("tools.audio.lib.dsp")

local L = { RATE = 22050 }
local R = L.RATE
local sin, cos, exp, floor, pi, tan = math.sin, math.cos, math.exp, math.floor, math.pi, math.tan
local TAU = 2 * pi

-- Seeds -------------------------------------------------------------------------------------------------------
function L.hash(str) -- djb2 folded to 31 bits, stable across platforms
  local h = 5381
  for i = 1, #str do h = (h * 33 + str:byte(i)) % 2147483647 end
  return h
end
function L.rngFor(id, salt) return DSP.rng(L.hash(id) + (salt or 0)) end

-- Buffers -----------------------------------------------------------------------------------------------------
function L.len(sec) return floor(sec * R + 0.5) end
function L.buf(sec) return DSP.new(L.len(sec)) end

-- render fn(t, i) -> sample for sec seconds
function L.gen(sec, fn)
  local n, out = L.len(sec), {}
  for i = 1, n do out[i] = fn((i - 1) / R, i) end
  return out
end

-- dst += src * gain starting t0 seconds in; grows dst when src runs past the end
function L.mix(dst, src, t0, gain)
  DSP.add(dst, src, floor((t0 or 0) * R + 0.5), gain or 1, true)
  return dst
end

function L.noise(rng, sec)
  local n, out = L.len(sec), {}
  for i = 1, n do out[i] = rng:noise() end
  return out
end

function L.mulEnv(b, fn)
  for i = 1, #b do b[i] = b[i] * fn((i - 1) / R) end
  return b
end

-- Envelopes (t in seconds) ------------------------------------------------------------------------------------
function L.ad(t, a, tau) -- linear attack, exponential decay
  if t < a then return t / a end
  return exp(-(t - a) / tau)
end
function L.ahr(t, a, hold, rel) -- linear attack, hold, linear release (all seconds)
  if t < a then return t / a end
  if t < a + hold then return 1 end
  local r = (t - a - hold) / rel
  return r < 1 and (1 - r) or 0
end

-- Oscillators -------------------------------------------------------------------------------------------------
-- Band-limited additive voice. freq: number or fn(t). partials: { {ratio, amp}, ... }, harmonics above ~10 kHz are
-- skipped, so a "saw" or "square" never aliases. env: fn(t). vib: nil or { rate, depth (fraction), delay }.
function L.tone(dur, freq, partials, env, vib)
  local n, out, ph = L.len(dur), {}, 0
  local fnum = type(freq) == "number"
  for i = 1, n do
    local t = (i - 1) / R
    local f = fnum and freq or freq(t)
    if vib and t > (vib.delay or 0) then f = f * (1 + vib.depth * sin(TAU * vib.rate * t)) end
    ph = ph + f / R
    local s = 0
    for k = 1, #partials do
      local p = partials[k]
      if f * p[1] < 10000 then s = s + p[2] * sin(TAU * p[1] * ph) end
    end
    out[i] = s * env(t)
  end
  return out
end

L.SAW = {}
for k = 1, 24 do L.SAW[k] = { k, 1 / k } end
L.SQUARE = {}
for k = 1, 23, 2 do L.SQUARE[#L.SQUARE + 1] = { k, 1 / k } end
L.TRI = {}
for k = 1, 15, 2 do L.TRI[#L.TRI + 1] = { k, ((k - 1) / 2 % 2 == 0 and 1 or -1) / (k * k) } end
L.SINE = { { 1, 1 } }

-- sine with an exponential pitch drop (kick / thump / body hit): f(t) = f1 + (f0 - f1) exp(-t / tauF)
function L.thump(dur, f0, f1, tauF, tauA, drive)
  local n, out, ph = L.len(dur), {}, 0
  for i = 1, n do
    local t = (i - 1) / R
    ph = ph + (f1 + (f0 - f1) * exp(-t / tauF)) / R
    local v = sin(TAU * ph) * L.ad(t, 0.0015, tauA)
    if drive then
      local e = exp(2 * v * drive)
      v = (e - 1) / (e + 1)
    end
    out[i] = v
  end
  return out
end

-- Filters -----------------------------------------------------------------------------------------------------
-- TPT state-variable filter with a time-varying cutoff (stable at any cutoff). mode: "low" | "band" | "high".
-- fFn: number or fn(t) -> Hz. Q: number or fn(t). Band output has unity gain at the centre.
function L.svf(b, fFn, Q, mode)
  local out, ic1, ic2 = {}, 0, 0
  local fnum, qnum = type(fFn) == "number", type(Q) == "number"
  local gc, kc, a1, a2, a3 = -1, -1, 0, 0, 0
  for i = 1, #b do
    local t = (i - 1) / R
    if (i - 1) % 8 == 0 or i == 1 then
      local f = fnum and fFn or fFn(t)
      if f > R * 0.45 then f = R * 0.45 elseif f < 10 then f = 10 end
      local q = qnum and Q or Q(t)
      local g, k = tan(pi * f / R), 1 / q
      if g ~= gc or k ~= kc then
        gc, kc = g, k
        a1 = 1 / (1 + g * (g + k))
        a2 = g * a1
        a3 = g * a2
      end
    end
    local v3 = b[i] - ic2
    local v1 = a1 * ic1 + a2 * v3
    local v2 = ic2 + a2 * ic1 + a3 * v3
    ic1 = 2 * v1 - ic1
    ic2 = 2 * v2 - ic2
    if mode == "low" then out[i] = v2
    elseif mode == "band" then out[i] = v1
    else out[i] = b[i] - kc * v1 - v2 end
  end
  return out
end

function L.bp(b, f, q, order) -- constant-gain biquad bandpass (in place), order = cascade count
  return DSP.filter(b, "bandpass", R, f, q or 1, nil, order or 1)
end
function L.lp(b, f, order) return DSP.filter(b, "lowpass", R, f, 0.7071, nil, order or 1) end
function L.hp(b, f, order) return DSP.filter(b, "highpass", R, f, 0.7071, nil, order or 1) end

-- Short, shaped noise burst: white noise * exp(-t / tau), band-limited to [lo, hi] (either may be nil).
function L.burst(rng, dur, tau, lo, hi, attack)
  local b = L.noise(rng, dur)
  if hi then L.lp(b, hi, 2) end
  if lo then L.hp(b, lo, 2) end
  return L.mulEnv(b, function(t) return L.ad(t, attack or 0.0005, tau) end)
end

-- Modal (struck metal / wood) synthesis: modes = { {freq, amp, tau}, ... } added into dst at t0 seconds.
function L.modes(dst, t0, modes, gain, jitter, rng)
  for _, m in ipairs(modes) do
    local f = m[1] * (jitter and (1 + (rng:next() - 0.5) * jitter) or 1)
    local tau = m[3]
    local dur = math.min(tau * 5, 2.5)
    local part = L.gen(dur, function(t) return sin(TAU * f * t) * exp(-t / tau) end)
    L.mix(dst, part, t0, (gain or 1) * m[2])
  end
  return dst
end

-- Space ---------------------------------------------------------------------------------------------------------
-- Small Schroeder reverb (4 damped combs + 2 allpasses). Output is longer than the input by `tail` seconds.
function L.reverb(b, tail, mix, size, damp)
  size, damp, mix = size or 1, damp or 0.35, mix or 0.25
  local n = #b + L.len(tail or 0.5)
  local dry = {}
  for i = 1, n do dry[i] = b[i] or 0 end
  local delays = { 1116, 1188, 1277, 1356 }
  local wet = DSP.new(n)
  for c = 1, #delays do
    local d = floor(delays[c] * 0.5 * size)
    local fb = 0.78
    local buf, lp = {}, 0
    for i = 1, n do
      local prev = (i > d) and buf[i - d] or 0
      lp = lp + (1 - damp) * (prev - lp)
      buf[i] = dry[i] + fb * lp
      wet[i] = wet[i] + buf[i] * 0.25
    end
  end
  for _, d in ipairs({ floor(225 * size), floor(341 * size) }) do
    local buf = {}
    for i = 1, n do
      local x = wet[i]
      local z = (i > d) and buf[i - d] or 0
      buf[i] = x + 0.5 * z
      wet[i] = z - 0.5 * buf[i]
    end
  end
  local out = {}
  for i = 1, n do out[i] = dry[i] * (1 - mix * 0.5) + wet[i] * mix end
  return out
end

-- Loops ---------------------------------------------------------------------------------------------------------
-- Make `b` (rendered `xf` seconds longer than the wanted loop length) loop without a click: the first xf seconds
-- are cross-faded (equal power) with the extra samples that continue the signal past the end, then the extra
-- samples are cut. Result length = #b - xf samples.
function L.seamless(b, xf)
  local n, x = #b - L.len(xf), L.len(xf)
  local out = {}
  for i = 1, n do out[i] = b[i] end
  for i = 1, x do
    local a = (i - 1) / x * pi / 2
    out[i] = b[i] * sin(a) + b[n + i] * cos(a)
  end
  return out
end

-- Finishing -----------------------------------------------------------------------------------------------------
-- o = { peak = dBFS, rms = dBFS (instead of peak), limit = peak ceiling for rms mode, fadeIn, fadeOut (seconds),
--       len = exact length in seconds, soft = soft-clip drive applied before levelling, dc = false keeps DC }. Always leaves a short fade at both ends so one-shots never click.
function L.finish(b, o)
  o = o or {}
  if o.len then -- trim or zero-pad to exactly this many seconds
    local n = L.len(o.len)
    for i = #b, n + 1, -1 do b[i] = nil end
    for i = #b + 1, n do b[i] = 0 end
  end
  if o.dc ~= false then
    local m = 0
    for i = 1, #b do m = m + b[i] end
    m = m / #b
    for i = 1, #b do b[i] = b[i] - m end
  end
  if o.soft then -- level the peaks (dense crashes and impacts read louder at the same peak)
    DSP.normalize(b, 0)
    DSP.softclip(b, o.soft)
  end
  if o.rms then
    local r = DSP.rms(b)
    if r > 1e-9 then DSP.scale(b, DSP.fromDb(o.rms) / r) end
    local p = DSP.peak(b)
    local lim = DSP.fromDb(o.limit or -3)
    if p > lim then DSP.scale(b, lim / p) end
  else
    DSP.normalize(b, o.peak or -6)
  end
  if not o.noFade then
    DSP.fade(b, L.len(o.fadeIn or 0.002), L.len(o.fadeOut or 0.006))
  end
  return b
end

-- Item constructor used by the generators.
function L.item(id, samples, meta, loop)
  local it = { id = id, samples = samples, rate = R, meta = meta }
  if loop then it.loop = { first = 1, last = #samples } end
  return it
end

return L
