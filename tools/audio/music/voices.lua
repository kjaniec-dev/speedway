-- Synth voices of the music renderer. Each voice returns a buffer of floats at SR (44.1 kHz; the renderer
-- decimates to the shipped 22.05 kHz after a lowpass), ready to be added to a bus. Subtractive synthesis only:
-- band-limited saw/pulse oscillators (PolyBLEP), state-variable filters, saturation, noise and sine drums.
-- Deterministic: noise comes from the generator passed in.
local V = { SR = 44100 }
local SR = V.SR

local sin, exp, floor, pi, tan, abs, min, max = math.sin, math.exp, math.floor, math.pi, math.tan, math.abs, math.min, math.max
local TAU = 2 * pi

local function tanhf(x) -- rational tanh, exact at the clip points
  if x > 3 then return 1 elseif x < -3 then return -1 end
  local x2 = x * x
  return x * (27 + x2) / (27 + 9 * x2)
end
V.tanhf = tanhf

-- band-limited saw: phase in [0,1), dt = freq / SR
local function saw(p, dt)
  local v = 2 * p - 1
  if p < dt then
    local x = p / dt
    v = v - (x + x - x * x - 1)
  elseif p > 1 - dt then
    local x = (p - 1) / dt
    v = v - (x * x + x + x + 1)
  end
  return v
end

-- band-limited pulse of width w (difference of two saws)
local function pulse(p, dt, w)
  local p2 = p + w
  if p2 >= 1 then p2 = p2 - 1 end
  return (saw(p, dt) - saw(p2, dt)) * 0.5 -- the DC offset of a narrow pulse is removed by the highpass in the chain
end

local function buf(n)
  local b = {}
  for i = 1, n do b[i] = 0 end
  return b
end

-- TPT state-variable filter over a buffer. fc: number or fn(t) -> Hz. mode "low" | "high" | "band".
local function svf(b, fc, q, mode)
  local ic1, ic2, a1, a2, a3 = 0, 0, 0, 0, 0
  local k = 1 / q
  local fnum = type(fc) == "number"
  for i = 1, #b do
    if i == 1 or (not fnum and (i - 1) % 16 == 0) then
      local f = fnum and fc or fc((i - 1) / SR)
      if f > 18000 then f = 18000 elseif f < 20 then f = 20 end
      local g = tan(pi * f / SR)
      a1 = 1 / (1 + g * (g + k))
      a2 = g * a1
      a3 = g * a2
    end
    local x = b[i]
    local v3 = x - ic2
    local v1 = a1 * ic1 + a2 * v3
    local v2 = ic2 + a2 * ic1 + a3 * v3
    ic1 = 2 * v1 - ic1
    ic2 = 2 * v2 - ic2
    if mode == "low" then b[i] = v2 elseif mode == "band" then b[i] = v1 else b[i] = x - k * v1 - v2 end
  end
  return b
end
V.svf = svf

local function dcBlock(b, fc) return svf(b, fc or 30, 0.7071, "high") end

-- Guitar-like lead: two detuned saws + a pulse an octave down into a hard saturator, resonant cabinet lowpass,
-- delayed vibrato. vel 0..1. o = { drive, cut, vibrato, release }.
function V.guitar(freq, dur, vel, o)
  o = o or {}
  local rel = o.release or 0.09
  local n = floor((dur + rel) * SR)
  local out = buf(n)
  local p1, p2, p3 = 0, 0.31, 0.62
  local drive = (o.drive or 7) * (0.75 + 0.5 * vel)
  local d1, d2 = 2 ^ (0.07 / 12), 2 ^ (-0.07 / 12)
  local vibDepth = o.vibrato or 0.004
  for i = 1, n do
    local t = (i - 1) / SR
    local f = freq
    if vibDepth > 0 and t > 0.14 then f = f * (1 + vibDepth * min(1, (t - 0.14) / 0.3) * sin(TAU * 5.6 * t)) end
    p1 = (p1 + f * d1 / SR) % 1
    p2 = (p2 + f * d2 / SR) % 1
    p3 = (p3 + f * 0.5 / SR) % 1
    local s = saw(p1, f * d1 / SR) + 0.9 * saw(p2, f * d2 / SR) + 0.35 * (p3 < 0.5 and 1 or -1)
    local env
    if t < 0.006 then env = t / 0.006
    elseif t < dur then env = 1 - 0.18 * min(1, (t - 0.006) / max(dur, 0.05))
    else env = (1 - (t - dur) / rel) * 0.82 end
    if env < 0 then env = 0 end
    out[i] = tanhf(s * drive * env * 0.5)
  end
  svf(out, o.cut or 3300, o.q or 1.5, "low")
  return dcBlock(out, 90)
end

-- Palm-muted or open power chord (root, fifth, octave), heavily saturated. muted: short, filter closing.
function V.chug(rootMidi, dur, vel, muted, o)
  o = o or {}
  local f = 440 * 2 ^ ((rootMidi - 69) / 12)
  local rel = muted and 0.03 or 0.12
  local len = muted and min(dur, 0.1) or dur
  local n = floor((len + rel) * SR)
  local out = buf(n)
  local ph = { 0, 0.2, 0.4, 0.6, 0.8, 0.1 }
  local ratios = { 1, 1.0006, 1.4983, 1.5009, 2, 2.0012 }
  local gains = { 1, 0.8, 0.8, 0.6, 0.7, 0.5 }
  local drive = (o.drive or 9) * (0.7 + 0.6 * vel)
  for i = 1, n do
    local t = (i - 1) / SR
    local s = 0
    for k = 1, 6 do
      local dt = f * ratios[k] / SR
      ph[k] = (ph[k] + dt) % 1
      s = s + gains[k] * saw(ph[k], dt)
    end
    local env
    if muted then env = (t < 0.003 and t / 0.003 or exp(-(t - 0.003) / 0.045))
    else
      if t < 0.004 then env = t / 0.004
      elseif t < len then env = exp(-(t - 0.004) / 1.1)
      else env = exp(-(len - 0.004) / 1.1) * (1 - (t - len) / rel) end
    end
    if env < 0 then env = 0 end
    out[i] = tanhf(s * drive * env * 0.22)
  end
  local cutoff = muted and function(t) return 700 + 1500 * exp(-t / 0.05) end or (o.cut or 2600)
  svf(out, cutoff, 1.1, "low")
  return dcBlock(out, 70)
end

-- Analogue-style bass: saw + square sub, filter envelope "pluck", light drive.
function V.bass(freq, dur, vel)
  local rel = 0.05
  local n = floor((dur + rel) * SR)
  local out = buf(n)
  local p1, p2 = 0, 0
  for i = 1, n do
    local t = (i - 1) / SR
    p1 = (p1 + freq / SR) % 1
    p2 = (p2 + freq / SR) % 1
    local s = saw(p1, freq / SR) * 0.9 + sin(TAU * p2) * 0.6
    local env
    if t < 0.003 then env = t / 0.003
    elseif t < dur then env = 1 - 0.25 * min(1, (t - 0.003) / max(dur, 0.05))
    else env = (1 - (t - dur) / rel) * 0.75 end
    if env < 0 then env = 0 end
    out[i] = s * env * (0.7 + 0.5 * vel)
  end
  svf(out, function(t) return 260 + 1500 * exp(-t / 0.09) end, 2.0, "low")
  for i = 1, n do out[i] = tanhf(out[i] * 1.4) end
  return out
end

-- Plucked arpeggio synth: 25 % pulse + saw an octave up, bright decaying filter.
function V.pluck(freq, dur, vel)
  local rel = 0.04
  local n = floor((dur + rel + 0.05) * SR)
  local out = buf(n)
  local p1, p2 = 0, 0
  for i = 1, n do
    local t = (i - 1) / SR
    p1 = (p1 + freq / SR) % 1
    p2 = (p2 + freq * 2.003 / SR) % 1
    local s = pulse(p1, freq / SR, 0.25) * 0.8 + saw(p2, freq * 2.003 / SR) * 0.3
    local env = (t < 0.002 and t / 0.002 or exp(-(t - 0.002) / (0.05 + dur * 0.5)))
    out[i] = s * env * (0.6 + 0.5 * vel)
  end
  svf(out, function(t) return 1200 + 5000 * exp(-t / 0.07) end, 1.4, "low")
  return dcBlock(out, 120)
end

-- Pad: detuned saws per note, slow attack and release. freqs: list.
function V.pad(freqs, dur, vel)
  local att, rel = 0.18, 0.35
  local n = floor((dur + rel) * SR)
  local out = buf(n)
  for _, f in ipairs(freqs) do
    local ph = { 0, 0.33, 0.66 }
    local det = { 2 ^ (-0.12 / 12), 1, 2 ^ (0.12 / 12) }
    for i = 1, n do
      local t = (i - 1) / SR
      local s = 0
      for k = 1, 3 do
        local dt = f * det[k] / SR
        ph[k] = (ph[k] + dt) % 1
        s = s + saw(ph[k], dt)
      end
      local env
      if t < att then env = t / att elseif t < dur then env = 1 else env = max(0, 1 - (t - dur) / rel) end
      out[i] = out[i] + s * env * 0.3
    end
  end
  svf(out, 1500, 0.8, "low")
  for i = 1, n do out[i] = out[i] * (0.6 + 0.4 * vel) end
  return out
end

-- Synth brass / stab: detuned saws with a filter envelope that opens on the attack. freqs: list.
function V.brass(freqs, dur, vel, o)
  o = o or {}
  local att, rel = o.att or 0.018, o.release or 0.14
  local n = floor((dur + rel) * SR)
  local out = buf(n)
  for _, f in ipairs(freqs) do
    local ph = { 0, 0.4 }
    local det = { 2 ^ (-0.1 / 12), 2 ^ (0.1 / 12) }
    for i = 1, n do
      local t = (i - 1) / SR
      local vib = (t > 0.2) and (1 + 0.003 * min(1, (t - 0.2) / 0.3) * sin(TAU * 5.4 * t)) or 1
      local s = 0
      for k = 1, 2 do
        local dt = f * det[k] * vib / SR
        ph[k] = (ph[k] + dt) % 1
        s = s + saw(ph[k], dt)
      end
      local env
      if t < att then env = t / att elseif t < dur then env = 1 - 0.15 * min(1, (t - att) / max(dur, 0.1)) else env = max(0, (1 - (t - dur) / rel) * 0.85) end
      out[i] = out[i] + s * env * 0.45
    end
  end
  svf(out, function(t) return 900 + 3600 * (1 - exp(-t / 0.05)) end, 1.0, "low")
  for i = 1, n do out[i] = tanhf(out[i] * (0.8 + vel)) * 0.9 end
  return dcBlock(out, 80)
end

-- Bell / glass sparkle (FM pair) for stings.
function V.bell(freq, dur)
  local n = floor(dur * SR)
  local out = buf(n)
  for i = 1, n do
    local t = (i - 1) / SR
    local mod = sin(TAU * freq * 3.5 * t) * 2.2 * exp(-t / 0.25)
    out[i] = sin(TAU * freq * t + mod) * exp(-t / (dur * 0.35)) * (t < 0.002 and t / 0.002 or 1)
  end
  return out
end

-- Drums ----------------------------------------------------------------------------------------------------------
function V.kick(rng, vel)
  local n = floor(0.38 * SR)
  local out, ph = buf(n), 0
  for i = 1, n do
    local t = (i - 1) / SR
    ph = ph + (58 + 130 * exp(-t / 0.03)) / SR
    local body = sin(TAU * ph) * (t < 0.001 and t / 0.001 or exp(-(t - 0.001) / 0.095))
    local click = (t < 0.004) and rng:noise() * (1 - t / 0.004) * 0.35 or 0
    out[i] = tanhf((body + click) * 1.7 * (0.75 + 0.35 * vel))
  end
  return out
end

function V.snare(rng, vel)
  local n = floor(0.4 * SR)
  local noise, tone = buf(n), buf(n)
  local ph1, ph2 = 0, 0
  for i = 1, n do
    local t = (i - 1) / SR
    noise[i] = rng:noise() * (t < 0.0008 and t / 0.0008 or exp(-(t - 0.0008) / 0.085))
    ph1 = ph1 + (178 + 80 * exp(-t / 0.02)) / SR
    ph2 = ph2 + 330 / SR
    tone[i] = (sin(TAU * ph1) * exp(-t / 0.055) + 0.35 * sin(TAU * ph2) * exp(-t / 0.035)) * 0.9
  end
  svf(noise, 1900, 0.6, "band")
  local room = buf(n)
  for i = 1, n do
    local t = (i - 1) / SR
    room[i] = rng:noise() * exp(-t / 0.16) * 0.18
  end
  svf(room, 2800, 0.7, "low")
  local out = buf(n)
  for i = 1, n do out[i] = tanhf((noise[i] * 2.3 + tone[i] + room[i]) * (0.8 + 0.3 * vel) * 0.9) end
  return out
end

function V.clap(rng, vel)
  local n = floor(0.3 * SR)
  local out = buf(n)
  for i = 1, n do
    local t = (i - 1) / SR
    local e = 0
    for _, o in ipairs({ 0, 0.011, 0.022 }) do
      if t >= o then e = e + exp(-(t - o) / 0.006) * 0.6 end
    end
    e = e + exp(-t / 0.09) * 0.4 * (t > 0.022 and 1 or 0)
    out[i] = rng:noise() * e
  end
  svf(out, 1500, 1.2, "band")
  for i = 1, n do out[i] = tanhf(out[i] * 3 * vel) end
  return out
end

function V.hat(rng, open, vel)
  local len = open and 0.3 or 0.07
  local n = floor(len * SR)
  local out = buf(n)
  local tau = open and 0.07 or 0.014
  for i = 1, n do
    local t = (i - 1) / SR
    out[i] = rng:noise() * (t < 0.0004 and t / 0.0004 or exp(-(t - 0.0004) / tau)) * vel
  end
  svf(out, 7500, 0.8, "high")
  return out
end

function V.crash(rng, dur)
  local n = floor((dur or 2.2) * SR)
  local out = buf(n)
  for i = 1, n do
    local t = (i - 1) / SR
    out[i] = rng:noise() * (t < 0.001 and t / 0.001 or exp(-(t - 0.001) / 0.55))
  end
  svf(out, 3500, 0.7, "high")
  svf(out, 12000, 0.7, "low")
  for i = 1, n do out[i] = out[i] * 0.6 end
  return out
end

function V.tom(rng, freq, vel)
  local n = floor(0.34 * SR)
  local out, ph = buf(n), 0
  for i = 1, n do
    local t = (i - 1) / SR
    ph = ph + (freq * (1 + 0.6 * exp(-t / 0.03))) / SR
    local click = (t < 0.003) and rng:noise() * 0.25 or 0
    out[i] = tanhf((sin(TAU * ph) * exp(-t / 0.11) + click) * 1.3 * vel)
  end
  return out
end

-- Noise riser (build-up sweeps before section changes)
function V.riser(rng, dur)
  local n = floor(dur * SR)
  local out = buf(n)
  for i = 1, n do out[i] = rng:noise() end
  svf(out, function(t) return 300 * exp(t / dur * 3.8) end, 2.5, "band")
  for i = 1, n do
    local u = (i - 1) / n
    out[i] = out[i] * u * u * 2
  end
  return out
end

return V
