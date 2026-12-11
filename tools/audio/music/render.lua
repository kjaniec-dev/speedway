-- Renders a composition spec (data, see title.lua) to 22.05 kHz samples. The spec lists parts (drums, bass, chug,
-- pad, arp, lead, lead2, stab); each part has named bar patterns and an order string (one character per bar).
-- Loops: the song is rendered a little past its end and the overhang is folded back onto the beginning, so notes
-- and delays that ring over the last barline ring into the first bar and the loop is seamless by construction.
-- Length = bars * 4 beats at the stated tempo, rounded to a whole sample.
local DSP = require("tools.audio.lib.dsp")
local Theory = require("tools.audio.music.theory")
local V = require("tools.audio.music.voices")
local Space = require("tools.audio.synth.sfxlib")

local R = {}
local SR = V.SR
local floor, exp, max, min = math.floor, math.exp, math.max, math.min

local function buf(n)
  local b = {}
  for i = 1, n do b[i] = 0 end
  return b
end

local function addAt(dst, src, start, gain)
  for i = 1, #src do
    local j = start + i
    if j > #dst then break end
    dst[j] = dst[j] + src[i] * gain
  end
end

local function bassRoot(pc) return Theory.inWindow(pc, 33) end   -- A1 .. G#2
local function guitarRoot(pc) return Theory.inWindow(pc, 40) end -- E2 .. D#3
local function padRoot(pc) return Theory.inWindow(pc, 52) end
local function arpRoot(pc) return Theory.inWindow(pc, 60) end

local function chordTone(chord, ch, rootMidi)
  if ch == "1" then return rootMidi
  elseif ch == "3" then return rootMidi + chord.intervals[2]
  elseif ch == "5" then return rootMidi + chord.intervals[3]
  elseif ch == "7" then return rootMidi + 10
  elseif ch == "8" then return rootMidi + 12
  elseif ch == "9" then return rootMidi + 12 + chord.intervals[2]
  elseif ch == "a" then return rootMidi + 12 + chord.intervals[3]
  elseif ch == "b" then return rootMidi + 24
  end
  error("bad chord tone '" .. ch .. "'")
end
local function eachBar(part, bars, fn)
  local order = Theory.parseOrder(part.order, bars)
  for bar = 1, bars do
    local key = order[bar]
    if key ~= "." then
      local pat = assert(part.pat[key], "unknown pattern '" .. key .. "' in part")
      fn(bar, pat)
    end
  end
end

-- Render a spec; returns samples (22.05 kHz), meta
function R.render(spec)
  local bpm, bars = spec.bpm, spec.bars
  local stepSec = 60 / bpm / 4
  local barSec = 16 * stepSec
  local n22 = floor(bars * barSec * 22050 + 0.5)
  local N = n22 * 2
  local tailRoom = floor((spec.tail or 3.0) * SR)
  local total = N + tailRoom
  local rng = DSP.rng(spec.seed)
  local function startOf(bar, step) return floor(((bar - 1) * 16 + step) * stepSec * SR) end
  local chords = {}
  assert(#spec.chords == bars, "need one chord per bar")
  for i, c in ipairs(spec.chords) do chords[i] = Theory.chord(c) end

  local bus = { gtr = buf(total), bass = buf(total), drums = buf(total), synth = buf(total), lead = buf(total) }
  local P = spec.parts
  local kickTimes = {}

  -- drums
  if P.drums then
    local pool = {}
    local function hit(kind, make, count)
      pool[kind] = pool[kind] or {}
      local p = pool[kind]
      if #p < count then p[#p + 1] = make() end
      return p[(#p > 0) and (rng:int(1, #p)) or 1]
    end
    local cache = {}
    for _, name in ipairs({ "kick", "snare", "clap", "hat", "ohat", "crash", "tom" }) do
      local part = P.drums[name]
      if part then eachBar(part, bars, function(bar, pat)
        local s = pat:gsub("%s", "")
        assert(#s == 16, "drum pattern needs 16 steps: " .. name)
        for i = 1, 16 do
          local ch = s:sub(i, i)
          if ch ~= "." then
            local vel = (ch == "X") and 1.0 or (ch == "g") and 0.4 or 0.82
            local start = startOf(bar, i - 1) + floor((rng:next() - 0.5) * 0.004 * SR * ((name == "kick") and 0 or 1))
            if start < 0 then start = 0 end
            local snd
            if name == "kick" then
              cache.kick = cache.kick or V.kick(rng, 1)
              snd = cache.kick
              kickTimes[#kickTimes + 1] = start
            elseif name == "snare" then snd = hit("snare", function() return V.snare(rng, 1) end, 3)
            elseif name == "clap" then snd = hit("clap", function() return V.clap(rng, 1) end, 3)
            elseif name == "hat" then snd = hit("hat", function() return V.hat(rng, false, 1) end, 5)
            elseif name == "ohat" then snd = hit("ohat", function() return V.hat(rng, true, 1) end, 3)
            elseif name == "crash" then snd = hit("crash", function() return V.crash(rng, 2.4) end, 2)
            elseif name == "tom" then
              local f = (ch == "h") and 230 or (ch == "m") and 165 or 115
              vel = 0.9
              snd = hit("tom" .. f, function() return V.tom(rng, f, 1) end, 1)
            else error("unknown drum " .. name) end
            addAt(bus.drums, snd, start, vel * (part.gain or 1))
          end
        end
      end) end
    end
  end
  for _, r in ipairs(spec.risers or {}) do
    local dur = r.bars * barSec
    addAt(bus.drums, V.riser(rng, dur), startOf(r.bar, 0), r.gain or 0.5)
  end

  -- bass
  if P.bass then
    eachBar(P.bass, bars, function(bar, pat)
      local ch = chords[bar]
      for _, e in ipairs(Theory.parseSteps(pat)) do
        local m = chordTone(ch, e.ch, bassRoot(ch.pc))
        local dur = e.len * stepSec * 0.92
        local note = V.bass(Theory.freq(m), dur, 0.8 + 0.2 * rng:next())
        addAt(bus.bass, note, startOf(bar, e.step), P.bass.gain or 1)
      end
    end)
  end

  -- rhythm guitar
  if P.chug then
    eachBar(P.chug, bars, function(bar, pat)
      local ch = chords[bar]
      for _, e in ipairs(Theory.parseSteps(pat)) do
        local root = guitarRoot(ch.pc)
        local muted = (e.ch == "x")
        local vel = 0.8 + 0.2 * rng:next()
        local note = V.chug(root, e.len * stepSec * 0.97, vel, muted, P.chug)
        addAt(bus.gtr, note, startOf(bar, e.step), (P.chug.gain or 1) * (muted and 1 or 0.9))
      end
    end)
  end

  -- pad
  if P.pad then
    eachBar(P.pad, bars, function(bar, pat)
      local ch = chords[bar]
      for _, e in ipairs(Theory.parseSteps(pat)) do
        local r = padRoot(ch.pc)
        local fs = { Theory.freq(r), Theory.freq(r + ch.intervals[2]), Theory.freq(r + ch.intervals[3]), Theory.freq(r + 12) }
        addAt(bus.synth, V.pad(fs, e.len * stepSec, 0.8), startOf(bar, e.step), P.pad.gain or 1)
      end
    end)
  end

  -- arpeggio
  if P.arp then
    eachBar(P.arp, bars, function(bar, pat)
      local ch = chords[bar]
      for _, e in ipairs(Theory.parseSteps(pat)) do
        local m = chordTone(ch, e.ch, arpRoot(ch.pc)) + (P.arp.shift or 0)
        addAt(bus.synth, V.pluck(Theory.freq(m), e.len * stepSec, 0.6 + 0.4 * rng:next()), startOf(bar, e.step), P.arp.gain or 1)
      end
    end)
  end

  -- chord stabs (synth brass)
  if P.stab then
    eachBar(P.stab, bars, function(bar, pat)
      local ch = chords[bar]
      for _, e in ipairs(Theory.parseSteps(pat)) do
        local r = padRoot(ch.pc) + (P.stab.shift or 0)
        local fs = { Theory.freq(r), Theory.freq(r + ch.intervals[2]), Theory.freq(r + ch.intervals[3]), Theory.freq(r + 12),
          Theory.freq(r + 12 + ch.intervals[2]) }
        addAt(bus.lead, V.brass(fs, e.len * stepSec, 0.9, { release = P.stab.release }), startOf(bar, e.step), P.stab.gain or 1)
      end
    end)
  end

  -- melodic parts
  for _, name in ipairs({ "lead", "lead2" }) do
    local part = P[name]
    if part then
      eachBar(part, bars, function(bar, pat)
        for _, e in ipairs(Theory.parseMelody(pat)) do
          local f = Theory.freq(e.midi + (part.shift or 0))
          local dur = e.len * stepSec * (part.legato or 0.95)
          local note
          if part.voice == "brass" then
            note = V.brass({ f, f * 1.0 }, dur, 0.9, { release = part.release })
          elseif part.voice == "pluck" then
            note = V.pluck(f, dur, 0.9)
          elseif part.voice == "bell" then
            note = V.bell(f, max(dur, 0.4))
          else
            note = V.guitar(f, dur, 0.85 + 0.15 * rng:next(), part)
          end
          addAt(part.bus == "synth" and bus.synth or bus.lead, note, startOf(bar, e.step), part.gain or 1)
        end
      end)
    end
  end

  -- sidechain-style pumping of pad/arp from the kick
  local duck = spec.duck
  if duck and #kickTimes > 0 then
    table.sort(kickTimes)
    local idx, last = 1, nil
    for i = 1, total do
      while kickTimes[idx] and kickTimes[idx] <= i do last = kickTimes[idx]; idx = idx + 1 end
      if last then
        local d = (i - last) / SR
        if d < duck.tau * 5 then bus.synth[i] = bus.synth[i] * (1 - duck.depth * exp(-d / duck.tau)) end
      end
    end
  end

  -- arp/pad delay: dotted eighth, damped
  if spec.delay then
    local d = floor(3 * stepSec * SR)
    local b, lp = bus.synth, 0
    for i = d + 1, total do
      lp = lp + 0.45 * (b[i - d] - lp)
      b[i] = b[i] + spec.delay.fb * lp
    end
  end

  -- sum
  local g = spec.mix
  local master = buf(total)
  for _, name in ipairs({ "gtr", "bass", "drums", "synth", "lead" }) do
    local b = bus[name]
    local gain = g[name] or 1
    for i = 1, total do master[i] = master[i] + b[i] * gain end
  end

  if spec.reverb then master = Space.reverb(master, 0, spec.reverb, 2.0) end

  -- fold the overhang onto the start (loops) or let it ring out and fade (jingles)
  local out = buf(N)
  if spec.kind == "loop" then
    for i = 1, N do out[i] = master[i] end
    for i = 1, tailRoom do
      local j = (i - 1) % N + 1
      out[j] = out[j] + master[N + i]
    end
  else
    for i = 1, N do out[i] = master[i] end
    local fadeN = floor((spec.fade or 0.25) * SR)
    for i = 1, fadeN do out[N - i + 1] = out[N - i + 1] * ((i - 1) / fadeN) ^ 1.5 end
  end

  -- master chain on a circularly padded copy so filter warm-up never touches the loop seam
  local pad = 3000
  local ext = buf(N + pad)
  if spec.kind == "loop" then
    for i = 1, pad do ext[i] = out[N - pad + i] end
  end
  for i = 1, N do ext[pad + i] = out[i] end
  V.svf(ext, 30, 0.7071, "high")
  if spec.carve then DSP.filter(ext, "peak", SR, spec.carve.f, spec.carve.q or 0.8, spec.carve.gainDb) end
  if spec.shelf then DSP.filter(ext, "highshelf", SR, spec.shelf.f, 0.7071, spec.shelf.gainDb) end
  -- loudness: normalise, saturate a little (cheap glue/limiting), normalise again
  local peak = 0
  for i = pad + 1, N + pad do peak = max(peak, math.abs(ext[i])) end
  local k = 0.9 / max(peak, 1e-9)
  local sat = spec.saturation or 1.5
  for i = 1, N + pad do ext[i] = V.tanhf(ext[i] * k * sat) end
  DSP.filter(ext, "lowpass", SR, 9500, 0.7071, nil, 3)
  local res = {}
  for i = 1, n22 do res[i] = ext[pad + 2 * i - 1] end
  DSP.normalize(res, spec.peak or -12)
  if spec.kind ~= "loop" then DSP.fade(res, 4, 8) end
  return res, {
    bpm = bpm, bars = bars, beats = bars * 4, seconds = n22 / 22050, stepSec = stepSec,
  }
end

return R
