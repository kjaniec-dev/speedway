-- Presentation timing helpers: easing, staggered reveals, count-ups, pulses. Pure Lua (no LOVE),
-- driven by a clock the caller supplies (screen time, or simulation ticks): never the simulation RNG.
local Tween = {}

local floor, sin = math.floor, math.sin

function Tween.clamp01(t)
  if t < 0 then return 0 elseif t > 1 then return 1 end
  return t
end

function Tween.lerp(a, b, t) return a + (b - a) * t end

function Tween.linear(t) return Tween.clamp01(t) end

function Tween.outCubic(t)
  t = Tween.clamp01(t)
  local u = 1 - t
  return 1 - u * u * u
end

function Tween.inOutQuad(t)
  t = Tween.clamp01(t)
  if t < 0.5 then return 2 * t * t end
  local u = -2 * t + 2
  return 1 - u * u / 2
end

-- Overshoots slightly and settles: a punchy arrival.
function Tween.outBack(t)
  t = Tween.clamp01(t)
  local c1, c3 = 1.35, 2.35
  local u = t - 1
  return 1 + c3 * u * u * u + c1 * u * u
end

-- Progress 0..1 of an animation that starts at `start` and lasts `dur`.
function Tween.progress(now, start, dur)
  if dur <= 0 then return now >= start and 1 or 0 end
  return Tween.clamp01((now - start) / dur)
end

-- Staggered reveal: item k (0-based) starts at k * gap; returns its eased 0..1 progress.
function Tween.stagger(now, k, gap, dur, ease)
  return (ease or Tween.outCubic)(Tween.progress(now, k * gap, dur))
end

-- Integer shown while counting from `from` to `to` over `dur` seconds starting at `start`.
function Tween.countUp(now, start, dur, from, to)
  local p = Tween.outCubic(Tween.progress(now, start, dur))
  return floor(from + (to - from) * p + 0.5)
end

-- 0..1 smooth pulse with the given period (seconds).
function Tween.pulse(now, period)
  return 0.5 + 0.5 * sin(now * 6.2831853 / period)
end

-- Square blink: true for `on` of every `period` seconds.
function Tween.blink(now, period, on)
  return (now % period) < (on or period / 2)
end

-- Banner envelope: grows in over `grow`, holds, fades over the last `fade` of `life` seconds.
-- Returns grow (0..1), alpha (0..1); both are 0 outside [0, life).
function Tween.envelope(age, life, grow, fade)
  if age < 0 or age >= life then return 0, 0 end
  local g = grow > 0 and Tween.clamp01(age / grow) or 1
  local a = 1
  if fade > 0 and age > life - fade then a = Tween.clamp01((life - age) / fade) end
  return g, a
end

-- Deterministic hash noise in [0,1) for decoration (confetti, sparkles). Not the simulation RNG.
function Tween.hash(n)
  local x = sin(n * 12.9898 + 78.233) * 43758.5453
  return x - floor(x)
end

return Tween
