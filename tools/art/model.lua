-- Original speedway motorcycle + rider model for the offline sprite baker (G2-B revision).
--
-- Space: metres, x forward, y LEFT of the rider, z up, origin on the ground below the bike's
-- centre of gravity (same origin as the simulation's bike pose). Wheelbase matches
-- config/handling.lua (cg_front 0.78, cg_rear 0.62). Proportions are slightly exaggerated
-- (fatter tyres, bigger helmet, longer shoe) so the bike reads at ~17 px per metre.
--
-- A model is a list of signed-distance primitives painted into a voxel grid (render.lua).
-- The rider is built from a joint table (`figure`), so the same body is used for the riding
-- poses and for the fallen / getting-up poses that are baked as separate sprites.
-- Everything here is original; no third-party shapes or data.
local Model = {}

local sqrt, abs, max, min, cos, sin = math.sqrt, math.abs, math.max, math.min, math.cos, math.sin

-- Materials. Colour ramps live in palette.lua; `team` materials take the rider's colour.
-- Append only: the baker stores material * 8 + tone codes.
local MATS = {
  "tire", "rim", "spokes", "frame", "engine", "engine_dark", "chrome", "seat", "team", "suit",
  "boot", "steel", "helmet", "visor", "stripe", "glove", "chain", "jacket", "yoke", "grip", "tank",
  "bib", "collar",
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

-- Rotate a primitive about the vertical axis through (px, py) by `ang` (rad, + = towards +y).
local function yawed(p, px, py, ang)
  local f = p.sdf
  local cs, sn = cos(ang), sin(ang)
  local lo, hi = p.lo, p.hi
  local ext = max(hi[1] - lo[1], hi[2] - lo[2]) + 1.0
  p.lo = { px - ext, py - ext, lo[3] }
  p.hi = { px + ext, py + ext, hi[3] }
  p.sdf = function(x, y, z)
    local dx, dy = x - px, y - py
    return f(px + dx * cs + dy * sn, py - dx * sn + dy * cs, z)
  end
  return p
end

local function lerp(a, b, t) return a + (b - a) * t end
local function lerp3(a, b, t) return { lerp(a[1], b[1], t), lerp(a[2], b[2], t), lerp(a[3], b[3], t) } end

-- Wheel (rear or front), centre c, tyre tube radius r.
local function wheel(list, c, r)
  list[#list + 1] = torus(c, 0.235, r, M.tire)
  list[#list + 1] = disc(c, 0.19, 0.02, M.spokes)
  list[#list + 1] = torus(c, 0.178, 0.022, M.rim)
  list[#list + 1] = disc(c, 0.05, 0.065, M.engine_dark)
  list[#list + 1] = disc(c, 0.028, 0.075, M.chrome)
end

local REAR = { -0.62, 0, 0.30 }
local FRONT = { 0.78, 0, 0.30 }
local HEAD = { 0.55, 0, 0.82 } -- steering head

-- Frame, engine, exhaust, seat, rear wheel: everything behind the steering head.
local function bikeBody(list)
  wheel(list, REAR, 0.070)
  -- swing arm
  for _, s in ipairs({ 1, -1 }) do
    list[#list + 1] = capsule({ REAR[1], s * 0.085, REAR[3] }, { -0.20, s * 0.085, 0.40 }, 0.026, 0.032, M.frame)
  end
  -- chain (left side) and sprocket
  list[#list + 1] = capsule({ 0.0, 0.12, 0.31 }, { REAR[1], 0.10, 0.31 }, 0.014, 0.014, M.chain)
  list[#list + 1] = disc({ REAR[1], 0.115, REAR[3] }, 0.075, 0.012, M.chrome)
  -- frame tubes
  list[#list + 1] = capsule({ -0.22, 0, 0.46 }, HEAD, 0.034, 0.034, M.frame)
  list[#list + 1] = capsule({ HEAD[1] - 0.02, 0, HEAD[3] - 0.04 }, { 0.05, 0, 0.30 }, 0.034, 0.034, M.frame)
  list[#list + 1] = capsule({ -0.22, 0, 0.46 }, { 0.05, 0, 0.30 }, 0.03, 0.03, M.frame)
  -- engine: crankcase, cylinder (inclined forward), cooling fins, head
  list[#list + 1] = box({ 0.00, 0, 0.34 }, { 0.17, 0.10, 0.14 }, 0.04, M.engine)
  list[#list + 1] = box({ 0.15, 0, 0.58 }, { 0.095, 0.085, 0.17 }, 0.03, M.engine_dark, -0.25)
  for k = 0, 4 do
    list[#list + 1] = box({ 0.10 + k * 0.012, 0, 0.45 + k * 0.065 }, { 0.125, 0.115, 0.011 }, 0.008, M.engine, -0.25)
  end
  list[#list + 1] = box({ 0.19, 0, 0.77 }, { 0.12, 0.11, 0.05 }, 0.025, M.engine_dark)
  -- exhaust (right side = -y): header, long pipe, megaphone
  list[#list + 1] = capsule({ 0.22, -0.07, 0.62 }, { 0.10, -0.20, 0.42 }, 0.03, 0.036, M.chrome)
  list[#list + 1] = capsule({ 0.10, -0.20, 0.42 }, { -0.45, -0.24, 0.40 }, 0.036, 0.044, M.chrome)
  list[#list + 1] = capsule({ -0.45, -0.24, 0.40 }, { -0.80, -0.23, 0.50 }, 0.044, 0.058, M.chrome)
  list[#list + 1] = capsule({ -0.80, -0.23, 0.50 }, { -1.02, -0.21, 0.58 }, 0.058, 0.10, M.chrome)
  -- tank + seat + rear mudguard (team colour) with a number plate on the guard
  list[#list + 1] = ellipsoid({ 0.27, 0, 0.84 }, { 0.20, 0.10, 0.08 }, M.tank)
  list[#list + 1] = ellipsoid({ 0.27, 0, 0.915 }, { 0.17, 0.045, 0.022 }, M.team)
  list[#list + 1] = box({ -0.30, 0, 0.62 }, { 0.22, 0.075, 0.035 }, 0.03, M.seat, 0.06)
  list[#list + 1] = box({ -0.80, 0, 0.60 }, { 0.17, 0.095, 0.014 }, 0.01, M.team, -0.35)
  list[#list + 1] = box({ -0.84, 0, 0.50 }, { 0.014, 0.095, 0.10 }, 0.01, M.team, 0)
end

-- Fork, front wheel and handlebar, rotated by `steer` (rad, + = left) about the steering axis.
local function bikeFront(list, steer)
  local part = {}
  wheel(part, FRONT, 0.058)
  for _, s in ipairs({ 1, -1 }) do
    part[#part + 1] = capsule({ HEAD[1], s * 0.06, HEAD[3] }, { FRONT[1], s * 0.075, FRONT[3] }, 0.024, 0.022, M.chrome)
  end
  part[#part + 1] = box({ HEAD[1] + 0.02, 0, HEAD[3] + 0.02 }, { 0.04, 0.09, 0.03 }, 0.015, M.frame)
  -- front fender in the team colour would hide the wheel: a short strip instead
  part[#part + 1] = box({ FRONT[1] + 0.04, 0, FRONT[3] + 0.26 }, { 0.10, 0.045, 0.012 }, 0.008, M.team, 0.2)
  -- handlebar: wide, slightly swept back, black grips
  part[#part + 1] = capsule({ HEAD[1], -0.15, HEAD[3] + 0.10 }, { HEAD[1] - 0.04, -0.37, HEAD[3] + 0.13 }, 0.022, 0.022, M.chrome)
  part[#part + 1] = capsule({ HEAD[1], 0.15, HEAD[3] + 0.10 }, { HEAD[1] - 0.04, 0.37, HEAD[3] + 0.13 }, 0.022, 0.022, M.chrome)
  part[#part + 1] = capsule({ HEAD[1] - 0.04, -0.34, HEAD[3] + 0.13 }, { HEAD[1] - 0.04, -0.43, HEAD[3] + 0.13 }, 0.034, 0.034, M.grip)
  part[#part + 1] = capsule({ HEAD[1] - 0.04, 0.34, HEAD[3] + 0.13 }, { HEAD[1] - 0.04, 0.43, HEAD[3] + 0.13 }, 0.034, 0.034, M.grip)
  part[#part + 1] = box({ HEAD[1], 0, HEAD[3] + 0.11 }, { 0.03, 0.05, 0.02 }, 0.01, M.frame)
  if steer ~= 0 then
    -- rotate every primitive about the vertical axis through the steering head
    for _, p in ipairs(part) do yawed(p, HEAD[1], 0, steer) end
  end
  for _, p in ipairs(part) do list[#list + 1] = p end
end

-- Rider figure ---------------------------------------------------------------------------------
-- J: hip, sho, head (3-vectors), face (unit xy facing of the helmet), elbowL/R, handL/R,
-- kneeL/R, ankleL/R, toeL/R, optional bib (bool), shoe (steel plate under the left toe).
-- "L" is the rider's left (+y when riding). Legs use two capsules each plus a boot.
local function figure(list, J)
  local hip, sho, head = J.hip, J.sho, J.head
  local fx, fy = J.face[1], J.face[2]
  local yaw = math.atan2(fy, fx)
  -- torso: kevlar jacket, a collar, the team-colour shoulder yoke and the number bib on the back
  list[#list + 1] = capsule(hip, sho, 0.135, 0.158, M.jacket)
  local lx, ly = -fy, fx -- rider's left in the xy plane
  list[#list + 1] = capsule({ sho[1] - lx * 0.2, sho[2] - ly * 0.2, sho[3] + 0.035 },
    { sho[1] + lx * 0.2, sho[2] + ly * 0.2, sho[3] + 0.035 }, 0.075, 0.075, M.yoke)
  list[#list + 1] = ellipsoid({ (head[1] + sho[1]) / 2, (head[2] + sho[2]) / 2, (head[3] + sho[3]) / 2 - 0.03 },
    { 0.11, 0.11, 0.09 }, M.collar)
  if J.bib then
    local bx, by, bz = lerp(hip[1], sho[1], 0.5), lerp(hip[2], sho[2], 0.5), lerp(hip[3], sho[3], 0.5)
    list[#list + 1] = yawed(ellipsoid({ bx, by, bz + J.bib }, { 0.115, 0.105, 0.03 }, M.bib), bx, by, yaw)
  end
  -- pelvis and belt
  list[#list + 1] = capsule({ hip[1] - lx * 0.11, hip[2] - ly * 0.11, hip[3] - 0.02 },
    { hip[1] + lx * 0.11, hip[2] + ly * 0.11, hip[3] - 0.02 }, 0.115, 0.115, M.suit)
  -- helmet: shell, visor, chin guard, peak stripe
  local hr = J.helmetScale or 1
  list[#list + 1] = ellipsoid(head, { 0.215 * hr, 0.195 * hr, 0.195 * hr }, M.helmet)
  local vx, vy = head[1] + fx * 0.12 * hr, head[2] + fy * 0.12 * hr
  list[#list + 1] = yawed(ellipsoid({ vx, vy, head[3] - 0.015 }, { 0.105 * hr, 0.15 * hr, 0.08 * hr }, M.visor), vx, vy, yaw)
  local cx_, cy_ = head[1] + fx * 0.13 * hr, head[2] + fy * 0.13 * hr
  list[#list + 1] = yawed(ellipsoid({ cx_, cy_, head[3] - 0.105 * hr }, { 0.095 * hr, 0.10 * hr, 0.055 * hr }, M.helmet), cx_, cy_, yaw)
  local sx_, sy_ = head[1] - fx * 0.01, head[2] - fy * 0.01
  list[#list + 1] = yawed(ellipsoid({ sx_, sy_, head[3] + 0.155 * hr }, { 0.19 * hr, 0.04 * hr, 0.04 * hr }, M.stripe), sx_, sy_, yaw)
  -- arms: jacket sleeves, forearm, glove
  for _, side in ipairs({ { J.elbowL, J.handL, 1 }, { J.elbowR, J.handR, -1 } }) do
    local elbow, hand, s = side[1], side[2], side[3]
    local shoulder = { sho[1] + lx * 0.235 * s, sho[2] + ly * 0.235 * s, sho[3] - 0.02 }
    list[#list + 1] = capsule(shoulder, elbow, 0.07, 0.06, M.jacket)
    list[#list + 1] = capsule(elbow, hand, 0.056, 0.05, M.jacket)
    list[#list + 1] = ellipsoid(hand, { 0.068, 0.052, 0.052 }, M.glove)
    -- team-colour cuff stripe at the elbow
    list[#list + 1] = ellipsoid({ lerp(elbow[1], hand[1], 0.12), lerp(elbow[2], hand[2], 0.12), lerp(elbow[3], hand[3], 0.12) },
      { 0.064, 0.064, 0.064 }, M.yoke)
  end
  -- legs: leathers, boots; the left shoe carries the steel slide plate
  for _, leg in ipairs({ { J.kneeL, J.ankleL, J.toeL, 1 }, { J.kneeR, J.ankleR, J.toeR, -1 } }) do
    local knee, ankle, toe, s = leg[1], leg[2], leg[3], leg[4]
    local hp = { hip[1] + lx * 0.115 * s, hip[2] + ly * 0.115 * s, hip[3] - 0.02 }
    list[#list + 1] = capsule(hp, knee, 0.10, 0.08, M.suit)
    list[#list + 1] = ellipsoid(knee, { 0.085, 0.085, 0.085 }, M.suit)
    list[#list + 1] = capsule(knee, ankle, 0.08, 0.06, M.suit)
    list[#list + 1] = capsule(ankle, toe, 0.068, 0.054, M.boot)
    if s == 1 and J.shoe then
      list[#list + 1] = yawed(box({ toe[1] - 0.02, toe[2], toe[3] - 0.045 }, { 0.15, 0.065, 0.012 }, 0.012, M.steel), toe[1], toe[2], J.shoeYaw or 0)
    end
  end
end

-- Joints of a riding pose. pose = { legOut 0..1, crouch 0..1, shift (m, towards the left), lean }
local function rideJoints(pose)
  local lo = pose.legOut or 0
  local cr = pose.crouch or 0
  local sh = pose.shift or 0
  local lean = pose.lean or 0
  local function P(x, y, z) return { x, y + sh, z } end
  local hip = P(lerp(-0.20, -0.12, cr), 0, lerp(0.75, 0.70, cr))
  local sho = P(lerp(0.15, 0.27, cr), 0, lerp(1.03, 0.95, cr))
  local head = P(lerp(0.31, 0.46, cr), 0, lerp(1.16, 1.06, cr))
  local J = { hip = hip, sho = sho, head = head, face = { 1, 0 }, bib = 0.145, shoe = true }
  J.elbowL = { lerp(0.31, 0.36, cr), sh + lerp(0.45, 0.47, cr), lerp(1.00, 0.94, cr) }
  J.elbowR = { lerp(0.31, 0.36, cr), sh - lerp(0.45, 0.47, cr), lerp(1.00, 0.94, cr) }
  J.handL = { 0.50, 0.37, 0.96 }
  J.handR = { 0.50, -0.37, 0.96 }
  -- right leg: knee up, foot on the peg
  J.kneeR = { 0.12, sh - 0.27, 0.62 }
  J.ankleR = { 0.04, -0.25, 0.36 }
  J.toeR = { 0.21, -0.25, 0.31 }
  -- left leg: tucked on the peg ... stretched out to the ground in the slide. The foot target is
  -- solved in the leaned frame so the steel shoe skims the ground whatever the lean is.
  local kneeIn, ankleIn, toeIn = { 0.12, sh + 0.27, 0.62 }, { 0.04, 0.25, 0.36 }, { 0.21, 0.25, 0.31 }
  local cl, sl = cos(lean), sin(lean)
  local function fromWorld(x, yw, zw) -- point given in the lean-rotated frame -> bike frame
    return { x, yw * cl - zw * sl, yw * sl + zw * cl }
  end
  local toeOut = fromWorld(0.80, 0.96, 0.07)
  local ankleOut = fromWorld(0.58, 0.84, 0.13)
  local kneeOut = fromWorld(0.34, 0.50, 0.40)
  -- never farther from the hip than the leg is long
  local hipL = { hip[1], hip[2] + 0.115, hip[3] }
  local function clampReach(p, maxd)
    local dx, dy, dz = p[1] - hipL[1], p[2] - hipL[2], p[3] - hipL[3]
    local d = sqrt(dx * dx + dy * dy + dz * dz)
    if d > maxd then local k = maxd / d; return { hipL[1] + dx * k, hipL[2] + dy * k, hipL[3] + dz * k } end
    return p
  end
  kneeOut, ankleOut, toeOut = clampReach(kneeOut, 0.46), clampReach(ankleOut, 0.90), clampReach(toeOut, 1.02)
  J.kneeL, J.ankleL, J.toeL = lerp3(kneeIn, kneeOut, lo), lerp3(ankleIn, ankleOut, lo), lerp3(toeIn, toeOut, lo)
  J.shoeYaw = 0.25 * lo
  return J
end

-- Fallen / getting-up figures (no bike). Coordinates are in the sprite frame: x = direction of
-- travel, y = to the left of it, z up; the baker rotates them to any heading. `kind` is a name.
local FIGURES = {}

-- face-down, head first, arms forward (a slide on the front)
FIGURES.slide_front = function()
  return {
    hip = { -0.45, 0, 0.14 }, sho = { 0.20, 0.03, 0.16 }, head = { 0.52, 0.03, 0.20 }, face = { 1, 0 },
    elbowL = { 0.38, 0.30, 0.10 }, handL = { 0.66, 0.34, 0.08 },
    elbowR = { 0.40, -0.26, 0.10 }, handR = { 0.68, -0.28, 0.08 },
    kneeL = { -0.88, 0.10, 0.10 }, ankleL = { -1.28, 0.12, 0.09 }, toeL = { -1.44, 0.12, 0.08 },
    kneeR = { -0.90, -0.14, 0.10 }, ankleR = { -1.26, -0.20, 0.09 }, toeR = { -1.42, -0.20, 0.08 },
    shoe = true, bib = 0.12,
  }
end

-- on the back, feet first, arms out
FIGURES.slide_back = function()
  return {
    hip = { 0.15, 0, 0.14 }, sho = { -0.45, 0.0, 0.20 }, head = { -0.80, 0.0, 0.22 }, face = { -1, 0 },
    elbowL = { -0.52, 0.34, 0.12 }, handL = { -0.34, 0.54, 0.09 },
    elbowR = { -0.52, -0.34, 0.12 }, handR = { -0.34, -0.54, 0.09 },
    kneeL = { 0.58, 0.16, 0.20 }, ankleL = { 0.98, 0.22, 0.12 }, toeL = { 1.16, 0.22, 0.14 },
    kneeR = { 0.58, -0.18, 0.26 }, ankleR = { 0.96, -0.30, 0.14 }, toeR = { 1.14, -0.30, 0.16 },
    shoe = true,
  }
end

-- curled on one side, tumbling slowly
FIGURES.curl = function()
  return {
    hip = { -0.12, 0.02, 0.17 }, sho = { 0.22, 0.12, 0.30 }, head = { 0.42, 0.20, 0.30 }, face = { 0.8, 0.6 },
    elbowL = { 0.26, 0.36, 0.20 }, handL = { 0.46, 0.34, 0.16 },
    elbowR = { 0.40, -0.02, 0.18 }, handR = { 0.55, 0.10, 0.12 },
    kneeL = { 0.28, -0.10, 0.18 }, ankleL = { -0.10, -0.38, 0.12 }, toeL = { -0.28, -0.40, 0.10 },
    kneeR = { 0.34, -0.20, 0.14 }, ankleR = { -0.02, -0.46, 0.10 }, toeR = { -0.20, -0.50, 0.09 },
    shoe = true, bib = 0.0,
  }
end

-- mid-air tumble: body arched, limbs flung out (z lifts it off the ground)
FIGURES.tumble_a = function()
  return {
    hip = { -0.20, 0, 0.70 }, sho = { 0.22, 0.0, 0.92 }, head = { 0.45, 0.0, 1.08 }, face = { 1, 0 },
    elbowL = { 0.20, 0.50, 1.10 }, handL = { 0.30, 0.78, 1.30 },
    elbowR = { 0.40, -0.40, 0.70 }, handR = { 0.62, -0.50, 0.50 },
    kneeL = { -0.55, 0.30, 0.92 }, ankleL = { -0.92, 0.45, 1.05 }, toeL = { -1.08, 0.50, 1.10 },
    kneeR = { -0.62, -0.18, 0.55 }, ankleR = { -0.95, -0.20, 0.38 }, toeR = { -1.10, -0.20, 0.32 },
    shoe = true, bib = 0.10,
  }
end

FIGURES.tumble_b = function()
  return {
    hip = { 0.10, 0, 0.78 }, sho = { -0.20, 0.0, 0.50 }, head = { -0.42, 0.0, 0.30 }, face = { -1, 0 },
    elbowL = { -0.30, 0.42, 0.30 }, handL = { -0.18, 0.62, 0.10 },
    elbowR = { -0.15, -0.42, 0.62 }, handR = { 0.10, -0.60, 0.78 },
    kneeL = { 0.50, 0.20, 1.00 }, ankleL = { 0.85, 0.30, 1.12 }, toeL = { 1.0, 0.34, 1.12 },
    kneeR = { 0.40, -0.25, 0.60 }, ankleR = { 0.72, -0.35, 0.52 }, toeR = { 0.86, -0.38, 0.48 },
    shoe = true,
  }
end

-- lying sprawled on the back, limbs splayed (the rider is not moving)
FIGURES.sprawl = function()
  return {
    hip = { -0.05, 0, 0.15 }, sho = { -0.55, 0.0, 0.19 }, head = { -0.90, 0.02, 0.21 }, face = { -1, 0 },
    elbowL = { -0.62, 0.38, 0.13 }, handL = { -0.50, 0.70, 0.09 },
    elbowR = { -0.66, -0.34, 0.13 }, handR = { -0.80, -0.58, 0.09 },
    kneeL = { 0.46, 0.30, 0.16 }, ankleL = { 0.86, 0.52, 0.10 }, toeL = { 1.02, 0.58, 0.09 },
    kneeR = { 0.40, -0.14, 0.24 }, ankleR = { 0.62, -0.34, 0.12 }, toeR = { 0.78, -0.40, 0.10 },
    shoe = true,
  }
end

-- kneeling, one hand on the ground, starting to get up
FIGURES.kneel = function()
  return {
    hip = { -0.30, 0.0, 0.40 }, sho = { 0.06, 0.0, 0.66 }, head = { 0.30, 0.0, 0.78 }, face = { 1, 0 },
    elbowL = { 0.24, 0.30, 0.40 }, handL = { 0.42, 0.34, 0.12 },
    elbowR = { 0.14, -0.30, 0.50 }, handR = { 0.20, -0.32, 0.36 },
    kneeL = { -0.02, 0.18, 0.26 }, ankleL = { -0.42, 0.22, 0.12 }, toeL = { -0.58, 0.22, 0.09 },
    kneeR = { 0.02, -0.18, 0.46 }, ankleR = { -0.12, -0.20, 0.10 }, toeR = { 0.10, -0.20, 0.08 },
    shoe = true, bib = 0.12,
  }
end

-- standing, one hand on the helmet, looking round for the bike
FIGURES.stand = function()
  return {
    hip = { -0.08, 0.0, 0.70 }, sho = { -0.02, 0.0, 1.14 }, head = { 0.04, 0.0, 1.36 }, face = { 1, 0 },
    elbowL = { 0.06, 0.34, 1.00 }, handL = { 0.14, 0.28, 0.76 },
    elbowR = { 0.06, -0.34, 1.06 }, handR = { 0.18, -0.14, 1.26 },
    kneeL = { 0.0, 0.16, 0.38 }, ankleL = { -0.04, 0.16, 0.10 }, toeL = { 0.14, 0.16, 0.06 },
    kneeR = { 0.0, -0.16, 0.38 }, ankleR = { -0.04, -0.16, 0.10 }, toeR = { 0.14, -0.16, 0.06 },
    shoe = false, bib = 0.0, helmetScale = 0.95,
  }
end

-- running towards the bike (leaning forward)
FIGURES.run = function()
  return {
    hip = { -0.12, 0.0, 0.66 }, sho = { 0.12, 0.0, 1.08 }, head = { 0.26, 0.0, 1.28 }, face = { 1, 0 },
    elbowL = { 0.0, 0.34, 0.88 }, handL = { -0.18, 0.30, 0.74 },
    elbowR = { 0.28, -0.30, 0.94 }, handR = { 0.44, -0.24, 0.80 },
    kneeL = { -0.28, 0.16, 0.36 }, ankleL = { -0.58, 0.16, 0.26 }, toeL = { -0.74, 0.16, 0.18 },
    kneeR = { 0.18, -0.16, 0.50 }, ankleR = { 0.14, -0.16, 0.14 }, toeR = { 0.30, -0.16, 0.08 },
    shoe = false, bib = 0.10,
  }
end

Model.FIGURES = FIGURES
Model.FIGURE_ORDER = { "slide_front", "slide_back", "curl", "tumble_a", "tumble_b", "sprawl", "kneel", "stand", "run" }

-- Build the primitive list of one pose.
-- opts = { body, front, rider, steer, legOut, crouch, shift, lean, figure = "name" }
-- A `figure` model contains only that rider figure (no bike).
function Model.build(opts)
  local list = {}
  if opts.figure then
    figure(list, FIGURES[opts.figure]())
    return list
  end
  if opts.body ~= false then bikeBody(list) end
  if opts.front then bikeFront(list, opts.steer or 0) end
  if opts.rider ~= false then figure(list, rideJoints(opts)) end
  return list
end

Model.WHEELBASE = { rear = REAR[1], front = FRONT[1] }

return Model
