-- Engine baker (group "engine"): a physical-ish pulse-train model of a 500 cc methanol single-cylinder speedway
-- motorcycle with an open megaphone pipe, rendered offline into loops and one-shots. Pure Lua 5.1, deterministic.
--
-- The sound of the machine (and what this file models):
--   * a four-stroke single fires once per two crank turns: firing rate = rpm / 120 Hz (3000 rpm = 25 Hz). Each
--     firing is an exhaust blow-down: a sharp crack (broadband burst with a fast attack and a few ms of decay) on top
--     of a low-frequency pressure thump, both excited into the open pipe;
--   * the pipe rings: parallel resonances (the pipe's modes) plus two reflections off the open end (inverted, which
--     gives the hollow "megaphone" colour and the negative undershoot after the crack); a hard asymmetric saturator
--     adds the even harmonics and the bark;
--   * rasp = per-pulse randomness: every pulse has its own noise texture, a small amplitude and timing jitter
--     (large and lopey at idle, tight near the limiter, with an occasional weak pulse at idle);
--   * extras: a small intake chug between the pulses, a valvetrain tick, and gear/cam-chain whine that is an exact
--     integer multiple of the pulse rate (so it stays periodic in the loop and scales with the pitch);
--   * ON layer = firing under load; OFF layer = overrun (closed throttle): weak dull compression pulses, a hot pipe
--     crackling and popping (random pops placed after the pulses, micro-clicks).
--
-- Loops: for each character ("tight", "deep") and rpm anchor (src/audio/catalog.lua), K firing pulses fill a loop of
-- exactly L samples (22.05 kHz), so loop length = a whole number of pulses; the signal is synthesised circularly
-- (pulse tails wrap around into the beginning, every filter runs to its periodic steady state), so there is no seam.
-- ON and OFF of one anchor share length, pulse positions and jitter (phase locked by construction).
--
-- Tuning knobs are in the P table below. Regenerate: luajit tools/audio/bake.lua engine
local Catalog = require("src.audio.catalog")
local Analysis = require("tools.audio.analysis")

local exp, sin, floor, max, min, sqrt = math.exp, math.sin, math.floor, math.max, math.min, math.sqrt

local P = {
  osr = 44100,           -- internal rate (decimated by 2 to the shipped 22.05 kHz)
  seed = 5001,
  -- Pulses per loop for each anchor (loop length = K / (rpm / 120) seconds, about 0.8 to 1.05 s).
  pulses = { [2200] = 19, [3200] = 27, [4600] = 36, [6400] = 48, [8400] = 60, [10400] = 70 },
  -- Two engine characters; riders alternate between them (src/audio/engine_model.lua), on top of a detune.
  characters = {
    tight = { -- crisp and high: a shorter pipe, hard crack
      click = 0.22, thumpF = 98, thumpTau = 0.0095, thumpAmp = 0.8,
      mid = { amp = 1.7, tau = 0.0048, lp = 1200, hp = 120 },
      hi = { amp = 0.8, tau = 0.0012, lp = 5200, hp = 1100 },
      modes = { { 188, 11, 0.9 }, { 505, 12, 0.8 }, { 1180, 12, 0.6 }, { 2300, 9, 0.35 } },
      echoes = { { 0.0021, -0.34 }, { 0.0047, 0.14 } },
      drive = 2.0, bias = 0.18, presence = 2.5, body = -2.0, whine = 1.0,
      -- octave-band shape (50-100 ... 3200-6400 Hz, dB re the 100-200 Hz band) at idle, and how it moves by the limiter
      shape = { -6, 0, -1.5, -3.5, -5.5, -8.5, -16 }, shapeTop = { -3, -1, 0, 1, 2, 3, 3 },
    },
    deep = { -- fat and low: a long pipe, big boom, softer crack
      click = 0.18, thumpF = 66, thumpTau = 0.0150, thumpAmp = 0.9,
      mid = { amp = 1.4, tau = 0.0065, lp = 900, hp = 90 },
      hi = { amp = 0.55, tau = 0.0016, lp = 3800, hp = 700 },
      modes = { { 121, 9, 0.9 }, { 332, 11, 0.8 }, { 790, 11, 0.6 }, { 1650, 9, 0.3 } },
      echoes = { { 0.0029, -0.38 }, { 0.0063, 0.18 } },
      drive = 1.9, bias = 0.22, presence = 0.0, body = 1.0, whine = 0.8,
      shape = { -1, 0, -4.5, -7.5, -10.5, -14.5, -22 }, shapeTop = { -2, 0, 2, 3, 3, 3, 3 },
    },
  },
  offShapeDelta = { 2, 3, 1, -1, -3, -6, -8 }, -- the overrun is duller and boomier than the firing sound
  limitKnee = 0.30,      -- soft limiter knee as a share of the loop's peak (see softLimit)
  loopRmsDb = -15,       -- ON loops are normalised to this RMS (dBFS) unless the peak limit bites first
  peakLimitDb = -1.5,
  offRelDb = -4,        -- OFF loops sit this far below the ON loops
}

return function(ctx)
  local DSP = ctx.DSP
  local RATE = ctx.rate                 -- 22050
  local OSR = P.osr
  local DEC = OSR / RATE                -- 2
  assert(DEC == 2, "the engine baker decimates exactly by 2")

  local TAU = DSP.TAU

  ----------------------------------------------------------------------------------------------------
  -- excitation: pulses written into a (possibly circular) buffer
  ----------------------------------------------------------------------------------------------------
  local function addAt(E, N, circular, idx, v)
    if circular then
      idx = (idx - 1) % N + 1
      E[idx] = E[idx] + v
    elseif idx >= 1 and idx <= N then
      E[idx] = E[idx] + v
    end
  end

  -- band-limited noise burst with a fast attack and an exponential decay; hpHz = 0 means no highpass
  local function noiseBurst(E, N, circular, rng, i0, amp, tauSec, lpHz, hpHz)
    local tau = tauSec * OSR
    local aL = 1 - exp(-TAU * lpHz / OSR)
    local aH = hpHz > 0 and (1 - exp(-TAU * hpHz / OSR)) or 1
    local tauA = 0.00015 * OSR
    local lp, hl = 0, 0
    for i = 0, floor(tau * 7) do
      lp = lp + aL * (rng:noise() - lp)
      hl = hl + aH * (lp - hl)
      local v = hpHz > 0 and (lp - hl) or lp
      addAt(E, N, circular, i0 + i, v * (1 - exp(-i / tauA)) * exp(-i / tau) * amp)
    end
  end

  -- one exhaust pulse at sample position pos (float): low thump + mid body noise + high crack noise + click
  local function addPulse(E, N, circular, rng, pos, amp, ch, x, kind)
    local i0 = floor(pos)
    local frac = pos - i0
    local off = kind == "off"
    local m, h = ch.mid, ch.hi
    -- mid: the body of the bark; shorter and louder with rpm
    noiseBurst(E, N, circular, rng, i0, m.amp * amp * (0.8 + 0.5 * x) * (off and 0.8 or 1), m.tau * (1 - 0.35 * x), m.lp, m.hp)
    -- high: the crack / rasp (per-pulse texture); almost absent in the overrun
    noiseBurst(E, N, circular, rng, i0, h.amp * amp * (0.7 + 0.7 * x) * (off and 0.12 or 1), h.tau * (1 - 0.3 * x), h.lp, h.hp)
    -- thump: damped sine with a downward chirp; decay shortens with rpm so the pulses stay separate
    local tt = ch.thumpTau * (1 - 0.55 * x) * OSR
    local tAmp = ch.thumpAmp * amp * (1 - 0.35 * x)
    local ph = 0
    for i = 0, floor(tt * 6) do
      local t = i / OSR
      ph = ph + ch.thumpF * (1 + 0.55 * exp(-t / 0.007)) / OSR
      addAt(E, N, circular, i0 + i, sin(TAU * ph) * (1 - exp(-i / (0.0006 * OSR))) * exp(-i / tt) * tAmp)
    end
    -- the click: a very short bipolar spike (the "hard" attack)
    local c = ch.click * amp * (off and 0.15 or 1) * (0.7 + 0.5 * x)
    addAt(E, N, circular, i0, c * (1 - frac))
    addAt(E, N, circular, i0 + 1, c * (1 - frac) * -0.6 + c * frac)
    addAt(E, N, circular, i0 + 2, c * frac * -0.6 + c * 0.25)
    addAt(E, N, circular, i0 + 3, -c * 0.2)
  end

  -- intake chug (low, soft, between the pulses) and a valvetrain tick
  local function addIntake(E, N, circular, rng, pos, amp)
    local lp, a = 0, 1 - exp(-TAU * 420 / OSR)
    local tau = 0.0042 * OSR
    for i = 0, floor(tau * 5) do
      lp = lp + a * (rng:noise() - lp)
      local env = (1 - exp(-i / (0.0012 * OSR))) * exp(-i / tau)
      addAt(E, N, circular, floor(pos) + i, lp * env * amp * 3.0)
    end
  end
  local function addTick(E, N, circular, rng, pos, amp)
    local hp, prev = 0, 0
    for i = 0, floor(0.0016 * OSR) do
      local n = rng:noise()
      hp = 0.82 * (hp + n - prev)
      prev = n
      local env = exp(-i / (0.0004 * OSR))
      addAt(E, N, circular, floor(pos) + i, hp * env * amp)
    end
  end

  -- a pop in the overrun: a harder, brighter, unrelated-to-the-pulse bang
  local function addPop(E, N, circular, rng, pos, amp, ch)
    local tau = 0.0016 * OSR
    local hp, prev = 0, 0
    for i = 0, floor(tau * 7) do
      local n = rng:noise()
      hp = 0.7 * (hp + n - prev)
      prev = n
      local env = (1 - exp(-i / (0.00012 * OSR))) * exp(-i / tau)
      addAt(E, N, circular, floor(pos) + i, (hp * 0.9 + n * 0.25) * env * amp * 1.6)
    end
    local ph = 0
    for i = 0, floor(0.012 * OSR) do
      ph = ph + (ch.thumpF * 2.2 * (1 + 0.5 * exp(-i / (0.004 * OSR)))) / OSR
      addAt(E, N, circular, floor(pos) + i, sin(TAU * ph) * exp(-i / (0.004 * OSR)) * amp * 0.55)
    end
  end

  local function addCrackle(E, N, circular, rng, perSecond, amp, seconds)
    local n = floor(perSecond * seconds)
    for _ = 1, n do
      local pos = rng:range(1, N)
      local a = amp * (0.15 + rng:next() ^ 3 * 0.85) * (rng:next() < 0.5 and -1 or 1)
      local tau = rng:range(0.15, 0.5) / 1000 * OSR
      for i = 0, floor(tau * 5) do addAt(E, N, circular, floor(pos) + i, a * exp(-i / tau) * (1 - 0.5 * (i % 2))) end
    end
  end

  ----------------------------------------------------------------------------------------------------
  -- the pipe and the output chain, run over a buffer already in its steady-state layout
  ----------------------------------------------------------------------------------------------------
  local function biquadRun(b, kind, f, q, g)
    local flt = DSP.biquad(kind, OSR, f, q, g)
    local p = flt.process
    for i = 1, #b do b[i] = p(b[i]) end
  end

  local function satur(b, drive, bias)
    local e0 = exp(2 * bias)
    local base = (e0 - 1) / (e0 + 1)
    -- slope at the origin of tanh(d*x+bias) is d*(1-tanh(bias)^2): divide it out so the small-signal gain is 1
    local slope = drive * (1 - base * base)
    for i = 1, #b do
      local x = b[i] * drive + bias
      local e = exp(2 * max(-30, min(30, x)))
      b[i] = ((e - 1) / (e + 1) - base) / slope
    end
  end

  local function pipe(y, ch)
    local n = #y
    local out = {}
    for i = 1, n do out[i] = y[i] end
    for _, m in ipairs(ch.modes) do
      local t = {}
      for i = 1, n do t[i] = y[i] end
      biquadRun(t, "bandpass", m[1], m[2])
      local g = m[3]
      for i = 1, n do out[i] = out[i] + t[i] * g end
    end
    -- reflections off the open end of the megaphone (inverted first echo)
    local ref = {}
    for i = 1, n do ref[i] = out[i] end
    for _, e in ipairs(ch.echoes) do
      local d = floor(e[1] * OSR)
      local gain = e[2]
      for i = d + 1, n do ref[i] = ref[i] + gain * out[i - d] end
    end
    return ref
  end

  -- shared tail: saturation, EQ, whine (integer multiples of the pulse rate), decimation
  local function finish(y, ch, o)
    satur(y, ch.drive * o.driveScale, ch.bias)
    biquadRun(y, "highpass", 52, 0.7071)
    biquadRun(y, "highpass", 52, 0.7071)
    biquadRun(y, "lowpass", o.lpHz, 0.7071)
    biquadRun(y, "lowpass", o.lpHz, 0.7071)
    biquadRun(y, "peak", 1700, 0.9, ch.presence)
    biquadRun(y, "lowshelf", 160, 0.8, ch.body)
    if o.whine then
      local base = o.whine.pulseHz -- Hz of the loop's pulse rate (exact, from L and K)
      for _, w in ipairs(o.whine.list) do
        local f = base * w.mult
        local ph0 = w.phase
        for i = 1, #y do
          local t = (i - 1) / OSR
          local am = 1 + 0.35 * sin(TAU * base * t + w.am)
          y[i] = y[i] + sin(TAU * f * t + ph0) * w.amp * am
        end
      end
    end
    biquadRun(y, "lowpass", 8800, 0.7071) -- anti-alias before the decimation
    biquadRun(y, "lowpass", 8800, 0.7071)
    return y
  end

  ----------------------------------------------------------------------------------------------------
  -- loops
  ----------------------------------------------------------------------------------------------------
  local function pulsePlan(rng, K, N, x)
    -- pulse positions (internal samples, 0-based) and amplitudes, jittered; identical for ON and OFF
    local plan = {}
    local per = N / K
    local timeJit = (0.030 - 0.026 * x) * per         -- fraction of a period: lopey at idle, tight at the top
    local ampJit = 0.22 - 0.16 * x
    for k = 0, K - 1 do
      local pos = k * per + rng:noise() * timeJit * (k == 0 and 0 or 1)
      local a = 1 + rng:noise() * ampJit
      local weak = (x < 0.2 and rng:next() < 0.10 * (1 - x / 0.2)) and 0.4 or 1
      plan[#plan + 1] = { pos = pos + 1, amp = a * weak, k = k }
    end
    return plan
  end

  -- Octave-band shape matching, done circularly on the finished loop: measure the band energies, then correct them
  -- with peaking filters towards the character's target shape. The pulse timing and the per-pulse texture stay as
  -- synthesised; only the long-term spectral balance is steered (and kept consistent from anchor to anchor).
  local BAND_EDGES = { 50, 100, 200, 400, 800, 1600, 3200, 6400 }
  local BAND_FC = {}
  for b = 1, #BAND_EDGES - 1 do BAND_FC[b] = sqrt(BAND_EDGES[b] * BAND_EDGES[b + 1]) end
  local function shapeOf(x)
    local db = Analysis.bands(x, RATE, BAND_EDGES)
    local out = {}
    for b = 1, #BAND_FC do out[b] = db[b] - db[2] end -- the 100-200 Hz band is the reference
    return out
  end
  local function matchShape(x, target)
    local L = #x
    for _ = 1, 2 do
      local cur = shapeOf(x)
      local buf = {}
      for c = 0, 2 do for i = 1, L do buf[c * L + i] = x[i] end end
      for b = 1, #BAND_FC do
        if b ~= 2 then
          local g = max(-14, min(14, (target[b] - cur[b]) * 0.85))
          local flt = DSP.biquad("peak", RATE, BAND_FC[b], 1.1, g)
          local p = flt.process
          for i = 1, #buf do buf[i] = p(buf[i]) end
        end
      end
      for i = 1, L do x[i] = buf[L + i] end
    end
  end

  -- Soft limiter on the finished loop: keeps the crest factor of the pulse peaks in check (the mix has no limiter of
  -- its own), so the loops can be louder in RMS for the same peak. Knee at `kneeDb` below the RMS-normalised level.
  local function softLimit(y, knee)
    local pk = DSP.peak(y)
    local t = pk * knee
    for i = 1, #y do
      local v = y[i]
      local a = v < 0 and -v or v
      if a > t then
        a = t + (pk - t) * 0.6 * (1 - exp(-(a - t) / ((pk - t) * 0.6)))
        y[i] = v < 0 and -a or a
      end
    end
  end

  local function normaliseTo(y, rmsDb, peakDb)
    local pk, rms = DSP.peak(y), DSP.rms(y)
    local g = min(DSP.fromDb(rmsDb) / max(rms, 1e-9), DSP.fromDb(peakDb) / max(pk, 1e-9))
    DSP.scale(y, g)
    return g
  end

  local function renderLoop(chName, anchor, layer, seed, gainRef)
    local ch = P.characters[chName]
    local K = P.pulses[anchor]
    local pulseHz = anchor / 120
    local L = floor(K * RATE / pulseHz + 0.5)                -- loop length at 22.05 kHz
    local N = L * DEC                                         -- ... and internal
    local x = (anchor - 2200) / (10400 - 2200)
    local rng = DSP.rng(seed)
    local plan = pulsePlan(rng, K, N, x)
    local nrng = DSP.rng(seed * 3 + (layer == "on" and 1 or 2)) -- texture noise differs between layers
    local E = {}
    for i = 1, N do E[i] = 0 end
    local per = N / K
    for _, p in ipairs(plan) do
      if layer == "on" then
        addPulse(E, N, true, nrng, p.pos, p.amp, ch, x, "on")
        -- intake chug about 0.55 of a cycle later, valvetrain tick shortly after the pulse
        addIntake(E, N, true, nrng, p.pos + per * 0.52, 0.10 + 0.05 * (1 - x))
        addTick(E, N, true, nrng, p.pos + per * 0.20, 0.035 + 0.02 * (1 - x))
      else
        addPulse(E, N, true, nrng, p.pos, p.amp * (0.42 - 0.08 * x), ch, x, "off")
        addIntake(E, N, true, nrng, p.pos + per * 0.52, 0.06)
        addTick(E, N, true, nrng, p.pos + per * 0.20, 0.03)
      end
    end
    if layer == "off" then
      -- overrun: pops after some pulses (more of them as the pipe gets hotter at higher rpm) and fine crackle
      local popRng = DSP.rng(seed * 5 + 7)
      local pops = 0
      for _, p in ipairs(plan) do
        if popRng:next() < 0.10 + 0.22 * x then
          addPop(E, N, true, popRng, p.pos + per * popRng:range(0.18, 0.80), popRng:range(0.45, 1.0) * (0.5 + 0.4 * x), ch)
          pops = pops + 1
        end
      end
      addCrackle(E, N, true, popRng, 40 + 90 * x, 0.14 + 0.10 * x, N / OSR)
    end

    -- circular steady state: three copies, process, keep the last
    local B = {}
    for c = 0, 2 do
      for i = 1, N do B[c * N + i] = E[i] end
    end
    local y = pipe(B, ch)
    local whine
    if layer == "on" or layer == "off" then
      local wl = layer == "on" and 1.0 or 0.6
      whine = { pulseHz = K * OSR / N, list = {
        { mult = 36, amp = (0.004 + 0.016 * x) * ch.whine * wl, phase = 0.3, am = 0.0 },
        { mult = 14, amp = (0.003 + 0.010 * x) * ch.whine * wl, phase = 1.1, am = 2.0 },
      } }
    end
    y = finish(y, ch, { driveScale = layer == "on" and 1.0 or 0.8, lpHz = layer == "on" and 5400 or 4300, whine = whine })
    local out = {}
    for i = 1, L do out[i] = y[2 * N + 2 * i - 1] end         -- last copy, every second sample
    -- remove any DC left from asymmetric saturation
    local mean = 0
    for i = 1, L do mean = mean + out[i] end
    mean = mean / L
    for i = 1, L do out[i] = out[i] - mean end
    local target = {}
    for b = 1, #BAND_FC do
      target[b] = ch.shape[b] + x * ch.shapeTop[b] + (layer == "off" and P.offShapeDelta[b] or 0)
    end
    matchShape(out, target)
    softLimit(out, P.limitKnee)
    if layer == "on" then
      gainRef.v = normaliseTo(out, P.loopRmsDb, P.peakLimitDb)
    else
      normaliseTo(out, P.loopRmsDb + P.offRelDb, P.peakLimitDb)
    end
    return out, { pulses = K, rpm = 120 * K * RATE / L, anchor = anchor }
  end

  ----------------------------------------------------------------------------------------------------
  -- one-shots: pulse trains from an rpm curve (not circular)
  ----------------------------------------------------------------------------------------------------
  -- spec.rpm(t) -> rpm (0 = not firing); spec.amp(t) -> 0..1; spec.skip(k, t) -> true to cut a firing
  local function renderShot(chName, seed, dur, spec)
    local ch = P.characters[chName]
    local N = floor(dur * OSR)
    local rng = DSP.rng(seed)
    local nrng = DSP.rng(seed * 3 + 1)
    local E = {}
    for i = 1, N do E[i] = 0 end
    local phase, k = 0, 0
    local nextFire = spec.first or 0.004
    local t = 0
    local step = 1 / OSR
    local lastFire = nil
    while t < dur do
      local rpm = spec.rpm(t)
      if rpm > 0 then
        phase = phase + rpm / 120 * step
        if phase >= 1 and t >= nextFire then
          phase = phase - 1
          k = k + 1
          local x = max(0, min(1, (rpm - 2200) / 8200))
          local a = spec.amp(t) * (1 + rng:noise() * (0.2 - 0.12 * x))
          local mode = spec.mode and spec.mode(k, t) or "on"
          if mode ~= "cut" then
            addPulse(E, N, false, nrng, t * OSR + 1, a * (mode == "off" and 0.3 or 1), ch, x, mode)
            if mode == "off" and spec.pops and rng:next() < spec.pops then
              addPop(E, N, false, rng, t * OSR + 1 + (0.2 + 0.5 * rng:next()) * OSR * 120 / rpm, 0.7 * a, ch)
            end
            if mode == "on" then addIntake(E, N, false, nrng, t * OSR + 1 + OSR * 60 / rpm * 1.04, 0.12 * a) end
          end
          lastFire = t
        end
      end
      t = t + step
    end
    if spec.after then spec.after(E, N, rng, ch, addPop, addCrackle) end
    local y = pipe(E, ch)
    y = finish(y, ch, { driveScale = 1.0, lpHz = 5600 })
    local out = {}
    local L = floor(N / DEC)
    for i = 1, L do out[i] = y[2 * i - 1] end
    DSP.fade(out, 24, floor(0.02 * RATE))
    local mean = 0
    for i = 1, L do mean = mean + out[i] end
    mean = mean / L
    for i = 1, L do out[i] = out[i] - mean end
    DSP.fade(out, 24, floor(0.02 * RATE))
    return out, lastFire
  end

  local function ramp(t, a, b, t0, t1)
    if t <= t0 then return a elseif t >= t1 then return b end
    return a + (b - a) * (t - t0) / (t1 - t0)
  end

  local function oneShots()
    local items = {}
    local function add(id, samples, meta)
      local pk = DSP.peak(samples)
      if pk > 0 then DSP.scale(samples, DSP.fromDb(-2.0) / pk) end
      items[#items + 1] = { id = id, samples = samples, rate = RATE, meta = meta }
    end
    -- launch_bark_1/2: the clutch is dumped at 8k / 9.5k rpm: a hard crack, rpm sag as the bike takes the load, and
    -- a surge back up as the rear tyre spins
    local launches = { { 8300, 6100 }, { 9600, 7000 } }
    for v = 1, 2 do
      local r0, r1 = launches[v][1], launches[v][2]
      local s = renderShot(v == 1 and "tight" or "deep", P.seed + 900 + v, 0.55, {
        rpm = function(t)
          if t < 0.07 then return ramp(t, r0, r1, 0, 0.07) end
          return ramp(t, r1, r0 * 1.04, 0.07, 0.5)
        end,
        amp = function(t) return 1.0 + 0.5 * exp(-t / 0.05) end,
        first = 0.002,
        after = function(E, N, rng, ch, addPop2)
          -- clutch slap / chain snatch: one low thud right at the start
          for i = 0, 700 do E[3 + i] = E[3 + i] + sin(TAU * 52 * i / OSR) * exp(-i / 260) * 0.8 end
          addPop2(E, N, false, rng, 0.2 * OSR, 0.35, ch)
        end,
      })
      add("launch_bark_" .. v, s, { generator = "engine.oneshot", seed = P.seed + 900 + v })
    end
    -- stall: the engine dies: rpm decays, amplitude falls, firing becomes irregular, last pulses are misfires
    local s = renderShot("deep", P.seed + 950, 0.9, {
      rpm = function(t) return max(0, ramp(t, 4600, 700, 0, 0.62)) end,
      amp = function(t) return max(0.25, 1.0 - t * 1.05) end,
      mode = function(k, t) if t > 0.45 and k % 2 == 0 then return "off" end return "on" end,
      pops = 0.5,
      first = 0.004,
    })
    add("stall", s, { generator = "engine.oneshot", seed = P.seed + 950 })
    -- restart_bark: kick-over/bump-start: sparse irregular firings that catch and settle at idle
    local sr = renderShot("tight", P.seed + 960, 0.85, {
      rpm = function(t)
        if t < 0.25 then return ramp(t, 520, 900, 0, 0.25) end
        if t < 0.55 then return ramp(t, 900, 5200, 0.25, 0.55) end
        return ramp(t, 5200, 2400, 0.55, 0.85)
      end,
      amp = function(t) return ramp(t, 0.35, 1.0, 0, 0.5) end,
      mode = function(k, t) if t < 0.2 and k % 3 == 2 then return "off" end return "on" end,
      pops = 0.7,
      first = 0.01,
    })
    add("restart_bark", sr, { generator = "engine.oneshot", seed = P.seed + 960 })
    -- limiter_stutter: ignition cut at the rev limit: a firing pattern with gaps and pops
    local ls = renderShot("tight", P.seed + 970, 0.32, {
      rpm = function(t) return 10300 + 300 * sin(TAU * 11 * t) end,
      amp = function() return 1.0 end,
      mode = function(k) local m = k % 7; if m == 3 or m == 4 or m == 5 then return "cut" elseif m == 6 then return "off" end return "on" end,
      pops = 0.9,
      first = 0.002,
    })
    add("limiter_stutter", ls, { generator = "engine.oneshot", seed = P.seed + 970 })
    return items
  end

  ----------------------------------------------------------------------------------------------------
  local items = {}
  local E = Catalog.ENGINE
  for ci, chName in ipairs(E.characters) do
    for ai, anchor in ipairs(E.anchors) do
      local ref = { v = 1 }
      local seed = P.seed + ci * 101 + ai * 13
      for _, layer in ipairs({ "on", "off" }) do -- on first: it sets the reference gain for off
        local samples, info = renderLoop(chName, anchor, layer, seed, ref)
        items[#items + 1] = {
          id = Catalog.engineId(chName, anchor, layer), samples = samples, rate = RATE,
          loop = { first = 1, last = #samples },
          meta = { generator = "engine.loop", seed = seed, character = chName, layer = layer, anchor = anchor,
            pulses = info.pulses, rpm = info.rpm },
        }
      end
    end
  end
  for _, it in ipairs(oneShots()) do items[#items + 1] = it end
  return items
end
