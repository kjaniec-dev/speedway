-- Speedway motorcycle: lightweight top-down two-axle "simcade" model.
--
-- Key ideas:
--  * Heading and velocity are separate; lateral tyre forces come from slip angles.
--  * Tyre curve: linear-ish build-up to a peak, then progressive fall-off to a sliding level.
--  * Rear friction circle: drive force eats rear side grip, so throttle swings the rear
--    out (throttle steer) and lifting lets it grip again. This is the core speedway skill.
--  * No brakes. Off-throttle = engine braking + drag; sliding sideways scrubs speed.
--  * Digital steering is ramped inside the sim (identical for humans and AI). The front
--    wheel angle = auto opposite-lock assist + rider intent.
--  * Button B (slide): weight shift. Lowers rear grip and adds yaw torque with steering.
--
-- State is a plain table (serializable). Pure Lua 5.1.
local mathx = require("src.core.mathx")
local Track = require("src.sim.track")
local Surface = require("src.sim.surface")

local sqrt, atan, atan2, cos, sin, abs, max, min =
  math.sqrt, math.atan, math.atan2, math.cos, math.sin, math.abs, math.max, math.min
local clamp, approach, smoothstep = mathx.clamp, mathx.approach, mathx.smoothstep

local G = 9.81

local Bike = {}

function Bike.new(x, y, heading)
  return {
    x = x, y = y, vx = 0, vy = 0, heading = heading, yawRate = 0,
    px = x, py = y, pheading = heading, -- previous tick, for render interpolation
    steer = 0, throttle = 0, slideHeld = false,
    steerAngle = 0, ax = 0,
    -- telemetry (derived each tick)
    speed = 0, beta = 0, alphaF = 0, alphaR = 0, gripUse = 0, mu = 1,
    sliding = false, spin = false, lean = 0, latG = 0,
    s = 0, d = 0, u = 0, width = 1, trackIdx = nil, onGrass = false,
    impact = 0, impactTotal = 0,
    -- standing start (G1): clutch held by B before the tape, revs, launch factor fading out
    clutch = false, revs = 0, launchK = 1, launchT = nil, launchArm = nil,
    wobble = 0, -- rear grip lost after contact (0..1), decays
  }
end

-- Launch factor on clutch release for a given rev level (see config/handling.lua).
function Bike.launchFactor(p, revs)
  if revs < p.launch_lo then
    return p.launch_cold + (1 - p.launch_cold) * revs / p.launch_lo
  elseif revs <= p.launch_hi then
    return 1
  end
  return 1 + (p.launch_limiter - 1) * (revs - p.launch_hi) / math.max(1e-6, 1 - p.launch_hi)
end

-- Normalized lateral tyre force for slip angle a (signed, opposes slip).
local function tyre(a, p)
  local x = abs(a)
  local f
  if x < p.peak_slip then
    local t = x / p.peak_slip
    f = 1.5 * t - 0.5 * t * t * t
  else
    f = 1 - (1 - p.slide_ratio) * smoothstep(p.peak_slip, p.slide_slip, x)
  end
  if a > 0 then return -f end
  return f
end
Bike.tyre = tyre

local function updateTrackCoords(b, track)
  local s, d, idx, w, u = Track.project(track, b.x, b.y, b.trackIdx)
  b.s, b.d, b.trackIdx, b.width, b.u = s, d, idx, w, u
end

local function collideBoundaries(b, p, track)
  local idx = b.trackIdx
  local nx, ny = track.nx[idx], track.ny[idx]
  local r = p.radius
  local limitOut = b.width - r
  local limitIn = -track.infield + r
  local push, sgn
  if b.d > limitOut then
    push, sgn = b.d - limitOut, 1
  elseif b.d < limitIn then
    push, sgn = limitIn - b.d, -1
  else
    return 0
  end
  -- normal pointing out of the drivable area
  local cx, cy = nx * sgn, ny * sgn
  b.x, b.y = b.x - cx * push, b.y - cy * push
  local vn = b.vx * cx + b.vy * cy
  if vn <= 0 then
    b.d = b.d - sgn * push
    return 0
  end
  local tx, ty = b.vx - vn * cx, b.vy - vn * cy
  local vt = sqrt(tx * tx + ty * ty)
  local scrub = p.fence_friction * (1 + p.fence_restitution) * vn
  local keep = vt > 1e-6 and max(0, vt - scrub) / vt or 0
  b.vx = tx * keep - cx * vn * p.fence_restitution
  b.vy = ty * keep - cy * vn * p.fence_restitution
  b.yawRate = b.yawRate * p.fence_yaw_keep
  b.d = b.d - sgn * push
  return vn
end

-- Advance one fixed tick. input = { steer = -1|0|1, throttle = bool, slide = bool }.
function Bike.step(b, input, p, dt, track, surface)
  b.px, b.py, b.pheading = b.x, b.y, b.heading

  -- controls ---------------------------------------------------------------
  local target = input.steer or 0
  local rate = (target == 0 or target * b.steer < 0) and p.steer_return or p.steer_rate
  b.steer = approach(b.steer, target, rate * dt)
  local thrTarget = input.throttle and 1 or 0
  b.throttle = approach(b.throttle, thrTarget,
    (thrTarget > b.throttle and p.throttle_rise or p.throttle_fall) * dt)
  b.slideHeld = input.slide and true or false

  -- clutch (standing start): the bike is held in place while revs build; releasing it
  -- starts a launch whose strength depends on the revs at that moment.
  if input.clutch then
    b.clutch = true
    local rev = thrTarget > 0 and p.rev_rise or -p.rev_fall
    b.revs = clamp(b.revs + rev * dt, 0, 1)
    b.vx, b.vy, b.yawRate, b.ax = 0, 0, 0, 0
    b.speed, b.beta, b.sliding, b.spin, b.impact = 0, 0, false, false, 0
    local _, _, _, w, u = Track.project(track, b.x, b.y, b.trackIdx)
    b.width, b.u = w, u
    return
  elseif b.clutch then
    b.clutch = false
    -- the launch starts when the throttle is first open after release
    b.launchArm = input.auto and p.launch_auto or Bike.launchFactor(p, b.revs)
    b.revs = 0
  end
  if b.launchArm and thrTarget > 0 then
    b.launchK, b.launchT, b.launchArm = b.launchArm, 0, nil
  end
  if b.launchT then
    b.launchT = b.launchT + dt
    if b.launchT >= p.launch_time then b.launchT = nil end
  end
  if b.wobble > 0 then b.wobble = math.max(0, b.wobble - 2.5 * dt) end

  -- body frame velocity ----------------------------------------------------
  local h = b.heading
  local ch, sh = cos(h), sin(h)
  local vx = b.vx * ch + b.vy * sh   -- forward
  local vy = -b.vx * sh + b.vy * ch  -- leftward
  local speed = sqrt(vx * vx + vy * vy)
  local yaw = b.yawRate
  local a, rr = p.cg_front, p.cg_rear
  local L = a + rr
  local m = p.mass

  -- surface ------------------------------------------------------------------
  local grip, loose, grassDrag = Surface.sample(surface, b.s, b.u)
  b.onGrass = b.u < 0
  local mu = p.mu * (1 + (grip - 1) * p.surface_influence)
  b.mu = mu

  -- loads (with lagged longitudinal transfer) --------------------------------
  local mg = m * G
  local Nr = mg * a / L + m * b.ax * p.cg_height / L * p.weight_transfer
  Nr = clamp(Nr, 0.25 * mg, 0.92 * mg)
  local Nf = mg - Nr

  -- front tyre ---------------------------------------------------------------
  -- Steering blends two mappings (steer_assist 0..1):
  --  direct:   front wheel angle = castor self-alignment + intent * speed-limited angle
  --  assisted: intent asks for a yaw rate the tyres can plausibly deliver at this speed;
  --            the front wheel is set relative to its own velocity to chase that rate.
  --            Forces still come only from the tyres, so slides, understeer and
  --            throttle effects remain physical.
  local slideActive = b.slideHeld and p.slide_mode ~= "natural"
  local vxa = max(abs(vx), p.slip_speed_min)
  local frontVelAngle = atan((vy + yaw * a) / vxa)
  local steerMax = p.steer_max / (1 + speed / p.steer_speed_ref)
  local direct = p.castor * frontVelAngle + b.steer * steerMax -- trail self-aligns the wheel
  local yawMax = min(speed / p.turn_radius_min, p.turn_accel / max(speed, 0.5))
  if slideActive then yawMax = yawMax * p.slide_turn end
  local yawTarget = b.steer * yawMax
  local rel = clamp(p.yaw_gain * (yawTarget - yaw), -p.steer_rel_max, p.steer_rel_max)
  local assisted = frontVelAngle + rel
  local assist = p.steer_assist * smoothstep(0.5, 3, speed)
  local delta = clamp(assist * assisted + (1 - assist) * direct, -p.steer_lock, p.steer_lock)
  b.steerAngle = delta
  local alphaF = frontVelAngle - delta
  local FfLat = tyre(alphaF, p) * mu * p.front_grip * Nf

  -- rear tyre ----------------------------------------------------------------
  local muR = mu * p.rear_grip * (slideActive and p.slide_grip or 1) * (1 - p.contact_wobble * b.wobble)
  local Fmax = muR * Nr
  local vfwd = max(vx, 0)
  local drive = b.throttle * min(p.engine_force, p.engine_power / max(vfwd, 1))
  local Fx = drive - (1 - b.throttle) * p.engine_brake * vfwd
  local spin = false
  if Fx > Fmax then Fx, spin = Fmax, true elseif Fx < -Fmax then Fx = -Fmax end
  if b.launchT and Fx > 0 then
    -- launch factor fades to 1 over the last 30 % of launch_time
    local t = b.launchT / p.launch_time
    Fx = Fx * (b.launchK + (1 - b.launchK) * smoothstep(0.7, 1, t))
  end
  local coupling = p.friction_circle
  if p.slide_mode == "assisted" and not b.slideHeld then coupling = p.assisted_circle end
  local cFx = coupling * Fx
  local latCap = sqrt(max(0, Fmax * Fmax - cFx * cFx))
  local alphaR = atan((vy - yaw * rr) / vxa)
  local FrLat = clamp(tyre(alphaR, p) * Fmax, -latCap, latCap)

  -- body forces & yaw torque -------------------------------------------------
  local sd, cd = sin(delta), cos(delta)
  local Fbx = Fx - FfLat * sd
  local Fby = FrLat + FfLat * cd
  local torque = a * FfLat * cd - rr * FrLat - p.yaw_damping * yaw

  local beta = 0
  if speed > 1 then beta = atan2(vy, vx) end
  if slideActive and b.steer ~= 0 then
    torque = torque + p.slide_torque * b.steer * min(speed / 5, 1)
  end
  local soft = p.stability_angle
  local excess = beta - clamp(beta, -soft, soft)
  if excess ~= 0 then
    torque = torque + p.stability * p.stability_torque * excess
  end

  -- integrate (semi-implicit Euler) -----------------------------------------
  local Fwx = Fbx * ch - Fby * sh
  local Fwy = Fbx * sh + Fby * ch
  b.vx = b.vx + Fwx / m * dt
  b.vy = b.vy + Fwy / m * dt

  -- resistive forces applied as a speed reduction (never reverses motion)
  local sp = sqrt(b.vx * b.vx + b.vy * b.vy)
  if sp > 0 then
    local decel = p.drag * sp * sp / m + (p.rolling + loose * p.loose_drag + grassDrag) * G
    local ns = max(0, sp - decel * dt)
    if ns < 0.05 and b.throttle < 0.05 then ns = 0 end
    b.vx, b.vy = b.vx * ns / sp, b.vy * ns / sp
  end

  b.yawRate = yaw + torque / p.yaw_inertia * dt
  if sp < 0.3 and b.throttle < 0.05 then b.yawRate = b.yawRate * 0.8 end
  b.heading = mathx.wrapAngle(b.heading + b.yawRate * dt)
  b.x = b.x + b.vx * dt
  b.y = b.y + b.vy * dt
  b.ax = b.ax + (Fbx / m - b.ax) * min(1, dt * 20)

  -- track & boundaries -------------------------------------------------------
  updateTrackCoords(b, track)
  local hit = collideBoundaries(b, p, track)
  b.impact = hit
  b.impactTotal = b.impactTotal + hit

  -- telemetry ------------------------------------------------------------------
  b.speed = sqrt(b.vx * b.vx + b.vy * b.vy)
  b.beta = beta
  b.alphaF, b.alphaR = alphaF, alphaR
  b.gripUse = Fmax > 0 and sqrt(Fx * Fx + FrLat * FrLat) / Fmax or 0
  b.spin = spin
  b.sliding = b.speed > 3 and abs(beta) > p.slide_threshold
  b.latG = Fby / mg
  b.lean = b.lean + (clamp(atan(Fby / mg), -0.9, 0.9) - b.lean) * min(1, dt * 12)
end

-- A fallen bike: slides to a halt under strong ground friction (input ignored), keeps
-- spinning briefly, still bounces off the fence. decel in m/s^2, spin in rad/s.
function Bike.tumble(b, decel, dt, track, p)
  b.px, b.py, b.pheading = b.x, b.y, b.heading
  b.steer, b.throttle, b.slideHeld = 0, 0, false
  local sp = sqrt(b.vx * b.vx + b.vy * b.vy)
  if sp > 0 then
    local ns = max(0, sp - decel * dt)
    b.vx, b.vy = b.vx * ns / sp, b.vy * ns / sp
  end
  b.yawRate = b.yawRate * max(0, 1 - 2.2 * dt)
  b.heading = mathx.wrapAngle(b.heading + b.yawRate * dt)
  b.x, b.y = b.x + b.vx * dt, b.y + b.vy * dt
  b.ax = 0
  updateTrackCoords(b, track)
  local hit = collideBoundaries(b, p, track)
  b.impact = hit
  b.speed = sqrt(b.vx * b.vx + b.vy * b.vy)
  b.sliding, b.spin, b.beta = false, false, 0
  b.lean = b.lean * (1 - min(1, dt * 6))
end

-- Stand a fallen bike up again: stopped, facing the direction of travel, kept inside
-- the track (margin metres from kerb and fence).
function Bike.remount(b, track, margin)
  updateTrackCoords(b, track)
  local d = clamp(b.d, margin, b.width - margin)
  b.x, b.y = Track.pointAt(track, b.s, d)
  b.heading = Track.headingAt(track, b.s)
  b.vx, b.vy, b.yawRate, b.ax = 0, 0, 0, 0
  b.steer, b.throttle, b.lean, b.wobble = 0, 0, 0, 0
  b.clutch, b.revs, b.launchT, b.launchArm = false, 0, nil, nil
  b.px, b.py, b.pheading = b.x, b.y, b.heading
  b.trackIdx = nil
  updateTrackCoords(b, track)
end

-- Place a bike at track coordinates, facing the direction of travel, at rest.
function Bike.place(b, track, s, d)
  b.x, b.y = Track.pointAt(track, s, d)
  b.heading = Track.headingAt(track, s)
  b.vx, b.vy, b.yawRate, b.ax = 0, 0, 0, 0
  b.steer, b.throttle, b.lean = 0, 0, 0
  b.px, b.py, b.pheading = b.x, b.y, b.heading
  b.trackIdx = nil
  updateTrackCoords(b, track)
end

Bike.velocityAngle = function(b)
  if b.speed < 0.05 then return b.heading end
  return atan2(b.vy, b.vx)
end

return Bike
