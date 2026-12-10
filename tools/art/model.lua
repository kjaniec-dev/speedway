-- Original speedway motorcycle + rider model for the offline sprite baker.
--
-- Space: metres, x forward, y LEFT of the rider, z up, origin on the ground below the bike's
-- centre of gravity (same origin as the simulation's bike pose). Wheelbase matches
-- config/handling.lua (cg_front 0.78, cg_rear 0.62). Proportions are slightly exaggerated
-- (fatter tyres, bigger helmet) so the bike reads at ~17 px per metre.
--
-- A model is a list of signed-distance primitives painted into a voxel grid (render.lua).
-- Everything here is original; no third-party shapes or data.
local Model = {}

local sqrt, abs, max, min, cos, sin = math.sqrt, math.abs, math.max, math.min, math.cos, math.sin

-- Materials. Colour ramps live in palette.lua; `team` materials take the rider's colour.
local MATS = {
  "tire", "rim", "spokes", "frame", "engine", "engine_dark", "chrome", "seat", "team", "suit",
  "boot", "steel", "helmet", "visor", "stripe", "glove", "chain", "jacket", "yoke", "grip", "tank",
}
Model.MAT = {}
for i, name in ipairs(MATS) do Model.MAT[name] = i end
Model.MATS = MATS
local M = Model.MAT

-- Primitive constructors: each returns { sdf = function(x,y,z), lo = {x,y,z}, hi = {x,y,z}, mat }
local function capsule(a, b, r0, r1, mat)
  local ax, ay, az, bx, by, bz = a[1], a[2], a[3], b[1], b[2], b[3]
  local dx, dy, dz = bx - ax, by - ay, bz - az
  local ll = dx * dx + dy * dy + dz * dz
  local rm = max(r0, r1)
  return {
    mat = mat,
    lo = { min(ax, bx) - rm, min(ay, by) - rm, min(az, bz) - rm },
    hi = { max(ax, bx) + rm, max(ay, by) + rm, max(az, bz) + rm },
    sdf = function(x, y, z)
      local px, py, pz = x - ax, y - ay, z - az
      local t = (ll > 0) and (px * dx + py * dy + pz * dz) / ll or 0
      if t < 0 then t = 0 elseif t > 1 then t = 1 end
      local qx, qy, qz = px - dx * t, py - dy * t, pz - dz * t
      return sqrt(qx * qx + qy * qy + qz * qz) - (r0 + (r1 - r0) * t)
    end,
  }
end

local function ellipsoid(c, r, mat)
  local cx, cy, cz, rx, ry, rz = c[1], c[2], c[3], r[1], r[2], r[3]
  return {
    mat = mat,
    lo = { cx - rx, cy - ry, cz - rz }, hi = { cx + rx, cy + ry, cz + rz },
    sdf = function(x, y, z)
      local px, py, pz = (x - cx) / rx, (y - cy) / ry, (z - cz) / rz
      local k0 = sqrt(px * px + py * py + pz * pz)
      local qx, qy, qz = px / rx, py / ry, pz / rz
      local k1 = sqrt(qx * qx + qy * qy + qz * qz)
      if k1 < 1e-9 then return -min(rx, ry, rz) end
      return k0 * (k0 - 1) / k1
    end,
  }
end

-- Rounded box, optionally pitched about the y axis (angle > 0 raises the front).
local function box(c, h, round, mat, pitch)
  local cx, cy, cz, hx, hy, hz = c[1], c[2], c[3], h[1], h[2], h[3]
  local cp, sp = cos(pitch or 0), sin(pitch or 0)
  local ext = max(hx, hy, hz) * 1.5 + round
  return {
    mat = mat,
    lo = { cx - ext, cy - hy - round, cz - ext }, hi = { cx + ext, cy + hy + round, cz + ext },
    sdf = function(x, y, z)
      local px, pz = x - cx, z - cz
      local lx, lz = px * cp + pz * sp, -px * sp + pz * cp
      local qx, qy, qz = abs(lx) - hx + round, abs(y - cy) - hy + round, abs(lz) - hz + round
      local ox, oy, oz = max(qx, 0), max(qy, 0), max(qz, 0)
      return sqrt(ox * ox + oy * oy + oz * oz) + min(max(qx, max(qy, qz)), 0) - round
    end,
  }
end

-- Tyre: torus whose axis is the y axis.
local function torus(c, R, r, mat)
  local cx, cy, cz = c[1], c[2], c[3]
  return {
    mat = mat,
    lo = { cx - R - r, cy - r, cz - R - r }, hi = { cx + R + r, cy + r, cz + R + r },
    sdf = function(x, y, z)
      local dx, dz = x - cx, z - cz
      local q = sqrt(dx * dx + dz * dz) - R
      local dy = y - cy
      return sqrt(q * q + dy * dy) - r
    end,
  }
end

-- Disc: cylinder with the y axis, radius R, half width hw.
local function disc(c, R, hw, mat)
  local cx, cy, cz = c[1], c[2], c[3]
  return {
    mat = mat,
    lo = { cx - R, cy - hw, cz - R }, hi = { cx + R, cy + hw, cz + R },
    sdf = function(x, y, z)
      local dx, dz = x - cx, z - cz
      local d1 = sqrt(dx * dx + dz * dz) - R
      local d2 = abs(y - cy) - hw
      local ox, oy = max(d1, 0), max(d2, 0)
      return sqrt(ox * ox + oy * oy) + min(max(d1, d2), 0)
    end,
  }
end

local function lerp(a, b, t) return a + (b - a) * t end
local function lerp3(a, b, t) return { lerp(a[1], b[1], t), lerp(a[2], b[2], t), lerp(a[3], b[3], t) } end

local function mirrorY(p) return { p[1], -p[2], p[3] } end

-- Wheel (rear or front), centre c, tyre tube radius r.
local function wheel(list, c, r)
  list[#list + 1] = torus(c, 0.235, r, M.tire)
  list[#list + 1] = disc(c, 0.19, 0.022, M.spokes)
  list[#list + 1] = torus(c, 0.175, 0.02, M.rim)
  list[#list + 1] = disc(c, 0.05, 0.06, M.engine_dark)
end

local REAR = { -0.62, 0, 0.30 }
local FRONT = { 0.78, 0, 0.30 }
local HEAD = { 0.55, 0, 0.82 } -- steering head

-- Frame, engine, exhaust, seat, rear wheel: everything behind the steering head.
local function bikeBody(list)
  wheel(list, REAR, 0.070)
  -- swing arm
  for _, s in ipairs({ 1, -1 }) do
    list[#list + 1] = capsule({ REAR[1], s * 0.085, REAR[3] }, { -0.20, s * 0.085, 0.40 }, 0.024, 0.03, M.frame)
  end
  -- chain (left side)
  list[#list + 1] = capsule({ 0.0, 0.12, 0.31 }, { REAR[1], 0.10, 0.31 }, 0.012, 0.012, M.chain)
  list[#list + 1] = disc({ REAR[1], 0.115, REAR[3] }, 0.075, 0.012, M.chrome)
  -- frame tubes
  list[#list + 1] = capsule({ -0.22, 0, 0.46 }, HEAD, 0.03, 0.03, M.frame)
  list[#list + 1] = capsule({ HEAD[1] - 0.02, 0, HEAD[3] - 0.04 }, { 0.05, 0, 0.30 }, 0.03, 0.03, M.frame)
  list[#list + 1] = capsule({ -0.22, 0, 0.46 }, { 0.05, 0, 0.30 }, 0.026, 0.026, M.frame)
  -- engine: crankcase, cylinder (inclined forward), cooling fins, head
  list[#list + 1] = box({ 0.00, 0, 0.34 }, { 0.17, 0.10, 0.14 }, 0.04, M.engine)
  list[#list + 1] = box({ 0.15, 0, 0.58 }, { 0.095, 0.085, 0.17 }, 0.03, M.engine_dark, -0.25)
  for k = 0, 4 do
    list[#list + 1] = box({ 0.10 + k * 0.012, 0, 0.45 + k * 0.065 }, { 0.125, 0.115, 0.011 }, 0.008, M.engine, -0.25)
  end
  list[#list + 1] = box({ 0.19, 0, 0.77 }, { 0.12, 0.11, 0.05 }, 0.025, M.engine_dark)
  -- exhaust (right side = -y): header, long pipe, megaphone
  list[#list + 1] = capsule({ 0.22, -0.07, 0.62 }, { 0.10, -0.20, 0.42 }, 0.028, 0.034, M.chrome)
  list[#list + 1] = capsule({ 0.10, -0.20, 0.42 }, { -0.45, -0.24, 0.40 }, 0.034, 0.042, M.chrome)
  list[#list + 1] = capsule({ -0.45, -0.24, 0.40 }, { -0.80, -0.23, 0.50 }, 0.042, 0.055, M.chrome)
  list[#list + 1] = capsule({ -0.80, -0.23, 0.50 }, { -1.02, -0.21, 0.58 }, 0.055, 0.095, M.chrome)
  -- tank + seat + rear mudguard (team colour)
  list[#list + 1] = ellipsoid({ 0.27, 0, 0.84 }, { 0.20, 0.095, 0.075 }, M.tank)
  list[#list + 1] = ellipsoid({ 0.27, 0, 0.905 }, { 0.17, 0.03, 0.02 }, M.team)
  list[#list + 1] = box({ -0.30, 0, 0.62 }, { 0.22, 0.075, 0.035 }, 0.03, M.seat, 0.06)
  list[#list + 1] = box({ -0.80, 0, 0.60 }, { 0.17, 0.085, 0.012 }, 0.01, M.team, -0.35)
  list[#list + 1] = box({ -0.84, 0, 0.50 }, { 0.012, 0.085, 0.10 }, 0.01, M.team, 0)
end

-- Fork, front wheel and handlebar, rotated by `steer` (rad, + = left) about the steering axis.
local function bikeFront(list, steer)
  local part = {}
  wheel(part, FRONT, 0.058)
  for _, s in ipairs({ 1, -1 }) do
    part[#part + 1] = capsule({ HEAD[1], s * 0.06, HEAD[3] }, { FRONT[1], s * 0.075, FRONT[3] }, 0.022, 0.02, M.chrome)
  end
  part[#part + 1] = box({ HEAD[1] + 0.02, 0, HEAD[3] + 0.02 }, { 0.04, 0.09, 0.03 }, 0.015, M.frame)
  -- handlebar: wide, slightly swept back, black grips
  part[#part + 1] = capsule({ HEAD[1], -0.15, HEAD[3] + 0.10 }, { HEAD[1] - 0.04, -0.37, HEAD[3] + 0.13 }, 0.02, 0.02, M.frame)
  part[#part + 1] = capsule({ HEAD[1], 0.15, HEAD[3] + 0.10 }, { HEAD[1] - 0.04, 0.37, HEAD[3] + 0.13 }, 0.02, 0.02, M.frame)
  part[#part + 1] = capsule({ HEAD[1] - 0.04, -0.34, HEAD[3] + 0.13 }, { HEAD[1] - 0.04, -0.43, HEAD[3] + 0.13 }, 0.032, 0.032, M.grip)
  part[#part + 1] = capsule({ HEAD[1] - 0.04, 0.34, HEAD[3] + 0.13 }, { HEAD[1] - 0.04, 0.43, HEAD[3] + 0.13 }, 0.032, 0.032, M.grip)
  part[#part + 1] = box({ HEAD[1], 0, HEAD[3] + 0.11 }, { 0.03, 0.05, 0.02 }, 0.01, M.frame)
  if steer ~= 0 then
    -- rotate every primitive about the vertical axis through the steering head
    local cs, sn = cos(steer), sin(steer)
    for _, p in ipairs(part) do
      local f = p.sdf
      local lo, hi = p.lo, p.hi
      local ext = max(hi[1] - lo[1], hi[2] - lo[2]) + 1.0
      p.lo = { HEAD[1] - ext, -ext, lo[3] }
      p.hi = { HEAD[1] + ext, ext, hi[3] }
      p.sdf = function(x, y, z)
        local dx, dy = x - HEAD[1], y
        -- inverse rotation maps the query point back into the unrotated part
        return f(HEAD[1] + dx * cs + dy * sn, -dx * sn + dy * cs, z)
      end
    end
  end
  for _, p in ipairs(part) do list[#list + 1] = p end
end

-- Rider keypoints for a pose. pose = { legOut 0..1, crouch 0..1, shift (m, towards the left) }
local function rider(list, pose)
  local lo = pose.legOut or 0
  local cr = pose.crouch or 0
  local sh = pose.shift or 0
  local function P(x, y, z) return { x, y + sh, z } end
  local hip = P(lerp(-0.20, -0.14, cr), 0, lerp(0.74, 0.70, cr))
  local sho = P(lerp(0.12, 0.22, cr), 0, lerp(1.00, 0.94, cr))
  local head = P(lerp(0.29, 0.40, cr), 0, lerp(1.12, 1.03, cr))

  -- torso (black leathers), team-colour back panel and shoulder yoke
  list[#list + 1] = capsule(hip, sho, 0.135, 0.15, M.jacket)
  list[#list + 1] = capsule({ sho[1] + 0.04, sho[2] - 0.20, sho[3] + 0.03 }, { sho[1] + 0.04, sho[2] + 0.20, sho[3] + 0.03 }, 0.07, 0.07, M.yoke)
  list[#list + 1] = ellipsoid({ head[1] - 0.09, head[2], head[3] - 0.10 }, { 0.14, 0.17, 0.07 }, M.yoke)
  list[#list + 1] = box({ hip[1] - 0.02, hip[2], hip[3] - 0.02 }, { 0.12, 0.17, 0.09 }, 0.04, M.suit)
  list[#list + 1] = ellipsoid({ lerp(-0.06, 0.0, cr), sh, lerp(0.99, 0.955, cr) }, { 0.12, 0.028, 0.04 }, M.stripe)
  -- helmet: shell, visor, chin guard and contrasting stripe
  list[#list + 1] = ellipsoid(head, { 0.205, 0.175, 0.18 }, M.helmet)
  list[#list + 1] = ellipsoid({ head[1] + 0.10, head[2], head[3] - 0.012 }, { 0.105, 0.14, 0.075 }, M.visor)
  list[#list + 1] = ellipsoid({ head[1] + 0.115, head[2], head[3] - 0.095 }, { 0.09, 0.09, 0.05 }, M.helmet)
  list[#list + 1] = ellipsoid({ head[1] - 0.01, head[2], head[3] + 0.135 }, { 0.185, 0.034, 0.04 }, M.stripe)
  -- arms to the grips (grip at x 0.51, y +-0.37, z 0.95)
  for _, s in ipairs({ 1, -1 }) do
    local shoulder = { sho[1], sho[2] + s * 0.235, sho[3] - 0.02 }
    local elbow = { lerp(0.30, 0.34, cr), sh + s * lerp(0.43, 0.46, cr), lerp(0.98, 0.93, cr) }
    local hand = { 0.50, s * 0.37, 0.96 }
    list[#list + 1] = capsule(shoulder, elbow, 0.066, 0.056, M.jacket)
    list[#list + 1] = capsule(elbow, hand, 0.052, 0.045, M.suit)
    list[#list + 1] = ellipsoid(hand, { 0.06, 0.045, 0.045 }, M.glove)
  end
  -- right leg: knee up, foot on the peg
  do
    local hp = { hip[1], hip[2] - 0.12, hip[3] - 0.02 }
    local knee = { 0.10, sh - 0.24, 0.60 }
    local ankle = { 0.04, -0.25, 0.36 }
    list[#list + 1] = capsule(hp, knee, 0.095, 0.075, M.suit)
    list[#list + 1] = capsule(knee, ankle, 0.075, 0.058, M.suit)
    list[#list + 1] = capsule(ankle, { 0.20, -0.25, 0.31 }, 0.062, 0.05, M.boot)
  end
  -- left leg: tucked ... extended with the steel shoe out in the slide
  do
    local hp = { hip[1], hip[2] + 0.12, hip[3] - 0.02 }
    local kneeIn, ankleIn, toeIn = { 0.10, sh + 0.24, 0.60 }, { 0.04, 0.25, 0.36 }, { 0.20, 0.25, 0.31 }
    local kneeOut, ankleOut, toeOut = { 0.26, 0.40, 0.50 }, { 0.54, 0.62, 0.15 }, { 0.74, 0.66, 0.09 }
    local knee, ankle, toe = lerp3(kneeIn, kneeOut, lo), lerp3(ankleIn, ankleOut, lo), lerp3(toeIn, toeOut, lo)
    list[#list + 1] = capsule(hp, knee, 0.095, 0.075, M.suit)
    list[#list + 1] = capsule(knee, ankle, 0.075, 0.058, M.suit)
    list[#list + 1] = capsule(ankle, toe, 0.062, 0.05, M.boot)
    list[#list + 1] = box({ toe[1] + 0.0, toe[2], toe[3] - 0.04 }, { 0.12, 0.055, 0.012 }, 0.012, M.steel)
  end
end

-- Build the primitive list of one pose: opts = { body, front, rider, steer, legOut, crouch, shift }
function Model.build(opts)
  local list = {}
  if opts.body ~= false then bikeBody(list) end
  if opts.front then bikeFront(list, opts.steer or 0) end
  if opts.rider ~= false then rider(list, opts) end
  return list
end

Model.WHEELBASE = { rear = REAR[1], front = FRONT[1] }

-- Silence unused warnings for helpers kept for future poses (fallen rider etc.).
Model._ = { mirrorY = mirrorY }

return Model
