-- Observer: a READ-ONLY view of the simulation for the audio layer. It copies nothing into the simulation and writes
-- nothing to it; it fills one reusable snapshot table per frame from a Session (src/app/session.lua), the world
-- events of the frame and the human slots. Pure Lua 5.1, no LÖVE.
--
-- The snapshot (fields read by engine_model / cues / crowd / music):
--   snap.valid        a heat is on screen (session.state == "heat"; "result" keeps the last heat for a moment)
--   snap.state        session.state
--   snap.heat         the Heat table (identity changes when a new heat is built)
--   snap.phase        heat.phase  grid|ready|tape|racing|finishing|stopped|done
--   snap.flag         heat.flag   red|green|none|yellow|chequered
--   snap.tapeState    heat.tape.state  down|rising|up
--   snap.raceT        seconds since the tape rose (0 before)
--   snap.restarts, snap.startNo, snap.decisions (the heat's list, read only), snap.nDecisions
--   snap.laps, snap.lastLap (the leader has begun the final lap; same predicate as the HUD banner)
--   snap.order        rider indices, leader first (refreshed 4 times a second)
--   snap.riders[i]    per rider: slot, bike (read only reference), speed, throttle, revs, clutch, launching, spin,
--                     gripUse, alphaR, sliding, impact, onGrass, loose, fall, fallen, out, finished, finishT, human,
--                     pan (-1..1 from the position across the stadium), x, y, dist
--   snap.events       the frame's world events (contact | fall | recover), read only
local Surface = require("src.sim.surface")

local Observe = {}
Observe.__index = Observe

local HZ = 120
local max = math.max

function Observe.new()
  return setmetatable({
    snap = { riders = {}, order = {}, valid = false, nRiders = 0, events = {} },
    orderT = 0,
  }, Observe)
end

local function lessThan(world, hriders)
  return function(a, b)
    local ha, hb = hriders[a], hriders[b]
    if ha.finished ~= hb.finished then return ha.finished and true or false end
    if ha.finished then
      if ha.finishTime ~= hb.finishTime then return ha.finishTime < hb.finishTime end
      return a < b
    end
    local da, db = world.riders[a].dist, world.riders[b].dist
    if da ~= db then return da > db end
    return a < b
  end
end

-- session: the Session (or nil); events: list of world events of this frame (or nil); humans: { [slot] = true }.
function Observe:read(session, events, humans, dt)
  local snap = self.snap
  snap.events = events or snap.events
  local heat = session and session.heat
  if not heat or not (session.state == "heat" or session.state == "result") then
    snap.valid = false
    snap.heat = nil
    snap.state = session and session.state or nil
    snap.nRiders = 0
    return snap
  end
  local w = heat.world
  snap.valid = true
  snap.state = session.state
  snap.heat = heat
  snap.phase, snap.flag, snap.tapeState = heat.phase, heat.flag, heat.tape and heat.tape.state or "down"
  snap.restarts, snap.startNo = heat.restarts or 0, heat.startNo or 0
  snap.decisions, snap.nDecisions = heat.decisions, #heat.decisions
  snap.laps = heat.laps
  snap.raceT = heat.raceStartTick and (w.tick - heat.raceStartTick) / HZ or 0
  snap.tick = w.tick

  local len = heat.track.length
  local b = heat.track.bounds
  local cx, hx = 0, 1
  if b then cx, hx = (b.minX + b.maxX) / 2, max(1, (b.maxX - b.minX) / 2) end

  local lead = 0
  local n = #heat.riders
  snap.nRiders = n
  local anyHuman = false
  for i = 1, n do
    local hr, rr = heat.riders[i], w.riders[i]
    local bk = rr.bike
    local r = snap.riders[i]
    if not r then r = {}; snap.riders[i] = r end
    r.i, r.slot, r.bike, r.rider, r.hr = i, hr.slot or i, bk, rr, hr
    r.speed, r.throttle, r.revs, r.clutch = bk.speed, bk.throttle, bk.revs, bk.clutch
    r.launching = bk.launchT ~= nil
    r.spin, r.gripUse, r.alphaR, r.sliding, r.impact = bk.spin, bk.gripUse, bk.alphaR, bk.sliding, bk.impact
    r.beta, r.onGrass = bk.beta, bk.onGrass
    r.fall, r.fallen, r.out = rr.fall, rr.fall ~= nil, rr.out and true or false
    r.finished = hr.finished and true or false
    r.finishT = (hr.finishTick and (w.tick - hr.finishTick) / HZ) or 0
    local human = (humans and humans[r.slot]) or (session.human and session.human[r.slot]) or false
    r.human = human and true or false
    if r.human then anyHuman = true end
    r.x, r.y, r.dist = bk.x, bk.y, rr.dist
    local loose = 0
    if bk.u and not bk.onGrass and w.surface then
      local _, l = Surface.sample(w.surface, bk.s or 0, bk.u)
      loose = l or 0
    end
    r.loose = loose
    local pan = (bk.x - cx) / hx
    if pan > 1 then pan = 1 elseif pan < -1 then pan = -1 end
    r.pan = pan * 0.8
    if not hr.excluded and rr.dist and rr.dist > lead then lead = rr.dist end
  end
  snap.anyHuman = anyHuman
  snap.leaderDist = lead
  snap.lastLap = heat.phase == "racing" and heat.laps > 0 and lead - (heat.laps - 1) * len >= 0

  -- order (leader first), refreshed 4 times a second without allocating
  self.orderT = self.orderT + (dt or 0)
  if self.orderT >= 0.25 or #snap.order ~= n then
    self.orderT = 0
    local order = snap.order
    for i = 1, n do order[i] = i end
    for i = n + 1, #order do order[i] = nil end
    local less = lessThan(w, heat.riders)
    for i = 2, n do -- insertion sort (n <= 4)
      local v, j = order[i], i - 1
      while j >= 1 and less(v, order[j]) do order[j + 1] = order[j]; j = j - 1 end
      order[j + 1] = v
    end
  end
  return snap
end

return Observe
