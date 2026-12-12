-- Group "crowd": stadium crowd beds, anticipation hum, reactions (gasp, cheer, roar, swell) and applause.
--
-- A crowd is built from many individual "people": each is a glottal-like source (band-limited saw plus breath
-- noise) pushed through three gliding formant resonators (vowel shapes), with its own pitch, vowel sequence and
-- syllable rhythm. Dozens of them summed give the wash of a real crowd (no white noise bed). Applause is a dense
-- Poisson cloud of tiny band-passed noise claps. Everything is original synthesis; seeded per file id.
--
-- Levels (docs/g3/AUDIO.md): beds, tension and applause are RMS-normalised to about -18 dBFS, reactions peak at
-- -6 dBFS (they are meant to stand clearly above the bed at equal bus gain).
local DSP = require("tools.audio.lib.dsp")
local L = require("tools.audio.synth.sfxlib")
local Catalog = require("src.audio.catalog")

local sin, floor, pi, tan = math.sin, math.floor, math.pi, math.tan
local R = L.RATE

-- Vowel formants (Hz): F1, F2, F3
local V = {
  a = { 800, 1200, 2500 }, e = { 520, 1850, 2550 }, i = { 300, 2250, 3000 },
  o = { 500, 900, 2400 }, u = { 330, 800, 2300 }, ae = { 700, 1650, 2500 },
}
local VOWEL_NAMES = { "a", "e", "i", "o", "u", "ae" }
local Q = { 6, 9, 11 }
local FG = { 1.0, 0.65, 0.35 }

-- One person ------------------------------------------------------------------------------------------------------
-- p = { f0 = fn(t), voiced = 0..1, vA, vB = vowel tables, glide = fn(t) -> 0..1, amp = fn(t) }
local function person(sec, p, rng)
  local n = L.len(sec)
  local out = {}
  local ic1, ic2, a1, a2, a3 = { 0, 0, 0 }, { 0, 0, 0 }, { 0, 0, 0 }, { 0, 0, 0 }, { 0, 0, 0 }
  local ph, voiced = 0, p.voiced
  for i = 1, n do
    local t = (i - 1) / R
    local amp = p.amp(t)
    if amp <= 1e-4 then
      out[i] = 0
      ic1[1], ic1[2], ic1[3], ic2[1], ic2[2], ic2[3] = 0, 0, 0, 0, 0, 0
    else
      if (i - 1) % 24 == 0 then
        local g = p.glide and p.glide(t) or 0
        for k = 1, 3 do
          local f = p.vA[k] + (p.vB[k] - p.vA[k]) * g
          local gg, kk = tan(pi * f / R), 1 / Q[k]
          a1[k] = 1 / (1 + gg * (gg + kk))
          a2[k] = gg * a1[k]
          a3[k] = gg * a2[k]
        end
      end
      ph = ph + p.f0(t) / R
      local saw = 2 * (ph - floor(ph)) - 1
      local src = saw * voiced + rng:noise() * (1 - voiced) * 1.6
      local sum = 0
      for k = 1, 3 do
        local v3 = src - ic2[k]
        local v1 = a1[k] * ic1[k] + a2[k] * v3
        local v2 = ic2[k] + a2[k] * ic1[k] + a3[k] * v3
        ic1[k] = 2 * v1 - ic1[k]
        ic2[k] = 2 * v2 - ic2[k]
        sum = sum + v1 * FG[k] -- bandpass output
      end
      out[i] = sum * amp
    end
  end
  return out
end

local function randomF0(rng)
  if rng:next() < 0.6 then return rng:range(90, 150) end -- lower voices
  return rng:range(170, 260)
end

-- Murmur: a person that talks in short syllables with gaps (beds and tension).
local function syllableAmp(rng, sec, minDur, maxDur, maxGap, ampLo, ampHi)
  local list, at = {}, rng:range(0, maxGap)
  while at < sec + 1 do
    local d = rng:range(minDur, maxDur)
    list[#list + 1] = { t0 = at, d = d, a = rng:range(ampLo, ampHi), vA = V[rng:pick(VOWEL_NAMES)], vB = V[rng:pick(VOWEL_NAMES)] }
    at = at + d + rng:range(0.02, maxGap)
  end
  local idx = 1
  return function(t)
    while list[idx + 1] and t >= list[idx + 1].t0 do idx = idx + 1 end
    local s = list[idx]
    if not s then return 0 end
    local u = (t - s.t0) / s.d
    if u < 0 or u > 1 then return 0 end
    return s.a * (0.5 - 0.5 * math.cos(2 * pi * u)) -- Hann syllable
  end, list
end

-- crowd murmur over `sec` seconds: n people, voiced mix, syllable timing
local function murmur(rng, sec, spec)
  local mix = DSP.new(L.len(sec))
  for k = 1, spec.n do
    local pr = DSP.rng(rng:int(1, 2000000000) + k)
    local f0 = randomF0(pr)
    local amp, list = syllableAmp(pr, sec, spec.minDur, spec.maxDur, spec.maxGap, 0.4, 1.0)
    local idx = 1
    local function syl(t)
      while list[idx + 1] and t >= list[idx + 1].t0 do idx = idx + 1 end
      return list[idx]
    end
    local cur
    local p = {
      f0 = function(t) return f0 * (1 + 0.04 * sin(2 * pi * (0.3 + k % 5 * 0.1) * t + k)) end,
      voiced = spec.voiced * (0.8 + 0.4 * pr:next()),
      vA = V.a, vB = V.o, amp = amp,
    }
    p.glide = function(t) -- vowel pair and progress of the active syllable
      local s = syl(t)
      if not s then return 0 end
      if s ~= cur then cur = s; p.vA, p.vB = s.vA, s.vB end
      return (t - s.t0) / s.d
    end
    local voice = person(sec, p, pr)
    for i = 1, #mix do mix[i] = mix[i] + voice[i] end
  end
  return mix
end

local function wash(rng, sec, lo, hi, gain, slow)
  local n = L.bp(L.bp(L.noise(rng, sec), (lo + hi) / 2, 0.45, 1), (lo + hi) / 2, 0.45, 1)
  local m = L.lp(L.noise(rng, sec), slow or 0.4, 2)
  for i = 1, #n do n[i] = n[i] * gain * (1 + 4 * m[i]) end
  return n
end

local B = {}
local LOOP_XF = 0.8

local function bedLoop(rng, sec, spec)
  local total = sec + LOOP_XF
  local mm = murmur(rng, total, spec)
  local w = wash(rng, total, 300, 2600, spec.wash, 0.25)
  local low = L.lp(L.noise(rng, total), 160, 2)
  for i = 1, #mm do mm[i] = mm[i] + w[i] * 60 + low[i] * spec.low end
  -- slow breathing of the whole crowd
  local per = spec.breath
  for i = 1, #mm do mm[i] = mm[i] * (1 + 0.12 * sin(2 * pi * (i - 1) / R / per + spec.phase)) end
  return L.seamless(mm, LOOP_XF)
end

B.crowd_bed_a = function(rng)
  return bedLoop(rng, 5.0, { n = 30, minDur = 0.12, maxDur = 0.3, maxGap = 0.7, voiced = 0.55, wash = 0.8, low = 20, breath = 5.3, phase = 0 }),
    { rms = -18, limit = -5, noFade = true }, true
end

B.crowd_bed_b = function(rng)
  return bedLoop(rng, 6.0, { n = 34, minDur = 0.1, maxDur = 0.34, maxGap = 0.45, voiced = 0.7, wash = 0.7, low = 14, breath = 7.1, phase = 1.7 }),
    { rms = -18, limit = -5, noFade = true }, true
end

B.crowd_tension = function(rng)
  local sec, xf = 2.6, 0.7
  local total = sec + xf
  local mix = DSP.new(L.len(total))
  for k = 1, 26 do
    local pr = DSP.rng(rng:int(1, 2000000000) + k)
    local f0 = (pr:next() < 0.65) and pr:range(95, 150) or pr:range(170, 230)
    local amp = syllableAmp(pr, total, 0.8, 1.6, 0.25, 0.5, 1.0)
    local vowels = { V.u, V.o, V.u, V.ae }
    local va, vb = pr:pick(vowels), pr:pick(vowels)
    local voice = person(total, {
      f0 = function(t) return f0 * (1 + 0.012 * sin(2 * pi * 5.5 * t + k) + 0.05 * sin(2 * pi * 0.4 * t + k)) end,
      voiced = 0.88, vA = va, vB = vb, amp = amp, glide = function(t) return 0.5 + 0.5 * sin(2 * pi * 0.3 * t + k) end,
    }, pr)
    for i = 1, #mix do mix[i] = mix[i] + voice[i] end
  end
  local low = L.lp(L.noise(rng, total), 140, 2)
  for i = 1, #mix do mix[i] = mix[i] + low[i] * 14 end
  return L.seamless(mix, xf), { rms = -17, limit = -5, noFade = true }, true
end

-- A group of people who all react at about the same moment.
local function reaction(rng, sec, spec)
  local mix = DSP.new(L.len(sec))
  for k = 1, spec.n do
    local pr = DSP.rng(rng:int(1, 2000000000) + k)
    local t0 = pr:range(spec.t0lo or 0, spec.t0hi)
    local dur = pr:range(spec.durLo, spec.durHi)
    local f0 = randomF0(pr) * spec.pitch
    local va, vb = pr:pick(spec.vowelsA), pr:pick(spec.vowelsB)
    local att, rel = dur * spec.att, dur * spec.rel
    local a = pr:range(0.5, 1.0)
    local drift = pr:range(-0.02, 0.02)
    local voice = person(sec, {
      f0 = function(t)
        local u = math.min(math.max((t - t0) / dur, 0), 1)
        return f0 * (1 + spec.bend * u + drift * sin(2 * pi * 6 * t)) * (1 + 0.012 * sin(2 * pi * 5.5 * t))
      end,
      voiced = spec.voiced, vA = va, vB = vb,
      glide = function(t) return math.min(math.max((t - t0) / dur, 0), 1) end,
      amp = function(t)
        local u = t - t0
        if u < 0 or u > dur then return 0 end
        return a * L.ahr(u, att, dur - att - rel, rel)
      end,
    }, pr)
    for i = 1, #mix do mix[i] = mix[i] + voice[i] end
  end
  if spec.wash then
    local w = wash(rng, sec, 400, 3000, spec.wash, 3)
    for i = 1, #mix do
      local t = (i - 1) / R
      mix[i] = mix[i] + w[i] * 30 * (spec.envelope and spec.envelope(t) or 1)
    end
  end
  if spec.envelope then
    for i = 1, #mix do mix[i] = mix[i] * spec.envelope((i - 1) / R) end
  end
  return mix
end

local VOWELS_OPEN = { V.a, V.ae, V.e }
local VOWELS_O = { V.o, V.u, V.o }

-- one-shots: variant v uses its own seed (rng) and slightly different spec
B.crowd_gasp = function(rng, v)
  local sec = 1.3
  local inhale = reaction(rng, sec, { n = 20 + 2 * v, t0hi = 0.22, durLo = 0.25, durHi = 0.42, pitch = 1.0, bend = 0.25, voiced = 0.12,
    att = 0.3, rel = 0.45, vowelsA = { V.a, V.e }, vowelsB = { V.i, V.e } })
  local ooh = reaction(rng, sec, { n = 16 + 2 * v, t0lo = 0.3, t0hi = 0.55, durLo = 0.4, durHi = 0.7, pitch = 0.9, bend = -0.14, voiced = 0.8,
    att = 0.25, rel = 0.5, vowelsA = VOWELS_O, vowelsB = VOWELS_O })
  local out = DSP.new(#inhale)
  for i = 1, #out do out[i] = inhale[i] * 1.3 + ooh[i] end
  return out, { peak = -6, fadeOut = 0.15, len = 1.2 }
end

B.crowd_cheer = function(rng, v)
  local sec = 1.7
  local out = reaction(rng, sec, { n = 30 + 4 * v, t0hi = 0.3, durLo = 0.7, durHi = 1.15, pitch = 1.0 + 0.04 * (v - 2), bend = 0.14, voiced = 0.72,
    att = 0.12, rel = 0.45, vowelsA = (v == 2) and VOWELS_O or { V.e, V.ae }, vowelsB = { V.a, V.ae }, wash = 0.5,
    envelope = function(t) return L.ahr(t, 0.06, 0.9, 0.9) end })
  return out, { peak = -6, fadeOut = 0.2, len = 1.5 }
end

B.crowd_roar = function(rng, v)
  local sec = 2.3
  local out = reaction(rng, sec, { n = 44 + 4 * v, t0hi = 0.5, durLo = 1.2, durHi = 1.7, pitch = 0.98 + 0.03 * v, bend = 0.05, voiced = 0.55,
    att = 0.25, rel = 0.35, vowelsA = VOWELS_OPEN, vowelsB = { V.a, V.o, V.ae }, wash = 1.0,
    envelope = function(t) return L.ahr(t, 0.25, 1.2, 0.9) end })
  return out, { peak = -6, fadeOut = 0.3, len = 2.1 }
end

B.crowd_swell = function(rng)
  local sec = 2.9
  local out = reaction(rng, sec, { n = 48, t0hi = 1.4, durLo = 1.0, durHi = 1.8, pitch = 0.96, bend = 0.22, voiced = 0.6,
    att = 0.5, rel = 0.3, vowelsA = { V.o, V.ae, V.u }, vowelsB = { V.a, V.a, V.e }, wash = 1.0,
    envelope = function(t) return t < 2.3 and (t / 2.3) ^ 2 or math.max(0, 1 - (t - 2.3) / 0.55) end })
  return out, { peak = -6, fadeOut = 0.05, len = 2.8 }
end

-- Applause: dense cloud of tiny noise claps, with a few whoops, looped.
B.crowd_applause = function(rng)
  local sec, xf = 3.2, 0.8
  local total = sec + xf
  local n = L.len(total)
  local out = DSP.new(n)
  local templates = {}
  for k = 1, 8 do
    local c = L.burst(rng, 0.03, 0.0035 + 0.0015 * (k % 3), 700, nil)
    L.bp(c, 1100 + 330 * k, 1.1, 1)
    templates[k] = c
  end
  local rate = 135 -- claps per second
  local at = 0
  while at < total do
    at = at - math.log(rng:next()) / rate
    local tpl = templates[rng:int(1, #templates)]
    local g = (0.25 + rng:next() ^ 2 * 1.2) * (rng:next() < 0.5 and 1 or -1)
    L.mix(out, tpl, at, g)
  end
  for i = n + 1, #out do out[i] = nil end
  -- body: a faint cheering wash and a few whoops
  local w = wash(rng, total, 500, 2800, 1.0, 0.6)
  for i = 1, n do out[i] = out[i] + w[i] * 9 end
  for k = 1, 5 do
    local pr = DSP.rng(rng:int(1, 2000000000) + k)
    local t0, dur = pr:range(0.3, total - 1.2), pr:range(0.5, 0.9)
    local f0 = randomF0(pr) * 1.3
    local voice = person(total, {
      f0 = function(tt) return f0 * (1 + 0.25 * math.min(math.max((tt - t0) / dur, 0), 1)) end, voiced = 0.8, vA = V.u, vB = V.a,
      glide = function(tt) return math.min(math.max((tt - t0) / dur, 0), 1) end,
      amp = function(tt)
        local u = tt - t0
        if u < 0 or u > dur then return 0 end
        return 0.35 * L.ahr(u, 0.1, dur - 0.3, 0.2)
      end,
    }, pr)
    for i = 1, n do out[i] = out[i] + voice[i] * 3 end
  end
  return L.seamless(out, xf), { rms = -18, limit = -5, noFade = true }, true
end

-- Module ----------------------------------------------------------------------------------------------------------
local M = {}

function M.ids()
  local out = {}
  for _, f in ipairs(Catalog.allFiles()) do
    if f.group == "crowd" then out[#out + 1] = f.id end
  end
  return out
end

function M.build(fileId)
  local cue, v = fileId, 1
  local base, num = fileId:match("^(.-)_(%d+)$")
  if base and B[base] then cue, v = base, tonumber(num) end
  local fn = assert(B[cue], "no crowd generator for " .. fileId)
  local rng = L.rngFor(fileId, 202)
  local samples, fin, loop = fn(rng, v)
  L.finish(samples, fin or {})
  return L.item(fileId, samples, { generator = "crowd." .. cue, seed = L.hash(fileId) + 202, variant = v }, loop)
end

M.generators = B

return setmetatable(M, { __call = function()
  local items = {}
  for _, id in ipairs(M.ids()) do items[#items + 1] = M.build(id) end
  return items
end })
