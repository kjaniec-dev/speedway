-- Group "sfx": menu sounds, start procedure, riding layers, contact and crashes, referee and race events.
-- Every sound is synthesised from scratch (additive tones, modal metal, filtered noise, granular crackle); no
-- samples, recordings or third-party material. Deterministic: the generator of each file is seeded from its id.
--
-- Levels (see docs/g3/AUDIO.md): one-shot effects peak at -6 dBFS, frequent menu sounds a little lower, looped
-- noise layers are peak-normalised to -6 and played at low gain by the runtime.
--
-- Use as a baker group (`luajit tools/audio/bake.lua sfx`) or build one item: `require(...).build("ui_move")`.
local DSP = require("tools.audio.lib.dsp")
local L = require("tools.audio.synth.sfxlib")
local Catalog = require("src.audio.catalog")

local sin, exp, floor, pi = math.sin, math.exp, math.floor, math.pi
local TAU = 2 * pi
local R = L.RATE

local B = {} -- B[cue id] = function(rng, v) -> samples, finish options, loop?  (v = variant number, 1 if none)

-- Small helpers ---------------------------------------------------------------------------------------------------
local function note(m) return 440 * 2 ^ ((m - 69) / 12) end
local function seq(dst, notes, step, partials, dur, tau, gain, atk)
  for i, m in ipairs(notes) do
    local f = note(m)
    local d = (i == #notes) and dur or (step * 1.6)
    local n = L.tone(d, f, partials, function(t) return L.ad(t, atk or 0.003, tau) end)
    L.mix(dst, n, (i - 1) * step, gain or 1)
  end
  return dst
end

-- Menu and machine events -----------------------------------------------------------------------------------------
B.ui_move = function()
  local b = L.tone(0.09, function(t) return 1250 + 1400 * t end, L.TRI, function(t) return L.ad(t, 0.003, 0.03) end)
  return b, { peak = -12 }
end

B.ui_tick = function(rng)
  local b = L.tone(0.06, 1800, L.SINE, function(t) return L.ad(t, 0.0005, 0.008) end)
  L.mix(b, L.burst(rng, 0.01, 0.002, 2500, nil), 0, 0.35)
  return b, { peak = -12 }
end

B.ui_confirm = function()
  local b = L.buf(0.4)
  seq(b, { 76, 83 }, 0.07, L.SQUARE, 0.28, 0.09, 1)
  return DSP.echo(b, L.len(0.09), 0.3, 0.35, 0.6), { peak = -8, fadeOut = 0.03 }
end

B.ui_back = function()
  local b = L.buf(0.4)
  seq(b, { 79, 72 }, 0.065, L.TRI, 0.2, 0.07, 1)
  return b, { peak = -10, fadeOut = 0.02 }
end

B.ui_join = function()
  local b = L.buf(0.7)
  local saw = { { 1, 1 }, { 2, 0.5 }, { 3, 0.33 }, { 4, 0.2 } }
  seq(b, { 72, 76, 79, 84 }, 0.065, saw, 0.4, 0.14, 1)
  -- soft glint on top of the last note
  L.mix(b, L.tone(0.3, 4186 * 0.5, L.SINE, function(t) return L.ad(t, 0.002, 0.07) end), 0.2, 0.18)
  return DSP.echo(b, L.len(0.11), 0.35, 0.35, 0.5), { peak = -7, fadeOut = 0.04 }
end

B.ui_leave = function()
  local b = L.buf(0.6)
  seq(b, { 79, 76, 72 }, 0.07, L.TRI, 0.28, 0.1, 1)
  return b, { peak = -9, fadeOut = 0.03 }
end

B.ui_error = function()
  local b = L.buf(0.4)
  for k = 0, 1 do
    local n = L.tone(0.12, 150, L.SAW, function(t) return L.ahr(t, 0.004, 0.09, 0.03) end)
    L.mix(b, L.lp(n, 1500, 1), k * 0.16, 1)
  end
  return b, { peak = -7 }
end

B.ui_warn = function()
  local b = L.buf(0.65)
  for k = 0, 5 do
    local f = (k % 2 == 0) and 988 or 740
    local n = L.tone(0.1, f, L.SQUARE, function(t) return L.ahr(t, 0.004, 0.07, 0.025) end)
    L.mix(b, n, k * 0.105, 1)
  end
  return b, { peak = -6 }
end

B.ui_start = function(rng)
  local b = L.buf(1.0)
  -- rising "engine" sweep with a noise swell
  local sweep = L.tone(0.62, function(t) return 70 * exp(t * 3.3) end, L.SAW, function(t) return (t / 0.62) ^ 1.5 end)
  sweep = L.svf(sweep, function(t) return 250 + 3200 * (t / 0.62) end, 1.4, "low")
  L.mix(b, sweep, 0, 0.8)
  local n = L.svf(L.noise(rng, 0.62), function(t) return 500 + 4000 * (t / 0.62) end, 1.2, "band")
  L.mix(b, L.mulEnv(n, function(t) return (t / 0.62) ^ 2 end), 0, 1.4)
  -- impact + bright chord
  L.mix(b, L.thump(0.4, 120, 48, 0.05, 0.12, 1.5), 0.62, 1.1)
  local chord = L.buf(0.4)
  for _, m in ipairs({ 64, 71, 76, 83 }) do
    L.mix(chord, L.tone(0.38, note(m), L.SAW, function(t) return L.ad(t, 0.004, 0.13) end), 0, 0.3)
  end
  L.mix(b, L.lp(chord, 4200, 1), 0.62, 0.9)
  return b, { peak = -6, fadeOut = 0.05 }
end

-- Start procedure -------------------------------------------------------------------------------------------------
B.start_lamp = function(rng)
  local b = L.buf(0.6)
  L.mix(b, L.burst(rng, 0.02, 0.004, 1500, 6000), 0, 0.5) -- relay clack
  L.mix(b, L.thump(0.2, 140, 70, 0.02, 0.06), 0, 0.9)
  local beep = L.tone(0.45, 1000, { { 1, 1 }, { 2, 0.35 }, { 3, 0.22 }, { 5, 0.1 } }, function(t)
    return L.ahr(t, 0.004, 0.3, 0.14) * (1 + 0.25 * sin(TAU * 60 * t))
  end)
  L.mix(b, beep, 0.012, 0.8)
  return b, { peak = -6, fadeOut = 0.01 }
end

B.start_tape_release = function(rng)
  local b = L.buf(0.8)
  -- the crack of the tape letting go
  L.mix(b, L.burst(rng, 0.035, 0.006, 1800, nil), 0, 1.0)
  -- swept whoosh as the elastic whips up
  local w = L.svf(L.noise(rng, 0.45), function(t) return 7000 * exp(-t * 7) + 700 end, 2.0, "band")
  L.mix(b, L.mulEnv(w, function(t) return L.ad(t, 0.004, 0.12) end), 0, 2.4)
  -- twang: plucked-string comb ringing on the band
  local base = 196
  local d = floor(R / base)
  local ring, ex = {}, L.burst(rng, 0.02, 0.004, 400, 3500)
  for i = 1, L.len(0.7) do
    local prev = (i > d) and (ring[i - d] * 0.5 + (ring[i - d - 1] or 0) * 0.5) or 0
    ring[i] = (ex[i] or 0) + prev * 0.992
  end
  L.mix(b, ring, 0, 0.5)
  L.mix(b, L.thump(0.12, 90, 55, 0.03, 0.04), 0.002, 0.6)
  return b, { peak = -6, fadeOut = 0.08, soft = 2.2, len = 0.75 }
end

B.start_horn = function(rng)
  local dur = 1.1
  local b = L.buf(dur)
  for _, f in ipairs({ 349.2, 440, 523.3 }) do
    local n = L.tone(dur, function(t) return f * (1 - 0.04 * exp(-t / 0.03)) end, L.SAW, function(t)
      return L.ahr(t, 0.03, 0.85, 0.2)
    end, { rate = 5.5, depth = 0.002, delay = 0.2 })
    L.mix(b, n, 0, 0.5)
  end
  L.mix(b, L.burst(rng, 0.08, 0.025, 500, 2500), 0, 0.5)
  b = L.lp(b, 3000, 1)
  b = L.reverb(b, 0.25, 0.18, 0.7)
  return b, { peak = -6, fadeOut = 0.05, len = 1.1 }
end

-- Riding layers (loops) -------------------------------------------------------------------------------------------
-- Each renders 2.0 s + 0.4 s of overlap that L.seamless folds into the head.
local LOOP_SEC, LOOP_XF = 1.4, 0.4

B.slide_loop = function(rng)
  local sec = LOOP_SEC + LOOP_XF
  local n = L.noise(rng, sec)
  local body = L.svf(L.svf(n, 1500, 0.9, "band"), 650, 0.8, "high")
  local grit = L.hp(L.noise(rng, sec), 3500, 1)
  local wob = L.lp(L.noise(rng, sec), 5, 2) -- slow scrubbing
  local mod = {}
  for i = 1, #body do mod[i] = 0.8 + 3.0 * wob[i] end
  local out = {}
  for i = 1, #body do out[i] = (body[i] * 1.6 + grit[i] * 0.25) * mod[i] end
  return L.seamless(out, LOOP_XF), { peak = -6, noFade = true }, true
end

B.gravel_loop = function(rng)
  local sec = LOOP_SEC + LOOP_XF
  local n = L.len(sec)
  local imp = DSP.new(n)
  for i = 1, n do
    if rng:next() < 0.012 then imp[i] = rng:noise() * (0.2 + rng:next() ^ 2 * 1.5) end
  end
  local a = L.bp(DSP.copy(imp), 3200, 1.3, 2)
  local c = L.bp(DSP.copy(imp), 1400, 2.0, 1)
  local d = L.bp(imp, 5200, 3.0, 1)
  local rumble = L.lp(L.noise(rng, sec), 180, 2)
  local out = {}
  for i = 1, n do out[i] = a[i] * 1.0 + c[i] * 0.9 + d[i] * 0.7 + rumble[i] * 0.9 end
  return L.seamless(out, LOOP_XF), { peak = -6, noFade = true }, true
end

B.scrape_loop = function(rng)
  local sec = LOOP_SEC + LOOP_XF
  local n = L.noise(rng, sec)
  -- stick-slip friction: noise through a resonant band, chopped by a wandering 35 to 60 Hz saw
  local ph, out = 0, {}
  local wander = L.lp(L.noise(rng, sec), 3, 2)
  local res = L.svf(n, 750, 5, "band")
  local res2 = L.svf(L.noise(rng, sec), 1900, 3.5, "band")
  for i = 1, #res do
    ph = ph + (45 + 900 * wander[i]) / R
    local saw = 1 - (ph - floor(ph))
    out[i] = (res[i] * 1.4 + res2[i] * 0.9) * (0.35 + 0.65 * saw)
  end
  local whine = L.tone(sec, function(t) return 1180 + 60 * sin(TAU * 0.8 * t) end, L.SINE, function() return 0.05 end)
  for i = 1, #out do out[i] = out[i] + whine[i] end
  return L.seamless(out, LOOP_XF), { peak = -6, noFade = true }, true
end

B.roost = function(rng, v)
  local dur = 0.34 + 0.06 * v
  local n = L.noise(rng, dur)
  local f0, f1 = 4200 - 400 * v, 900
  local s = L.svf(n, function(t) return f1 + (f0 - f1) * exp(-t / 0.12) end, 0.9, "band")
  s = L.mulEnv(s, function(t) return L.ad(t, 0.012, 0.11) end)
  -- spray of grains
  local g = DSP.new(L.len(dur))
  for i = 1, #g do
    local t = (i - 1) / R
    if rng:next() < 0.02 * exp(-t / 0.15) then g[i] = rng:noise() * 2 end
  end
  L.bp(g, 3000, 1.5, 1)
  local out = {}
  for i = 1, #s do out[i] = s[i] * 1.5 + g[i] end
  return out, { peak = -8, fadeOut = 0.1 }
end

-- Contact and crashes ---------------------------------------------------------------------------------------------
B.impact_light = function(rng, v)
  local b = L.buf(0.32)
  L.mix(b, L.thump(0.2, 230 - 15 * v, 120, 0.03, 0.05), 0, 0.3)
  L.mix(b, L.burst(rng, 0.12, 0.03, 500, 2800), 0, 1.0)
  L.mix(b, L.burst(rng, 0.05, 0.01, 2500, nil), 0, 0.25)
  L.mix(b, L.burst(rng, 0.14, 0.05, 700, 1800), 0.07 + 0.01 * v, 0.35) -- rub
  return b, { peak = -8, soft = 1.6 }
end

B.impact_heavy = function(rng, v)
  local b = L.buf(0.7)
  L.mix(b, L.thump(0.45, 125 - 10 * v, 55, 0.05, 0.12, 1.2), 0, 0.45)
  L.mix(b, L.burst(rng, 0.22, 0.06, 400, 3500), 0, 1.3)
  L.mix(b, L.burst(rng, 0.03, 0.006, 1800, nil), 0, 0.5)
  L.modes(b, 0.004, { { 640 + 55 * v, 0.2, 0.09 }, { 1130 + 80 * v, 0.14, 0.07 }, { 1730, 0.1, 0.05 } }, 1, 0.04, rng)
  L.mix(b, L.burst(rng, 0.25, 0.08, 500, 2000), 0.12, 0.35)
  return L.reverb(b, 0.15, 0.1, 0.5), { peak = -6, soft = 1.6, len = 0.6, fadeOut = 0.12 }
end

local FENCE_BASE = { 410, 520, 465 }
B.fence_hit = function(rng, v)
  local b = L.buf(1.0)
  local f = FENCE_BASE[v] or 450
  local ratios = { 1, 1.58, 2.31, 3.17, 4.12, 5.43 }
  local taus = { 0.4, 0.3, 0.2, 0.15, 0.1, 0.07 }
  local amps = { 1, 0.8, 0.6, 0.45, 0.3, 0.2 }
  local modes = {}
  for i, r in ipairs(ratios) do modes[i] = { f * r, amps[i], taus[i] } end
  L.modes(b, 0, modes, 0.55, 0.02, rng)
  L.mix(b, L.thump(0.3, 95, 60, 0.04, 0.09), 0, 0.6) -- the board takes the weight
  L.mix(b, L.burst(rng, 0.03, 0.005, 1500, nil), 0, 0.8)
  -- chain-link rattle: bursts that thin out and fade
  local t = 0.05
  for _ = 1, 14 do
    t = t + 0.02 + rng:next() * 0.045
    L.mix(b, L.burst(rng, 0.05, 0.012, 1800, 6500), t, 0.6 * exp(-t / 0.3))
  end
  return L.reverb(b, 0.25, 0.14, 0.8), { peak = -6, fadeOut = 0.15, soft = 1.5, len = 0.8 }
end

local function bodyFall(rng, b, t0, weight)
  L.mix(b, L.thump(0.3, 150, 55, 0.05, 0.09), t0, weight * 0.55)
  L.mix(b, L.burst(rng, 0.15, 0.04, 200, 1800), t0, weight * 1.2)
end

B.crash_light = function(rng, v)
  local b = L.buf(1.2)
  L.mix(b, L.burst(rng, 0.02, 0.004, 1800, nil), 0, 0.5)
  bodyFall(rng, b, 0, 1.0)
  bodyFall(rng, b, 0.17 + 0.03 * v, 0.55)
  -- bike clatter
  L.modes(b, 0.05, { { 710 + 90 * v, 0.2, 0.06 }, { 1210, 0.15, 0.05 }, { 1930, 0.1, 0.04 } }, 1, 0.06, rng)
  L.modes(b, 0.23, { { 520 + 60 * v, 0.14, 0.07 }, { 940, 0.1, 0.05 } }, 1, 0.06, rng)
  -- dirt slide
  local sl = L.svf(L.noise(rng, 0.8), function(t) return 2600 * exp(-t * 2.0) + 500 end, 0.9, "band")
  L.mix(b, L.mulEnv(sl, function(t) return L.ad(t, 0.02, 0.25) end), 0.03, 1.5)
  return L.reverb(b, 0.2, 0.1, 0.6), { peak = -6, fadeOut = 0.15, soft = 1.6, len = 1.1 }
end

B.crash_heavy = function(rng, v)
  local b = L.buf(2.0)
  L.mix(b, L.burst(rng, 0.04, 0.007, 1500, nil), 0, 0.9) -- crack
  L.mix(b, L.thump(0.6, 110, 40, 0.07, 0.2, 1.4), 0, 0.8)
  L.mix(b, L.burst(rng, 0.35, 0.09, 150, 2600), 0, 1.0)
  bodyFall(rng, b, 0.24 + 0.03 * v, 0.8)
  bodyFall(rng, b, 0.52 + 0.04 * v, 0.5)
  -- crunch of fairing and bars
  for _ = 1, 22 do
    local tt = 0.02 + rng:next() * 0.4
    L.mix(b, L.burst(rng, 0.02, 0.005, 800 + rng:next() * 1500, 6000), tt, 0.5 * exp(-tt / 0.3))
  end
  L.modes(b, 0.03, { { 480 + 50 * v, 0.3, 0.2 }, { 850, 0.25, 0.14 }, { 1370, 0.2, 0.1 }, { 2210, 0.12, 0.07 } }, 1, 0.08, rng)
  L.modes(b, 0.3, { { 590, 0.2, 0.12 }, { 1010, 0.15, 0.09 }, { 1670, 0.1, 0.06 } }, 1, 0.1, rng)
  L.modes(b, 0.58, { { 430, 0.15, 0.1 }, { 760, 0.1, 0.08 } }, 1, 0.1, rng)
  local sl = L.svf(L.noise(rng, 1.3), function(t) return 3000 * exp(-t * 1.6) + 450 end, 0.8, "band")
  L.mix(b, L.mulEnv(sl, function(t) return L.ad(t, 0.04, 0.4) end), 0.05, 1.8)
  return L.reverb(b, 0.35, 0.13, 0.9), { peak = -6, fadeOut = 0.3, soft = 1.6, len = 1.7 }
end

B.recover = function(rng)
  local b = L.buf(0.9)
  local sc = L.svf(L.noise(rng, 0.3), function(t) return 600 + 1800 * t / 0.3 end, 1.0, "band")
  L.mix(b, L.mulEnv(sc, function(t) return L.ad(t, 0.05, 0.1) end), 0, 1.2)
  L.mix(b, L.thump(0.15, 170, 90, 0.03, 0.05), 0.22, 0.7)
  L.modes(b, 0.22, { { 520, 0.2, 0.05 }, { 870, 0.12, 0.04 } }, 1, 0.04, rng)
  seq(b, { 76, 83 }, 0.1, L.TRI, 0.3, 0.1, 0.5)
  return b, { peak = -8, fadeOut = 0.05, len = 0.9 }
end

-- Referee and race events -----------------------------------------------------------------------------------------
B.red_flag = function(rng)
  local b = L.buf(1.4)
  -- flag flutter
  local fl = L.svf(L.noise(rng, 0.4), 900, 1.0, "band")
  L.mix(b, L.mulEnv(fl, function(t) return (0.5 + 0.5 * sin(TAU * 16 * t)) * L.ahr(t, 0.02, 0.2, 0.15) end), 0, 1.2)
  -- low descending horn
  local h = L.buf(0.9)
  for _, m in ipairs({ 0, 7 }) do
    local n = L.tone(0.9, function(t) return note(52 + m) * (1 - 0.1 * t / 0.9) end, L.SAW, function(t)
      return L.ahr(t, 0.04, 0.6, 0.26)
    end, { rate = 5, depth = 0.003, delay = 0.2 })
    L.mix(h, n, 0, 0.6)
  end
  L.mix(b, L.lp(h, 1800, 1), 0.28, 1)
  return L.reverb(b, 0.25, 0.14, 0.7), { peak = -6, fadeOut = 0.15, len = 1.2 }
end

B.restart_horn = function(rng)
  local b = L.buf(1.1)
  for k = 0, 1 do
    local blast = L.buf(0.3)
    for _, m in ipairs({ 72, 76 }) do
      L.mix(blast, L.tone(0.3, note(m), L.SAW, function(t) return L.ahr(t, 0.015, 0.2, 0.07) end), 0, 0.55)
    end
    L.mix(blast, L.burst(rng, 0.05, 0.015, 600, 2500), 0, 0.4)
    L.mix(b, L.lp(blast, 3000, 1), k * 0.44, 1)
  end
  return L.reverb(b, 0.2, 0.14, 0.7), { peak = -6, fadeOut = 0.1, len = 1.1 }
end

local function whistle(rng, dur, f)
  local n = L.tone(dur, function(t) return f * (1 + 0.012 * sin(TAU * 26 * t)) end, { { 1, 1 }, { 2, 0.12 } }, function(t)
    return L.ahr(t, 0.012, dur - 0.04, 0.03) * (0.82 + 0.18 * sin(TAU * 26 * t))
  end)
  local breath = L.svf(L.noise(rng, dur), f, 6, "band")
  for i = 1, #n do n[i] = n[i] + breath[i] * 0.5 * L.ahr((i - 1) / R, 0.01, dur - 0.04, 0.03) end
  return n
end

B.warning = function(rng)
  local b = L.buf(0.65)
  L.mix(b, whistle(rng, 0.14, 2650), 0, 1)
  L.mix(b, whistle(rng, 0.34, 2650), 0.2, 1)
  return b, { peak = -6, fadeOut = 0.04 }
end

B.penalty = function()
  local b = L.buf(0.8)
  for k = 0, 1 do
    local f0 = (k == 0) and 233 or 185
    local n = L.tone(0.3, function(t) return f0 * (1 - 0.15 * t / 0.3) end, L.SQUARE, function(t) return L.ahr(t, 0.005, 0.22, 0.07) end)
    L.mix(b, L.lp(n, 1700, 1), k * 0.34, 1)
  end
  L.mix(b, L.thump(0.15, 90, 50, 0.04, 0.05), 0, 0.5)
  return L.reverb(b, 0.12, 0.1, 0.5), { peak = -6, fadeOut = 0.05 }
end

B.excluded = function(rng)
  local b = L.buf(1.3)
  local freqs = { 330, 277, 233 }
  for k, f in ipairs(freqs) do
    local n = L.tone(0.28, function(t) return f * (1 - 0.12 * t / 0.28) end, L.SAW, function(t) return L.ahr(t, 0.005, 0.2, 0.07) end)
    L.mix(b, L.lp(n, 1900, 1), (k - 1) * 0.3, 1)
  end
  local last = L.tone(0.4, 110, L.SAW, function(t) return L.ahr(t, 0.005, 0.25, 0.14) end)
  L.mix(b, L.lp(last, 900, 1), 0.92, 1.1)
  L.mix(b, L.thump(0.3, 100, 45, 0.05, 0.1), 0.92, 0.9)
  L.mix(b, L.burst(rng, 0.03, 0.006, 1200, nil), 0.92, 0.4)
  return L.reverb(b, 0.25, 0.14, 0.7), { peak = -6, fadeOut = 0.12, len = 1.4 }
end

B.bell_lastlap = function(rng)
  local b = L.buf(2.6)
  local base = 780
  local ratios = { 0.5, 1, 1.19, 1.5, 2, 2.4, 3, 4.07 }
  local taus = { 1.4, 1.2, 0.9, 0.7, 0.45, 0.3, 0.2, 0.12 }
  local amps = { 0.5, 1, 0.7, 0.5, 0.45, 0.3, 0.2, 0.1 }
  local modes = {}
  for i, r in ipairs(ratios) do modes[i] = { base * r, amps[i], taus[i] } end
  for k = 0, 5 do
    local t0 = k * 0.21
    L.modes(b, t0, modes, 0.55 * (k == 5 and 1.1 or 0.85), 0.006, rng)
    L.mix(b, L.burst(rng, 0.01, 0.002, 2500, nil), t0, 0.3)
  end
  return L.reverb(b, 0.4, 0.16, 0.9), { peak = -6, fadeOut = 0.4, len = 2.0 }
end

B.finish_pass = function(rng)
  local b = L.buf(0.6)
  local w = L.svf(L.noise(rng, 0.4), function(t) return 600 + 2600 * sin(pi * t / 0.4) end, 1.5, "band")
  L.mix(b, L.mulEnv(w, function(t) return sin(pi * t / 0.4) ^ 2 end), 0, 0.8)
  seq(b, { 88, 93 }, 0.09, { { 1, 1 }, { 2, 0.25 }, { 3, 0.1 } }, 0.3, 0.08, 0.7)
  return DSP.echo(b, L.len(0.1), 0.25, 0.25, 0.6), { peak = -8, fadeOut = 0.05, len = 0.55 }
end

B.chequered = function(rng)
  local b = L.buf(2.0)
  -- flag flutter
  local fl = L.svf(L.noise(rng, 0.7), function(t) return 800 + 600 * sin(TAU * 4 * t) end, 0.9, "band")
  L.mix(b, L.mulEnv(fl, function(t) return (0.4 + 0.6 * (0.5 + 0.5 * sin(TAU * 11 * t))) * L.ahr(t, 0.03, 0.4, 0.25) end), 0, 1.0)
  -- two brass stabs: G major, then C major held
  local function stab(t0, notes, dur, gain)
    local c = L.buf(dur)
    for _, m in ipairs(notes) do
      L.mix(c, L.tone(dur, note(m), L.SAW, function(t) return L.ahr(t, 0.012, dur * 0.55, dur * 0.45) end, { rate = 5.2, depth = 0.003, delay = 0.2 }), 0, 0.3)
    end
    L.mix(b, L.lp(c, 3800, 1), t0, gain)
  end
  stab(0.12, { 55, 62, 67, 71 }, 0.3, 0.8)
  stab(0.5, { 60, 67, 72, 76 }, 1.2, 1.0)
  L.mix(b, L.thump(0.3, 110, 50, 0.05, 0.1), 0.5, 0.7)
  return L.reverb(b, 0.4, 0.18, 1.0), { peak = -6, fadeOut = 0.35, len = 1.8 }
end

-- Module ----------------------------------------------------------------------------------------------------------
local M = {}

local function entries()
  local out = {}
  for _, f in ipairs(Catalog.allFiles()) do
    if f.group == "sfx" then out[#out + 1] = f end
  end
  return out
end

-- Build one catalogue file by id (also used by the tests for cheap determinism checks).
function M.build(fileId)
  local cue, v = fileId, 1
  local base, num = fileId:match("^(.-)_(%d+)$")
  if base and B[base] then cue, v = base, tonumber(num) end
  local fn = assert(B[cue], "no sfx generator for " .. fileId)
  local rng = L.rngFor(fileId, 101)
  local samples, fin, loop = fn(rng, v)
  fin = fin or {}
  L.finish(samples, fin)
  return L.item(fileId, samples, { generator = "sfx." .. cue, seed = L.hash(fileId) + 101, variant = v }, loop)
end

function M.ids()
  local out = {}
  for _, f in ipairs(entries()) do out[#out + 1] = f.id end
  return out
end

M.generators = B

return setmetatable(M, { __call = function(_, _) -- baker entry: ctx is not needed, the rate is fixed by sfxlib
  local items = {}
  for _, id in ipairs(M.ids()) do items[#items + 1] = M.build(id) end
  return items
end })
