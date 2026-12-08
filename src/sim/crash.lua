-- Crash model: falls and spin-outs happen only from physical conditions, never at
-- random: contact destabilisation (closing speed x where each bike was hit), fence
-- impact speed, and sustained body slip angle. A fallen bike slides to a halt, lies
-- there as a temporary obstacle, gets up and rides again; safeguards keep a crash from
-- chaining forever or putting a rider back into traffic. Thresholds come from the
-- profile's rules.crash. Pure Lua 5.1.
local Bike = require("src.sim.bike")
local Contact = require("src.sim.contact")

local abs, max, min = math.abs, math.max, math.min

local Crash = {}

local HZ = 120

-- How much of the closing speed destabilises bike `me` (a rider table) hit at contact
-- parameter t (0 rear axle .. 1 front axle) with unit normal (nx, ny) pointing at the
-- other bike. Driving the front wheel into something is the worst; being nudged from
-- behind the mildest; sideways contact at a wheel is in between.
function Crash.factor(me, t, nx, ny, otherFallen)
  local b = me.bike
  local c = nx * math.cos(b.heading) + ny * math.sin(b.heading)
  local front, rear = t > 0.65, t < 0.35
  local k
  if abs(c) >= 0.5 then
    if c > 0 then k = front and 1.0 or 0.7 else k = rear and 0.35 or 0.6 end
  else
    k = (front or rear) and 0.8 or 0.5
  end
  if otherFallen then k = k * 1.3 end
  if b.wobble > 0.5 then k = k * 1.2 end
  return k
end

-- Events raised inside World.step join that step's list; events raised by outside code
-- between steps (tests, scripted incidents) are delivered with the next step.
local function emit(w, ev)
  local list = w.inStep and w.events or w.pending
  list[#list + 1] = ev
end

-- Put rider i on the ground.
function Crash.fall(w, i, cause, by, destab, ev)
  local r = w.riders[i]
  local c = w.rules.crash
  if r.fall or r.out or r.grace > 0 then return false end
  local b = r.bike

  -- one incident = falls within chain_window of each other; capped at chain_max
  local sameIncident = w.lastFallTick and (w.tick - w.lastFallTick) <= c.chain_window * HZ
  local incident = sameIncident and w.incident or ((w.incident or 0) + 1)
  w.incCount = w.incCount or {}
  local count = (w.incCount[incident] or 0) + 1
  if count > c.chain_max then
    -- chain limit: the bike is only shaken (speed lost), it does not fall
    b.vx, b.vy = b.vx * 0.5, b.vy * 0.5
    b.wobble = 1
    return false
  end
  w.incCount[incident] = count
  w.incident, w.lastFallTick = incident, w.tick

  local sev = (cause == "contact") and destab / c.fall_destab
      or (cause == "fence" and destab / c.fence_speed or 1.2)
  local serious = sev >= c.serious_ratio
  local spin = 3 + 0.4 * min(destab, 12)
  if cause == "slide" then spin = spin * (b.beta >= 0 and 1 or -1) else
    spin = spin * ((b.yawRate >= 0) and 1 or -1)
  end
  b.yawRate = max(-9, min(9, b.yawRate + spin))
  b.throttle, b.steer = 0, 0
  r.fall = { t = 0, cause = cause, by = by, serious = serious, incident = incident, up = false }
  r.invMass = 1 / c.fallen_mass
  r.slipT = 0
  emit(w, {
    type = "fall", tick = w.tick, rider = i, cause = cause, by = by, destab = destab,
    serious = serious, incident = incident, count = count, contact = ev,
  })
  return true
end

-- Called with every contact evidence record.
function Crash.contact(w, ev)
  local ra, rb = w.riders[ev.a], w.riders[ev.b]
  if ev.closing < 1.0 then return end
  local c = w.rules.crash
  local da = ev.closing * Crash.factor(ra, ev.ta, ev.nx, ev.ny, rb.fall ~= nil)
  local db = ev.closing * Crash.factor(rb, ev.tb, -ev.nx, -ev.ny, ra.fall ~= nil)
  ev.destabA, ev.destabB = da, db
  -- the worse-off bike goes first, so the chain limit cannot favour a slot
  local first, second = ev.a, ev.b
  if db > da then first, second = ev.b, ev.a end
  local function check(me, other, d)
    if not w.riders[me].fall and d >= c.fall_destab then
      Crash.fall(w, me, "contact", other, d, ev)
    end
  end
  check(first, second, first == ev.a and da or db)
  check(second, first, second == ev.a and da or db)
end

-- Fence impacts and spin-outs of a bike that is still riding.
function Crash.checkSolo(w, i)
  local r = w.riders[i]
  if r.fall or r.out then return end
  local b = r.bike
  local c = w.rules.crash
  if b.impact > c.fence_speed then
    Crash.fall(w, i, "fence", nil, b.impact)
    return
  end
  if abs(b.beta) > c.spin_beta and b.speed > 5 then
    r.slipT = (r.slipT or 0) + 1 / HZ
    if r.slipT >= c.spin_time then Crash.fall(w, i, "slide", nil, abs(b.beta) * 6) end
  else
    r.slipT = max(0, (r.slipT or 0) - 2 / HZ)
  end
end

-- true when no other solid rider is close by or coming up fast from behind.
local function safeToRide(w, i)
  local r = w.riders[i]
  local b = r.bike
  local p, track = w.params, w.track
  for j, o in ipairs(w.riders) do
    if j ~= i and not o.out and not o.ghost and not o.fall then
      local ob = o.bike
      if Contact.gap(b, ob, p) < 2 * p.contact_radius + 0.8 then return false end
      local ds = b.s - ob.s
      if ds < 0 then ds = ds + track.length end
      -- a rider within 14 m behind, roughly in the same lane, moving fast
      if ds > 0 and ds < 14 and abs(ob.d - b.d) < 2.0 and ob.speed > 6 then return false end
    end
  end
  return true
end
Crash.safeToRide = safeToRide

-- Per-tick timers: lying, getting up, ghost phase after recovery.
function Crash.update(w, i)
  local r = w.riders[i]
  if r.out then return end
  local c = w.rules.crash
  local f = r.fall
  if f then
    f.t = f.t + 1
    local sec = f.t / HZ
    if not f.up and sec >= c.solid_time then
      f.up = true
      r.invMass = 1
      r.ghost = { t = 0 }
      r.bike.vx, r.bike.vy, r.bike.yawRate = 0, 0, 0
    end
    if f.up and (sec >= c.recover_time and (safeToRide(w, i) or sec >= c.recover_time + 3)) then
      Bike.remount(r.bike, w.track, 1.0)
      r.fall = nil
      r.ghost = { t = 0 }
      r.grace = math.floor(c.grace * HZ)
      emit(w, { type = "recover", tick = w.tick, rider = i })
    end
    return
  end
  if r.grace > 0 then r.grace = r.grace - 1 end
  local g = r.ghost
  if g and not g.hold then
    g.t = g.t + 1
    local sec = g.t / HZ
    if sec >= c.ghost_max or (sec >= c.ghost_min and safeToRide(w, i)) then
      r.ghost = nil
    end
  end
end

return Crash
