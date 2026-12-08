-- Line-following test driver. NOT the G1 race AI: a deliberately simple controller
-- used by automated tests, the headless sim tool and the dev autopilot.
-- It produces the same digital actions a human produces (taps the joystick using
-- sigma-delta modulation, like a skilled player feathering a digital stick).
-- Pure Lua 5.1.
local Track = require("src.sim.track")
local Bike = require("src.sim.bike")
local mathx = require("src.core.mathx")

local sqrt, abs, max, min = math.sqrt, math.abs, math.max, math.min

local LineBot = {}

-- opts: u = target lateral position (0 inside .. 1 outside), corner = speed factor,
--       slide = use button B in bends, maxSlip = body slip angle where it lifts
function LineBot.new(opts)
  opts = opts or {}
  return {
    u = opts.u or 0.4,
    corner = opts.corner or 0.88,
    decel = opts.decel or 4.0,
    kLat = opts.kLat or 1.0,
    kCourse = opts.kCourse or 2.0,
    kBeta = opts.kBeta or 1.5,
    slideAngle = opts.slideAngle or 0.25,
    maxSlip = opts.maxSlip or 0.55,
    slide = opts.slide or false,
    acc = 0, -- sigma-delta accumulator for steering
    holdTicks = opts.holdTicks or 5,
    timer = 0,
    steer = 0,
  }
end

local function lineRadius(track, s, u)
  local k = Track.curvatureAt(track, s)
  if k <= 0 then return nil end
  return 1 / k + u * Track.widthAt(track, s)
end

local function targetSpeed(bot, track, s, speed, mu)
  local horizon = max(12, speed * 1.6)
  local best = math.huge
  local dist = 0
  while dist <= horizon do
    local R = lineRadius(track, s + dist, bot.u)
    if R then
      local v = sqrt(mu * 9.81 * R) * bot.corner
      local allowed = sqrt(v * v + 2 * bot.decel * dist)
      if allowed < best then best = allowed end
    end
    dist = dist + 2
  end
  return best
end

function LineBot.act(bot, world, index)
  local b = world.riders[index].bike
  local track = world.track
  local p = world.params
  local speed = b.speed

  -- desired yaw rate = path curvature * speed + cross-track and course corrections,
  -- normalized by what a full stick deflection asks for at this speed
  local w = Track.widthAt(track, b.s)
  local ahead = b.s + 0.25 * speed
  local pathHeading = Track.headingAt(track, ahead)
  local course = speed > 2 and Bike.velocityAngle(b) or b.heading
  local eLat = b.d - bot.u * w -- positive = outside the target line
  -- aim back onto the line over a speed-dependent distance (pure-pursuit style)
  local offset = math.atan(eLat / max(6, bot.kLat * speed))
  local eCourse = mathx.wrapAngle(pathHeading + offset - course)
  local R = lineRadius(track, ahead, bot.u)
  local ff = R and speed / R or 0
  local want = ff + bot.kCourse * eCourse
  -- keep the slide angle near a target: too much slide -> ask for less rotation
  local betaT = -bot.slideAngle * mathx.clamp(ff, 0, 1)
  want = want + bot.kBeta * (b.beta - betaT)
  local yawMax = min(speed / p.turn_radius_min, p.turn_accel / max(speed, 0.5))
  local intent = mathx.clamp(want / max(yawMax, 0.2), -1, 1)

  -- sigma-delta: emit -1/0/1 so the average matches the wanted intent. Decisions are
  -- held for a few ticks, like human taps (a 1-tick tap barely moves the ramped steer).
  bot.timer = bot.timer - 1
  if bot.timer <= 0 then
    bot.timer = bot.holdTicks
    bot.acc = bot.acc + intent
    bot.steer = 0
    if bot.acc > 0.5 then bot.steer = 1; bot.acc = bot.acc - 1
    elseif bot.acc < -0.5 then bot.steer = -1; bot.acc = bot.acc + 1 end
  end
  local steer = bot.steer

  local vt = targetSpeed(bot, track, b.s, speed, b.mu)
  local throttle = speed < vt
  if abs(b.beta) > bot.maxSlip then throttle = false end
  local inBend = R ~= nil
  return { steer = steer, throttle = throttle, slide = bot.slide and inBend and steer ~= 0 and speed > 6 }
end

return LineBot
