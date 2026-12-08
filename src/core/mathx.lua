-- Small math helpers. Pure Lua 5.1, no LÖVE dependency.
local M = {}

local floor, sqrt, pi = math.floor, math.sqrt, math.pi
local TWO_PI = 2 * pi

M.TWO_PI = TWO_PI

function M.clamp(x, lo, hi)
  if x < lo then return lo end
  if x > hi then return hi end
  return x
end

function M.lerp(a, b, t)
  return a + (b - a) * t
end

function M.sign(x)
  if x > 0 then return 1 elseif x < 0 then return -1 end
  return 0
end

function M.smoothstep(e0, e1, x)
  local t = M.clamp((x - e0) / (e1 - e0), 0, 1)
  return t * t * (3 - 2 * t)
end

-- Move `x` towards `target` by at most `maxDelta`.
function M.approach(x, target, maxDelta)
  if x < target then
    x = x + maxDelta
    if x > target then x = target end
  elseif x > target then
    x = x - maxDelta
    if x < target then x = target end
  end
  return x
end

-- Wrap an angle to (-pi, pi].
function M.wrapAngle(a)
  a = a - TWO_PI * floor((a + pi) / TWO_PI)
  if a <= -pi then a = a + TWO_PI end
  return a
end

-- Positive modulo for floats.
function M.wrap(x, period)
  return x - period * floor(x / period)
end

function M.length(x, y)
  return sqrt(x * x + y * y)
end

-- Piecewise-linear interpolation over {{x, y}, ...} sorted by x.
function M.curve(points, x)
  local n = #points
  if x <= points[1][1] then return points[1][2] end
  if x >= points[n][1] then return points[n][2] end
  for i = 1, n - 1 do
    local a, b = points[i], points[i + 1]
    if x <= b[1] then
      return a[2] + (b[2] - a[2]) * (x - a[1]) / (b[1] - a[1])
    end
  end
  return points[n][2]
end

return M
