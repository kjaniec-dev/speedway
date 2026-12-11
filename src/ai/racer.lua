-- Race AI (G1). Same physics, same digital actions, same rules as a human: it presses
-- the stick, A and B and nothing else (no teleporting, no rubber-banding, no extra grip
-- or power). Difficulty changes decision quality only: reaction time, steering
-- precision, how close to the limit it takes corners, how consistent its line is.
--
-- Layers per tick:
--   start      clutch (B) + rev control, then release after a reaction delay
--   line       personality line, optional apex shaping, traffic avoidance and passing
--   control    pure-pursuit steering taps (sigma-delta), corner-speed throttle, B in bends
-- Pure Lua 5.1.
local Track = require("src.sim.track")
local Bike = require("src.sim.bike")
local World = require("src.sim.world")
local rng = require("src.core.rng")
local mathx = require("src.core.mathx")

local sqrt, abs, max, min, atan = math.sqrt, math.abs, math.max, math.min, math.atan
local clamp = mathx.clamp
local HZ = World.HZ

local Racer = {}

-- line = lateral line (0 kerb .. 1 fence); corner = corner speed factor relative to the
-- profile's rules.ai.corner;
-- clearance = lateral gap kept to others (m); pass = how early / how close it commits to pass
Racer.PERSONALITIES = {
  inside     = { line = 0.30, corner = 0.0,  clearance = 1.25, pass = 0.8, slide = 0.0 },
  outside    = { line = 0.66, corner = 0.0,   clearance = 1.25, pass = 0.8, slide = 0.0 },
  aggressive = { line = 0.45, corner = 0.0,   clearance = 1.15, pass = 1.0, slide = 0.0 },
  technician = { line = 0.45, corner = 0.0,   clearance = 1.25, pass = 0.9, slide = 0.0 },
}
Racer.ORDER = { "technician", "aggressive", "inside", "outside" }

-- metres after the line the riders keep to their gate's lane before moving to their line
Racer.START_HOLD = 0 -- 0 = off: measured worse for gate fairness (see docs/G1-ACCEPTANCE.md)

-- opts: personality, difficulty 0..1, seed, base (rules.ai.corner), pace (rules.ai.pace[personality]),
--       line (override), slide (override 0..1)
function Racer.new(opts)
  opts = opts or {}
  local pers = Racer.PERSONALITIES[opts.personality or "technician"]
  assert(pers, "unknown personality " .. tostring(opts.personality))
  local d = opts.difficulty or 0.5
  local ai = {
    personality = opts.personality or "technician",
    pers = pers, difficulty = d,
    rng = rng.new((opts.seed or 1) * 104729 + 7),
    line = opts.line or pers.line,
    slideUse = opts.slide or pers.slide,
    corner = (opts.corner or ((opts.base or 0.93) + pers.corner + (opts.pace or 0))) - 0.06 * (1 - d),
    kerbPush = opts.kerbPush or 8.0,
    holdTicks = d > 0.7 and 4 or (d > 0.35 and 5 or 7),
    react = 0.30 - 0.15 * d,
    -- state
    u = nil, acc = 0, timer = 0, steer = 0,
    passSide = 0, passUntil = 0, startNo = 0, revTarget = 0.8, revHold = false, reactTicks = nil,
    wander = 0, stuck = 0, passClosing = 0.6,
    kLat = 1.0, kCourse = 2.0, kBeta = 1.5, slideAngle = 0.25, maxSlip = 0.55, decel = 4.0,
  }
  return ai
end

local function wrapDiff(a, b, len)
  local d = b - a
  if d > len / 2 then d = d - len elseif d < -len / 2 then d = d + len end
  return d
end

local function lineRadius(track, s, u)
  local k = Track.curvatureAt(track, s)
  if k <= 0 then return nil end
  return 1 / k + u * Track.widthAt(track, s)
end

local function targetSpeed(ai, track, s, speed, mu, u)
  local horizon = max(12, speed * 1.6)
  local best = math.huge
  local dist = 0
  while dist <= horizon do
    local R = lineRadius(track, s + dist, u)
    if R then
      local v = sqrt(mu * 9.81 * R) * (ai.cornerNow or ai.corner)
      local allowed = sqrt(v * v + 2 * ai.decel * dist)
      if allowed < best then best = allowed end
    end
    dist = dist + 2
  end
  return best
end

-- Hold the revs in the sweet spot: pulse A around the target (hysteresis).
function Racer.revHold(ai, revs)
  if revs >= ai.revTarget + 0.03 then return true end
  if revs <= ai.revTarget - 0.05 then return false end
  return ai.revHold
end

-- Start procedure: returns an action while the heat has not started racing for this rider.
local function startAction(ai, heat, i, rr)
  local hr = heat.riders[i]
  if ai.startNo ~= heat.startNo then
    ai.startNo = heat.startNo
    ai.revTarget = 0.74 + 0.14 * rng.next(ai.rng)
    local spread = (ai.personality == "technician") and 0.025 or 0.07
    ai.reactTicks = max(6, math.floor((ai.react + spread * (rng.next(ai.rng) * 2 - 1)) * HZ))
    ai.revHold = false
    -- form of the day: small seeded pace variation (bigger for easier AI) keeps equal riders
    -- from forming a train that the starting gate alone decides
    local form = (rng.next(ai.rng) * 2 - 1) * 0.018 * (1.4 - ai.difficulty)
    ai.cornerNow = ai.corner + form
  end
  local b = rr.bike
  local phase = heat.phase
  if phase == "grid" then return { steer = 0, throttle = false, slide = true } end
  if phase == "ready" or phase == "tape" then
    -- hold the revs in the sweet spot: pulse A around the target
    ai.revHold = Racer.revHold(ai, b.revs)
    return { steer = 0, throttle = not ai.revHold, slide = true }
  end
  if phase == "done" or (phase == "stopped" and heat.stopKind == "start") then
    -- The heat is over, or it was stopped before the tape (false start, tape contact): this start
    -- has no race clock (raceStartTick is only set when the tape rises), so there is nothing to
    -- time a launch against. Hold still until the restart. A red flag during the race
    -- ("stopped" with stopKind "race") keeps its race clock and runs the race logic below, as
    -- before: that keeps seeded competitions reproducible.
    return { steer = 0, throttle = false, slide = false }
  end
  -- racing but the clutch has not been released: reaction time
  local since = heat.world.tick - heat.raceStartTick
  if not hr.released then
    local hold = since < ai.reactTicks
    ai.revHold = Racer.revHold(ai, b.revs)
    return { steer = 0, throttle = hold and not ai.revHold or not hold, slide = hold }
  end
  return nil
end

-- Traffic: returns the lateral target adjustment (u) and a lift request.
local function traffic(ai, heat, i, b, uWant, width)
  local w = heat.world
  local len = w.track.length
  local clear = ai.pers.clearance
  local u = uWant
  local lift = false
  local now = w.tick
  local dMin, dMax = 0.9, width - 0.9
  for j, o in ipairs(w.riders) do
    if j ~= i and not o.out and not (o.ghost and not o.fall) then
      local ob = o.bike
      local ds = wrapDiff(b.s, ob.s, len)         -- > 0: other is ahead
      local dd = ob.d - b.d                       -- > 0: other is further out
      local closing = b.speed - ob.speed
      local fallen = o.fall ~= nil
      if fallen then closing = b.speed end
      -- directly ahead on (or near) our line: pass on the free side when we are faster (or he
      -- is lying there), otherwise follow his line and keep a gap
      local look = (fallen and 18 or (7 + 2.2 * max(0, closing))) * ai.pers.pass
      local onLine = ds > 0 and ds < look and abs(dd) < clear + 0.5
      if onLine and (fallen or closing > ai.passClosing) then
        if now > ai.passUntil or ai.passSide == 0 then
          local roomOut = dMax - ob.d
          local roomIn = ob.d - dMin
          local side
          if roomOut < clear and roomIn >= clear then side = -1
          elseif roomIn < clear and roomOut >= clear then side = 1
          elseif ai.personality == "inside" then side = (roomIn >= clear) and -1 or 1
          elseif ai.personality == "outside" then side = (roomOut >= clear) and 1 or -1
          else side = (dd >= 0) and -1 or 1 end
          -- stay on the side we are already on when it is possible
          if abs(dd) > 0.4 then
            local natural = (dd > 0) and -1 or 1
            if (natural == 1 and roomOut >= clear * 0.8) or (natural == -1 and roomIn >= clear * 0.8) then
              side = natural
            end
          end
          ai.passSide, ai.passUntil = side, now + math.floor(1.6 * HZ)
        end
        u = clamp(ob.d + ai.passSide * (clear + 0.15), dMin, dMax) / width
        if ds < 3.5 and abs(dd) < 1.0 and closing > 1.5 then lift = true end
      elseif onLine and ds < 3.0 and closing > 1.0 then
        lift = true -- following: do not run into his rear wheel
      end
      -- beside us: keep the gap, never steer into him
      if abs(ds) < 2.2 then
        local gap = abs(dd)
        if gap < clear then
          local want = (b.d - (dd >= 0 and 1 or -1) * (clear - gap) * 0.9)
          local uWantNow = clamp(want / width, 0.05, 0.97)
          if dd >= 0 then u = min(u, uWantNow) else u = max(u, uWantNow) end
        end
      end
    end
  end
  return clamp(u, dMin / width, dMax / width), lift
end

function Racer.act(ai, heat, i)
  local w = heat.world
  local rr = w.riders[i]
  local b = rr.bike
  if rr.out or rr.fall then return { steer = 0, throttle = false, slide = false } end

  local pre = startAction(ai, heat, i, rr)
  if pre then return pre end

  local track, p = w.track, w.params
  local speed = b.speed
  local width = Track.widthAt(track, b.s)

  -- line: personality base with a slow seeded wander (consistency), clamped off the grass
  if ai.u == nil then ai.u = b.u end
  ai.wander = ai.wander + (rng.next(ai.rng) - 0.5) * 0.004 * (1.2 - ai.difficulty)
  ai.wander = clamp(ai.wander, -0.06, 0.06)
  local uBase = clamp(ai.line + ai.wander, 0.12, 0.92)
  -- the start: keep to the gate's lane until the first bend is behind us, then move to the line
  -- (nobody cuts across the pack while it is bunched up)
  if ai.startHeat ~= heat.startNo then
    ai.startHeat, ai.startLane, ai.u = heat.startNo, clamp(b.u, 0.1, 0.92), nil
  end
  if rr.dist < (ai.startHold or Racer.START_HOLD) then
    uBase = ai.startLane
    ai.u = ai.u or ai.startLane
  end
  -- an AI that takes over a rider already racing (controller lost, idle seat) has no line yet: start from where it is
  if ai.u == nil then ai.u = clamp(b.u, 0.12, 0.92) end
  local uWant, lift = traffic(ai, heat, i, b, uBase, width)
  -- move the working line towards the wanted one at a limited rate
  local maxStep = (ai.lineRate or 0.18) / HZ -- u per second: lateral speed stays near 2 m/s
  ai.u = ai.u + clamp(uWant - ai.u, -maxStep, maxStep)
  local u = ai.u

  -- steering: pure pursuit on the line u
  local ahead = b.s + 0.25 * speed
  local pathHeading = Track.headingAt(track, b.s + (ai.look or 0.25) * speed)
  local course = speed > 2 and Bike.velocityAngle(b) or b.heading
  local eLat = b.d - u * width
  -- stay off the infield grass: the closer to the kerb, the harder it steers outwards
  local kerbU = ai.kerbU or 0.12
  if b.u < kerbU then eLat = eLat - (kerbU - b.u) * width * ai.kerbPush end
  local offset = atan(eLat / max(6, ai.kLat * speed))
  local eCourse = mathx.wrapAngle(pathHeading + offset - course)
  local R = lineRadius(track, ahead, u)
  local ff = R and speed / R or 0
  local want = ff + ai.kCourse * eCourse
  local betaT = -ai.slideAngle * clamp(ff, 0, 1)
  want = want + ai.kBeta * (b.beta - betaT)
  local yawMax = min(speed / p.turn_radius_min, p.turn_accel / max(speed, 0.5))
  local intent = clamp(want / max(yawMax, 0.2), -1, 1)

  ai.timer = ai.timer - 1
  if ai.timer <= 0 then
    ai.timer = ai.holdTicks
    ai.acc = ai.acc + intent
    ai.steer = 0
    if ai.acc > 0.5 then ai.steer = 1; ai.acc = ai.acc - 1
    elseif ai.acc < -0.5 then ai.steer = -1; ai.acc = ai.acc + 1 end
  end

  local vt = targetSpeed(ai, track, b.s, speed, b.mu, u)
  local throttle = speed < vt
  if abs(b.beta) > ai.maxSlip then throttle = false end
  if lift then throttle = false end
  local inBend = R ~= nil
  local slide = ai.slideUse > 0 and inBend and ai.steer ~= 0 and speed > 6 and rng.next(ai.rng) < ai.slideUse
  return { steer = ai.steer, throttle = throttle, slide = slide }
end

return Racer
