-- Track geometry built from a data definition (see tracks/*.lua).
--
-- The inner kerb is a convex polygon listed in racing order (counterclockwise, y up),
-- with every corner rounded by its own radius. This gives true straights and constant
-- radius bends, always closes, and supports asymmetric layouts (different radii, non
-- parallel straights, multi-corner bends). Track width is blended smoothly between
-- straight and bend widths.
--
-- Track space: s = distance along the inner kerb from the start line (0..length),
--              d = signed distance outward from the inner kerb (negative = infield),
--              u = d / width(s), 0 at the kerb and 1 at the outer fence.
-- Pure Lua 5.1; no LÖVE dependency.
local mathx = require("src.core.mathx")

local sqrt, atan2, cos, sin, tan, ceil, abs, floor =
  math.sqrt, math.atan2, math.cos, math.sin, math.tan, math.ceil, math.abs, math.floor

local Track = {}

local SPACING = 0.25 -- metres between geometry samples

local function fail(def, msg)
  error(("track '%s': %s"):format(tostring(def.id), msg), 3)
end

local function normalize(x, y)
  local l = sqrt(x * x + y * y)
  return x / l, y / l, l
end

local function boxBlurCircular(values, radius)
  local n = #values
  if radius < 1 then return values end
  local out = {}
  local sum = 0
  for k = -radius, radius do sum = sum + values[(k % n) + 1] end
  local inv = 1 / (2 * radius + 1)
  for i = 1, n do
    out[i] = sum * inv
    sum = sum - values[((i - 1 - radius) % n) + 1] + values[((i + radius) % n) + 1]
  end
  return out
end

-- Validate a track definition and return a list of corner fillet descriptors.
local function buildCorners(def)
  local kerb = def.kerb
  if type(kerb) ~= "table" or #kerb < 3 then fail(def, "kerb needs at least 3 corners") end
  local n = #kerb
  local corners = {}
  for i = 1, n do
    local p, c, q = kerb[(i - 2) % n + 1], kerb[i], kerb[i % n + 1]
    if not (c.r and c.r > 0) then fail(def, ("corner %d needs a positive radius r"):format(i)) end
    if not (c.w and c.w > 0) then fail(def, ("corner %d needs a positive width w"):format(i)) end
    local dix, diy = normalize(c.x - p.x, c.y - p.y)
    local dox, doy = normalize(q.x - c.x, q.y - c.y)
    local cross = dix * doy - diy * dox
    local dot = dix * dox + diy * doy
    local phi = atan2(cross, dot) -- turn angle, must be a left turn
    if phi <= 1e-6 then
      fail(def, ("corner %d is not a left turn; list corners counterclockwise and keep the kerb convex"):format(i))
    end
    local t = c.r * tan(phi / 2)
    corners[i] = {
      x = c.x, y = c.y, r = c.r, w = c.w, phi = phi, t = t,
      ax = c.x - dix * t, ay = c.y - diy * t, -- arc start
      bx = c.x + dox * t, by = c.y + doy * t, -- arc end
      cx = c.x - dix * t - diy * c.r, cy = c.y - diy * t + dix * c.r, -- arc centre (left of travel)
    }
  end
  local total = 0
  for i = 1, n do total = total + corners[i].phi end
  if abs(total - mathx.TWO_PI) > 1e-3 then fail(def, "kerb corners must turn exactly once around (convex polygon)") end
  for i = 1, n do
    local c, nx = corners[i], corners[i % n + 1]
    local _, _, edgeLen = normalize(kerb[i % n + 1].x - c.x, kerb[i % n + 1].y - c.y)
    if c.t + nx.t > edgeLen + 1e-6 then
      fail(def, ("radii of corners %d and %d are too large for the edge between them"):format(i, i % n + 1))
    end
  end
  return corners
end

function Track.build(def)
  assert(type(def) == "table", "track definition must be a table")
  local corners = buildCorners(def)
  local n = #corners
  local straightW = def.straight_width or fail(def, "straight_width is required")
  local edgeW = def.edge_widths or {}

  -- Sample the kerb: arc i, then straight from arc i end to arc i+1 start.
  local xs, ys, curv, rawW, edgeOf = {}, {}, {}, {}, {}
  local function add(x, y, k, w, edge)
    local i = #xs + 1
    xs[i], ys[i], curv[i], rawW[i], edgeOf[i] = x, y, k, w, edge
  end
  for i = 1, n do
    local c, nx = corners[i], corners[i % n + 1]
    local arcLen = c.r * c.phi
    local steps = math.max(2, ceil(arcLen / SPACING))
    local a0 = atan2(c.ay - c.cy, c.ax - c.cx)
    for k = 0, steps - 1 do
      local a = a0 + c.phi * k / steps
      add(c.cx + c.r * cos(a), c.cy + c.r * sin(a), 1 / c.r, c.w, false)
    end
    local sx, sy = nx.ax - c.bx, nx.ay - c.by
    local len = sqrt(sx * sx + sy * sy)
    local ws = edgeW[i] or straightW
    if len > 1e-6 then
      local stepsS = math.max(1, ceil(len / SPACING))
      for k = 0, stepsS - 1 do
        add(c.bx + sx * k / stepsS, c.by + sy * k / stepsS, 0, ws, i)
      end
    end
  end

  -- Start line: point on the chosen straight edge.
  local start = def.start or fail(def, "start = { edge = i, at = 0..1 } is required")
  local se = corners[start.edge]
  if not se then fail(def, "start.edge does not exist") end
  local ne = corners[start.edge % n + 1]
  local at = start.at or 0.5
  local stx, sty = se.bx + (ne.ax - se.bx) * at, se.by + (ne.ay - se.by) * at
  local best, bestD = 1, math.huge
  for i = 1, #xs do
    local dx, dy = xs[i] - stx, ys[i] - sty
    local dd = dx * dx + dy * dy
    if dd < bestD then best, bestD = i, dd end
  end

  -- Rotate arrays so that sample 1 is the start line.
  local N = #xs
  local function rotate(arr)
    local out = {}
    for i = 1, N do out[i] = arr[((i - 1 + best - 1) % N) + 1] end
    return out
  end
  xs, ys, curv, rawW, edgeOf = rotate(xs), rotate(ys), rotate(curv), rotate(rawW), rotate(edgeOf)

  local tr = {
    id = def.id, name = def.name, def = def, n = N,
    x = xs, y = ys, curv = curv, edge = edgeOf,
    s = {}, tx = {}, ty = {}, nx = {}, ny = {}, w = {},
  }
  local s = 0
  for i = 1, N do
    tr.s[i] = s
    local j = i % N + 1
    local dx, dy = xs[j] - xs[i], ys[j] - ys[i]
    s = s + sqrt(dx * dx + dy * dy)
  end
  tr.length = s
  for i = 1, N do
    local p, q = (i - 2) % N + 1, i % N + 1
    local tx, ty = normalize(xs[q] - xs[p], ys[q] - ys[p])
    tr.tx[i], tr.ty[i] = tx, ty
    tr.nx[i], tr.ny[i] = ty, -tx -- outward = right of travel for counterclockwise racing
  end
  local blend = def.width_blend or 10
  local radius = floor((blend / 2) / (s / N) + 0.5)
  tr.w = boxBlurCircular(boxBlurCircular(rawW, radius), radius)

  tr.infield = def.infield_grass or 2.0
  tr.corners = corners

  -- Bounds of everything that must be visible (outer fence and kerb).
  local minX, maxX, minY, maxY = math.huge, -math.huge, math.huge, -math.huge
  for i = 1, N do
    local ox, oy = xs[i] + tr.nx[i] * tr.w[i], ys[i] + tr.ny[i] * tr.w[i]
    if ox < minX then minX = ox end
    if ox > maxX then maxX = ox end
    if oy < minY then minY = oy end
    if oy > maxY then maxY = oy end
  end
  tr.bounds = { minX = minX, maxX = maxX, minY = minY, maxY = maxY }
  return tr
end

-- Sample index whose segment contains s (binary search).
function Track.indexAt(tr, s)
  s = mathx.wrap(s, tr.length)
  local lo, hi = 1, tr.n
  local arr = tr.s
  while lo < hi do
    local mid = floor((lo + hi + 1) / 2)
    if arr[mid] <= s then lo = mid else hi = mid - 1 end
  end
  return lo
end

local function segInfo(tr, i, px, py)
  local j = i % tr.n + 1
  local ax, ay = tr.x[i], tr.y[i]
  local sx, sy = tr.x[j] - ax, tr.y[j] - ay
  local len2 = sx * sx + sy * sy
  local t = ((px - ax) * sx + (py - ay) * sy) / len2
  if t < 0 then t = 0 elseif t > 1 then t = 1 end
  local fx, fy = ax + sx * t, ay + sy * t
  local dx, dy = px - fx, py - fy
  return dx * dx + dy * dy, t, sx, sy, ax, ay
end

local function dist2(tr, i, px, py)
  local dx, dy = px - tr.x[i], py - tr.y[i]
  return dx * dx + dy * dy
end

-- Project a world point onto the track. `hint` is the sample index from the previous
-- query (makes this O(1) for moving objects). Returns s, d, index, width, u.
function Track.project(tr, px, py, hint)
  local N = tr.n
  local i
  if hint then
    i = hint
    local di = dist2(tr, i, px, py)
    local guard = N
    while guard > 0 do
      local f = i % N + 1
      local df = dist2(tr, f, px, py)
      if df < di then
        i, di = f, df
      else
        local b = (i - 2) % N + 1
        local db = dist2(tr, b, px, py)
        if db < di then i, di = b, db else break end
      end
      guard = guard - 1
    end
  else
    local bestD = math.huge
    for k = 1, N do
      local dd = dist2(tr, k, px, py)
      if dd < bestD then i, bestD = k, dd end
    end
  end
  -- Pick the better of the two segments touching sample i.
  local p = (i - 2) % N + 1
  local d1, t1, sx1, sy1, ax1, ay1 = segInfo(tr, i, px, py)
  local d2, t2, sx2, sy2, ax2, ay2 = segInfo(tr, p, px, py)
  local seg, t, sx, sy, ax, ay = i, t1, sx1, sy1, ax1, ay1
  if d2 < d1 then seg, t, sx, sy, ax, ay = p, t2, sx2, sy2, ax2, ay2 end
  local segLen = sqrt(sx * sx + sy * sy)
  local cross = (sx * (py - ay) - sy * (px - ax)) / segLen
  local d = -cross -- left of travel (infield) is negative
  local nextS = (seg == N) and tr.length or tr.s[seg + 1]
  local s = tr.s[seg] + (nextS - tr.s[seg]) * t
  local j = seg % N + 1
  local w = tr.w[seg] + (tr.w[j] - tr.w[seg]) * t
  return s, d, i, w, d / w
end

-- World position of track coordinates (s, d).
function Track.pointAt(tr, s, d)
  local i = Track.indexAt(tr, s)
  local j = i % tr.n + 1
  local s0 = tr.s[i]
  local s1 = (j == 1) and tr.length or tr.s[j]
  local t = (mathx.wrap(s, tr.length) - s0) / (s1 - s0)
  local x = tr.x[i] + (tr.x[j] - tr.x[i]) * t
  local y = tr.y[i] + (tr.y[j] - tr.y[i]) * t
  local nx = tr.nx[i] + (tr.nx[j] - tr.nx[i]) * t
  local ny = tr.ny[i] + (tr.ny[j] - tr.ny[i]) * t
  local l = sqrt(nx * nx + ny * ny)
  return x + nx / l * d, y + ny / l * d
end

function Track.widthAt(tr, s)
  local i = Track.indexAt(tr, s)
  local j = i % tr.n + 1
  local s1 = (j == 1) and tr.length or tr.s[j]
  local t = (mathx.wrap(s, tr.length) - tr.s[i]) / (s1 - tr.s[i])
  return tr.w[i] + (tr.w[j] - tr.w[i]) * t
end

-- Direction of travel (angle) at s.
function Track.headingAt(tr, s)
  local i = Track.indexAt(tr, s)
  return atan2(tr.ty[i], tr.tx[i])
end

function Track.curvatureAt(tr, s)
  return tr.curv[Track.indexAt(tr, s)]
end

return Track
