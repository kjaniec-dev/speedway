-- Engine model: derives what the engine sounds like (rpm, load, loudness, rasp, wheelspin, overrun) from the state the
-- simulation already exposes. There is NO rpm or wheelspin variable in the simulation and none is added: everything
-- here is audio-side and READ-ONLY with respect to the simulation. Pure Lua 5.1, no randomness, no LÖVE.
--
-- Inputs per rider and frame (plain numbers/booleans, filled by src/audio/observe.lua):
--   speed        bike.speed (m/s)
--   throttle     bike.throttle (0..1, the simulation's own ramp)
--   revs         bike.revs (0..1, clutch revs, only meaningful while clutch)
--   clutch       bike.clutch (the bike is held and the engine free-revs: before the tape)
--   launching    bike.launchT ~= nil (the first 1.4 s after the clutch was dropped)
--   spin         bike.spin (drive force is saturating the rear tyre)
--   gripUse      bike.gripUse (rear friction use, 0..1+)
--   alphaR       bike.alphaR (rear slip angle, rad)
--   sliding      bike.sliding
--   fallen       rider.fall ~= nil
--   out          rider.out (excluded from the heat: silent)
--   stopped      heat.phase == "stopped" or red flag: engines drop to idle
--   finished     the rider has taken the flag (throttle-off overrun, fading to idle)
--   finishT      seconds since that rider finished
--
-- Outputs (fields of the model, read by engine_voice.lua and the tests):
--   rpm       smoothed engine speed (fast attack, slower release)
--   load      0..1: 1 = firing under load (ON loop), 0 = overrun (OFF loop)
--   gain      0..1: loudness before bus/rider rules
--   rasp      0..1: roughness (slide, wheelspin, limiter): pitch/gain flutter depth in the voice
--   spinAmt   0..1: smoothed wheelspin amount (also rpm excess)
--   overrun   0..1: strength of the throttle-off state at high rpm (more crackle)
--   alive     false while the engine is dead (fallen, out)
--   limiter   true while sitting on the rev limiter
--   pitchMul  >= 1: short pitch spike at a crash (wheel off the ground)
--
-- How rpm is derived (docs/g3/AUDIO.md, "Engine and runtime", has the audit):
--   clutch held (before the tape; Arcade auto-clutch and Simulation manual clutch alike: the simulation raises `revs`
--     while A is held and the bike is held in place):  rpm = idle + (limit - idle) * revs
--   racing: the bike has one fixed gear, so rpm follows road speed:  idle + (limit - idle) * speed / vRef
--     + a clutch-slip rpm after the launch (the engine does not sag to road rpm while the clutch bites)
--     + a wheelspin excess when the throttle saturates the rear tyre (spin / gripUse) or the rear is sliding
--     + a small droop when the throttle is closed (engine braking).
local EngineModel = {}

local max, min, abs = math.max, math.min, math.abs

EngineModel.PARAMS = {
  idle = 2300,           -- rpm
  limit = 10500,         -- rev limiter
  vRef = 16.0,           -- m/s at which road rpm reaches the limiter (the fastest bike tops out near 15 m/s, audit)
  attackTau = 0.060,     -- s: rpm smoothing when rising
  releaseTau = 0.150,    -- s: rpm smoothing when falling
  slipFloor = 7000,      -- rpm: the clutch slip never starts below this when a launch is made from revs
  slipDecay = 1100,      -- rpm per second the slip rpm falls once the road catches up or the throttle is closed
  slipMaxSpeed = 7.5,    -- m/s: above this the clutch is fully engaged
  spinRpm = 0.10,        -- wheelspin raises rpm by this share
  slideRpm = 0.06,       -- extra rpm share while the rear is sliding sideways on the throttle
  droop = 0.05,          -- rpm share lost with the throttle fully closed (engine braking)
  loadAttack = 0.040,    -- s
  loadRelease = 0.090,   -- s
  idleLoad = 0.75,       -- load floor at idle (an idling engine fires: it does not crackle in overrun)
  aliveFall = 0.070,     -- s: gain collapse time at a crash (<= 80 ms)
  aliveRise = 0.300,     -- s: fade-in after a restart
  crashSpike = 0.28,     -- pitch spike (share) at a crash
  crashSpikeT = 0.060,   -- s
  finishLift = 0.5,      -- load fades to this within finishLoadT after the flag
  finishLoadT = 0.8,
  finishRpmT = 4.0,      -- s for the rpm to fall to idle after the flag
}

local function approachExp(cur, target, dt, tau)
  if tau <= 0 then return target end
  return cur + (target - cur) * (1 - math.exp(-dt / tau))
end
EngineModel.approachExp = approachExp

local function clamp(x, a, b) if x < a then return a elseif x > b then return b end return x end

-- Road rpm of a bike at `speed` (the fixed-gear relation, no slip).
function EngineModel.roadRpm(speed, P)
  P = P or EngineModel.PARAMS
  return P.idle + (P.limit - P.idle) * clamp(speed / P.vRef, 0, 1.25)
end

function EngineModel.new(opts)
  opts = opts or {}
  local P = opts.params or EngineModel.PARAMS
  return {
    P = P,
    rpm = P.idle, load = 0.5, gain = 0, rasp = 0, spinAmt = 0, overrun = 0,
    alive = false, limiter = false, pitchMul = 1,
    aliveGain = 0,         -- 0..1 envelope behind `alive`
    slipRpm = 0, wasClutch = false, wasFallen = false,
    spikeT = 0,
    throttleAvg = 0,
    released = false,      -- edge: the clutch was just dropped (consumed by whoever reads it)
    crashed = false,       -- edge: the rider just fell
    recovered = false,     -- edge: the rider just got up
  }
end

-- Advance the model by dt seconds with the inputs described at the top.
function EngineModel.update(m, dt, inp)
  local P = m.P
  m.released, m.crashed, m.recovered = false, false, false
  if dt <= 0 then return m end
  if dt > 0.1 then dt = 0.1 end

  local dead = inp.fallen or inp.out
  if dead and not m.wasFallen then
    m.crashed = inp.fallen and true or false
    m.spikeT = P.crashSpikeT
  elseif not dead and m.wasFallen then
    m.recovered = true
    m.rpm = P.idle -- restarted engine: idle, then the usual smoothing takes over
    m.slipRpm = 0
  end
  m.wasFallen = dead and true or false

  -- alive envelope: collapses within aliveFall at a crash, fades in slowly after a restart
  if dead then
    m.aliveGain = max(0, m.aliveGain - dt / P.aliveFall)
  else
    m.aliveGain = min(1, m.aliveGain + dt / P.aliveRise)
  end
  m.alive = m.aliveGain > 0.001
  if m.spikeT > 0 then
    m.spikeT = max(0, m.spikeT - dt)
    m.pitchMul = 1 + P.crashSpike * (m.spikeT / P.crashSpikeT)
  else
    m.pitchMul = 1
  end

  -- rpm target ---------------------------------------------------------------------------------------------
  local speed, thr = inp.speed or 0, clamp(inp.throttle or 0, 0, 1)
  local target
  local spinNow = 0
  local limiter
  if inp.clutch then
    target = P.idle + (P.limit - P.idle) * clamp(inp.revs or 0, 0, 1)
    limiter = (inp.revs or 0) >= 0.97
    m.wasClutch = true
    m.slipRpm = 0
    m.launchRevs = target
  else
    if m.wasClutch then
      -- the clutch was just dropped: the engine keeps its revs (sagging a little) while the tyre takes the load
      m.wasClutch = false
      m.released = true
      m.slipRpm = max(m.rpm * 0.94, P.slipFloor)
    end
    local road = EngineModel.roadRpm(speed, P)
    -- slip rpm: held while the throttle is open and the bike is still slow, then it falls away
    if m.slipRpm > 0 then
      if thr > 0.25 and speed < P.slipMaxSpeed then
        m.slipRpm = m.slipRpm - dt * P.slipDecay * 0.25 -- barely sags while on the throttle
      else
        m.slipRpm = m.slipRpm - dt * P.slipDecay
      end
      if m.slipRpm <= road then m.slipRpm = 0 end
    elseif thr > 0.6 and speed < 2.5 and not inp.finished then
      -- a standing re-start after a stop (no clutch lever in the model): the clutch slips, the engine revs up
      local free = P.idle + (P.slipFloor - P.idle) * min(1, thr)
      m.slipRpm = free
    end
    target = max(road, m.slipRpm)
    -- wheelspin: drive force saturating the rear tyre (spin flag, gripUse) and rear sliding on the throttle
    local grip = clamp(((inp.gripUse or 0) - 0.85) / 0.15, 0, 1)
    spinNow = max(inp.spin and 1 or 0, grip) * thr
    local slide = clamp((abs(inp.alphaR or 0) - 0.18) / 0.30, 0, 1) * thr
    target = target * (1 + P.spinRpm * spinNow + P.slideRpm * slide)
    target = target * (1 - P.droop * (1 - thr) * clamp((speed - 1) / 4, 0, 1))
    m.slideNow = slide
    limiter = target >= P.limit * 0.985
  end
  if inp.finished then
    local k = clamp((inp.finishT or 0) / P.finishRpmT, 0, 1)
    target = target + (P.idle - target) * k
    spinNow = 0
  end
  if inp.stopped then target = P.idle; spinNow = 0 end
  target = clamp(target, P.idle * 0.9, P.limit)

  m.rpm = approachExp(m.rpm, target, dt, target > m.rpm and P.attackTau or P.releaseTau)
  m.limiter = limiter and not inp.stopped
  m.spinAmt = approachExp(m.spinAmt, spinNow, dt, 0.12)

  -- load: 1 = pulling, 0 = overrun --------------------------------------------------------------------------
  local loadTarget = thr
  if inp.finished then
    loadTarget = min(loadTarget, P.finishLift * (1 - clamp((inp.finishT or 0) / P.finishLoadT, 0, 1)))
  end
  if inp.stopped then loadTarget = 0 end
  local rpmN = clamp((m.rpm - P.idle) / (P.limit - P.idle), 0, 1)
  local floorLoad = P.idleLoad * clamp(1 - (m.rpm - P.idle) / 2000, 0, 1)
  if inp.stopped then floorLoad = P.idleLoad end
  loadTarget = max(loadTarget, floorLoad)
  m.load = approachExp(m.load, loadTarget, dt, loadTarget > m.load and P.loadAttack or P.loadRelease)

  m.overrun = clamp((1 - m.load) * clamp((m.rpm - 3500) / 4500, 0, 1), 0, 1)

  -- loudness -------------------------------------------------------------------------------------------------
  local gRpm = 0.42 + 0.58 * rpmN ^ 0.9
  local gLoad = 0.90 + 0.10 * m.load
  m.gain = gRpm * gLoad * m.aliveGain
  if inp.stopped then m.gain = m.gain * 0.85 end

  -- rasp ----------------------------------------------------------------------------------------------------
  local rasp = 0.30 * m.spinAmt + 0.55 * (m.slideNow or 0) + (inp.sliding and 0.15 or 0) + (m.limiter and 0.35 or 0)
  m.rasp = clamp(rasp, 0, 1)
  return m
end

-- Fresh input table with neutral values (callers reuse one table per rider).
function EngineModel.blank()
  return {
    speed = 0, throttle = 0, revs = 0, clutch = true, launching = false, spin = false, gripUse = 0, alphaR = 0,
    sliding = false, fallen = false, out = false, stopped = false, finished = false, finishT = 0,
  }
end

return EngineModel
