-- Rider-rider contact. Each bike is a capsule (segment from rear axle to front axle,
-- radius params.contact_radius). Contact is resolved with an impulse (restitution and
-- friction, linear and yaw) and produces an evidence record that the referee and the
-- crash model read: where each bike was hit, closing speed, direction of the contact
-- in track space, and each rider's motion in track space. Pure Lua 5.1.
local Track = require("src.sim.track")

local sqrt, cos, sin, abs, max, min = math.sqrt, math.cos, math.sin, math.abs, math.max, math.min

local Contact = {}

local function clamp01(x)
  if x < 0 then return 0 elseif x > 1 then return 1 end
  return x
end

-- Closest points of segments p1-q1 and p2-q2. Returns params s, t and squared distance.
local function segSeg(p1x, p1y, q1x, q1y, p2x, p2y, q2x, q2y)
  local d1x, d1y = q1x - p1x, q1y - p1y
  local d2x, d2y = q2x - p2x, q2y - p2y
  local rx, ry = p1x - p2x, p1y - p2y
  local a = d1x * d1x + d1y * d1y
  local e = d2x * d2x + d2y * d2y
  local f = d2x * rx + d2y * ry
  local c = d1x * rx + d1y * ry
  local b = d1x * d2x + d1y * d2y
  local denom = a * e - b * b
  local s = 0
  if denom > 1e-9 then s = clamp01((b * f - c * e) / denom) end
  local t = (b * s + f) / e
  if t < 0 then
    t = 0
    s = clamp01(-c / a)
  elseif t > 1 then
    t = 1
    s = clamp01((b - c) / a)
  end
  local cx, cy = p1x + d1x * s - (p2x + d2x * t), p1y + d1y * s - (p2y + d2y * t)
  return s, t, cx * cx + cy * cy
end

-- Capsule end points of a bike.
function Contact.segment(b, p)
  local c, s = cos(b.heading), sin(b.heading)
  return b.x - c * p.cg_rear, b.y - s * p.cg_rear, b.x + c * p.cg_front, b.y + s * p.cg_front
end

-- Smallest distance between two bikes' axes (metres, centre line to centre line).
function Contact.gap(b1, b2, p)
  local a1, a2, a3, a4 = Contact.segment(b1, p)
  local c1, c2, c3, c4 = Contact.segment(b2, p)
  local _, _, d2 = segSeg(a1, a2, a3, a4, c1, c2, c3, c4)
  return sqrt(d2)
end

-- Resolve contact between riders ra and rb (rider tables with .bike and .invMass).
-- Returns an evidence event or nil when they do not touch.
function Contact.resolve(w, ia, ib)
  local p, track = w.params, w.track
  local ra, rb = w.riders[ia], w.riders[ib]
  local A, B = ra.bike, rb.bike
  local a1, a2, a3, a4 = Contact.segment(A, p)
  local b1, b2, b3, b4 = Contact.segment(B, p)
  local sA, sB, d2 = segSeg(a1, a2, a3, a4, b1, b2, b3, b4)
  local reach = 2 * p.contact_radius
  if d2 >= reach * reach then return nil end
  local dist = sqrt(d2)

  -- points on each axis, normal from A to B
  local pax, pay = a1 + (a3 - a1) * sA, a2 + (a4 - a2) * sA
  local pbx, pby = b1 + (b3 - b1) * sB, b2 + (b4 - b2) * sB
  local nx, ny
  if dist > 1e-6 then
    nx, ny = (pbx - pax) / dist, (pby - pay) / dist
  else
    local dx, dy = B.x - A.x, B.y - A.y
    local l = sqrt(dx * dx + dy * dy)
    if l < 1e-6 then dx, dy, l = 0, 1, 1 end
    nx, ny = dx / l, dy / l
  end
  local pen = reach - dist
  local cx, cy = pax + nx * (dist / 2), pay + ny * (dist / 2) -- midway between the axes

  local imA, imB = ra.invMass, rb.invMass
  local invM = 1 / p.mass
  local mA, mB = invM * imA, invM * imB

  -- separate along the normal in proportion to inverse mass
  local tot = mA + mB
  if tot <= 0 then return nil end
  A.x, A.y = A.x - nx * pen * mA / tot, A.y - ny * pen * mA / tot
  B.x, B.y = B.x + nx * pen * mB / tot, B.y + ny * pen * mB / tot

  -- velocities at the contact point (linear + yaw)
  local rax, ray = cx - A.x, cy - A.y
  local rbx, rby = cx - B.x, cy - B.y
  local vax, vay = A.vx - A.yawRate * ray, A.vy + A.yawRate * rax
  local vbx, vby = B.vx - B.yawRate * rby, B.vy + B.yawRate * rbx
  local rvx, rvy = vbx - vax, vby - vay
  local vn = rvx * nx + rvy * ny -- < 0 means closing
  local closing = max(0, -vn)

  local ev = {
    type = "contact", tick = w.tick, a = ia, b = ib,
    nx = nx, ny = ny, x = cx, y = cy, closing = closing, impulse = 0,
    ta = sA, tb = sB, pen = pen,
    fallenA = ra.fall ~= nil, fallenB = rb.fall ~= nil,
  }

  -- track-frame evidence (who moves where relative to the track)
  local ia1, ib1 = A.trackIdx, B.trackIdx
  local tax, tay = track.tx[ia1], track.ty[ia1]
  local tbx, tby = track.tx[ib1], track.ty[ib1]
  ev.nt = nx * tax + ny * tay                  -- contact direction along / across the track
  ev.nn = nx * tay - ny * tax                  -- (+: B is further out than A)
  ev.vtA, ev.vnA = A.vx * tax + A.vy * tay, A.vx * tay - A.vy * tax
  ev.vtB, ev.vnB = B.vx * tbx + B.vy * tby, B.vx * tby - B.vy * tbx
  ev.sA, ev.sB, ev.dA, ev.dB = A.s, B.s, A.d, B.d

  if vn >= 0 then return ev end -- already separating: no impulse

  local raxn = rax * ny - ray * nx
  local rbxn = rbx * ny - rby * nx
  local I = p.yaw_inertia
  local iA, iB = p.contact_yaw * ra.invMass / I, p.contact_yaw * rb.invMass / I
  local denom = mA + mB + raxn * raxn * iA + rbxn * rbxn * iB
  local j = -(1 + p.contact_restitution) * vn / denom
  A.vx, A.vy = A.vx - j * nx * mA, A.vy - j * ny * mA
  B.vx, B.vy = B.vx + j * nx * mB, B.vy + j * ny * mB
  A.yawRate = A.yawRate - j * raxn * iA
  B.yawRate = B.yawRate + j * rbxn * iB

  -- tangential friction
  local tx, ty = -ny, nx
  local vt = rvx * tx + rvy * ty
  local jt = -vt / max(1e-9, mA + mB)
  local jmax = p.contact_friction * j
  if jt > jmax then jt = jmax elseif jt < -jmax then jt = -jmax end
  A.vx, A.vy = A.vx - jt * tx * mA, A.vy - jt * ty * mA
  B.vx, B.vy = B.vx + jt * tx * mB, B.vy + jt * ty * mB

  ev.impulse = j
  local wob = min(1, closing / 8 + 0.2)
  if A.wobble < wob then A.wobble = wob end
  if B.wobble < wob then B.wobble = wob end
  return ev
end

return Contact
