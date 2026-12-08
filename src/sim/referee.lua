-- The referee: one deterministic module. It reads what the simulation reports (rider
-- positions, contact evidence, falls) and emits decisions with on-screen text. Rules come
-- from the profile (config/rules.lua + profile overrides). Decisions are applied by
-- Heat.apply; this module never touches the physics itself.
--
-- Decision codes: FALSE_START, WARNING, TAPE_CONTACT, CRASH, RACE_STOPPED, RESTART,
-- TIME_PENALTY, EXCLUDED, RACING_INCIDENT, CUTTING, WRONG_WAY, REPOSITION.
--
-- Responsibility for a collision comes from physical evidence only: who moved into
-- whom, from which direction, how fast. When the evidence does not clearly point at one
-- rider it is a RACING_INCIDENT and nobody is punished. Pure Lua 5.1.
local mathx = require("src.core.mathx")
local World = require("src.sim.world")
local Track = require("src.sim.track")

local abs, max, cos = math.abs, math.max, math.cos
local HZ = World.HZ

local Referee = {}

-- The heat module binds itself here (it requires this module, so no require cycle).
local Heat
function Referee.bind(heat) Heat = heat end

function Referee.new()
  return { judged = {}, falls = {} }
end

local function label(h, i)
  return h.riders[i].name
end

-- Start --------------------------------------------------------------------------------

local function canRestart(h)
  return h.restarts < h.rules.race.max_restarts
end

-- Called every tick while riders are on the grid (ready / tape phases).
function Referee.judgeStart(h)
  local w, rules = h.world, h.rules
  local r = rules.referee
  if h.phase == "grid" then return end
  for i, hr in ipairs(h.riders) do
    local rr = w.riders[i]
    if not rr.out and not hr.startFlagged then
      local moved = rr.dist - (hr.dist0 or rr.dist)
      local touching = h.world.riders[i].dist + h.params.contact_radius >= 0
      local d
      if touching then
        hr.startFlagged = true
        local excl = r.tape_contact == "exclusion"
        d = { code = "TAPE_CONTACT", rider = i, title = "TAPE CONTACT",
          detail = label(h, i) .. " TOUCHED THE TAPE",
          effect = excl and { exclude = true } or { penalty = r.tape_penalty } }
        if excl and canRestart(h) then d.effect.stop = "tape contact" end
      elseif moved > rules.start.false_move then
        hr.startFlagged = true
        local first = hr.falseStarts == 0
        d = { code = "FALSE_START", rider = i, title = "FALSE START",
          detail = label(h, i) .. " MOVED BEFORE THE TAPE", effect = { falseStart = true } }
        if first then
          if canRestart(h) then
            d.effect.warn, d.effect.stop = true, "false start"
            d.detail = d.detail .. " - WARNING AND RESTART"
          else
            d.effect.penalty = r.false_start_penalty
            d.detail = d.detail .. " - NO RESTART LEFT: +" .. r.false_start_penalty .. "S"
          end
        elseif r.false_start_repeat == "exclusion" then
          d.effect.exclude = true
          if canRestart(h) then d.effect.stop = "false start" end
          d.detail = d.detail .. " AGAIN - EXCLUDED"
        else
          d.effect.penalty = r.false_start_penalty
          d.detail = d.detail .. " AGAIN - +" .. r.false_start_penalty .. "S"
        end
      end
      if d then Heat.apply(h, d) end
    end
  end
end

-- Collision responsibility --------------------------------------------------------------

local function wrapDiff(a, b, len)
  local d = b - a
  if d > len / 2 then d = d - len elseif d < -len / 2 then d = d + len end
  return d
end

-- Judge a contact record. Returns { kind = "none" | "clear" | "ambiguous", at = rider index,
-- share = 0..1, why = text }. `at` is the rider the evidence blames.
function Referee.assessContact(ev, rules, len)
  local r = rules.referee
  if ev.closing < r.fault_min_closing then return { kind = "none", why = "slow contact" } end
  local ahead = wrapDiff(ev.sA, ev.sB, len) -- > 0: B is ahead of A
  local sgn = (ev.dB >= ev.dA) and 1 or -1  -- B further out than A
  local latA = max(0, sgn * ev.vnA)         -- moving towards the other's side
  local latB = max(0, -sgn * ev.vnB)
  if abs(ev.nt) >= 0.6 then
    -- one behind the other: normally the rider behind is responsible, unless the one in
    -- front moved across into his line
    local behind, front = ev.a, ev.b
    local latBehind, latFront = latA, latB
    if ahead < 0 then behind, front, latBehind, latFront = ev.b, ev.a, latB, latA end
    if latFront >= r.fault_lat_min and latBehind < 0.5 * latFront then
      return { kind = "clear", at = front, share = 1, why = "moved across" }
    end
    if latFront >= r.fault_lat_min and latBehind >= r.fault_lat_min then
      return { kind = "ambiguous", why = "both moved" }
    end
    return { kind = "clear", at = behind, share = 1, why = "rear contact" }
  end
  local tot = latA + latB
  if tot < r.fault_lat_min then return { kind = "ambiguous", why = "nobody steered into it" } end
  if latA >= r.fault_lat_min and latA / tot >= r.fault_share then
    return { kind = "clear", at = ev.a, share = latA / tot, why = "moved into the other" }
  elseif latB >= r.fault_lat_min and latB / tot >= r.fault_share then
    return { kind = "clear", at = ev.b, share = latB / tot, why = "moved into the other" }
  end
  return { kind = "ambiguous", why = "both closed in" }
end

-- Race ------------------------------------------------------------------------------------

local function leaderLaps(h)
  local best = 0
  for i = 1, #h.riders do
    if not h.riders[i].excluded then best = max(best, h.world.riders[i].dist) end
  end
  return best / h.track.length
end

local function faultDecision(h, ev, fall, assess)
  local r = h.rules.referee
  local at = assess.at
  local hr = h.riders[at]
  local serious = fall.serious
  local victim = (at == ev.a) and ev.b or ev.a
  local why = label(h, at) .. " - " .. assess.why:upper() .. ", " .. label(h, victim) .. " DOWN"
  if r.dangerous_exclude and serious and ev.closing >= r.dangerous_closing and assess.share >= 0.9 then
    return { code = "EXCLUDED", rider = at, title = "EXCLUDED", detail = label(h, at) .. " - DANGEROUS RIDING",
      effect = { exclude = true } }
  end
  if r.fault_first == "penalty" or serious or hr.warnings + 1 >= r.warnings_to_penalty then
    return { code = "TIME_PENALTY", rider = at, title = "TIME PENALTY +" .. r.fault_penalty .. "S",
      detail = why, effect = { penalty = r.fault_penalty } }
  end
  return { code = "WARNING", rider = at, title = "WARNING", detail = why, effect = { warn = true } }
end

local function recentFalls(h, tick, windowTicks)
  local n = 0
  for _, t in ipairs(h.ref.falls) do if tick - t <= windowTicks then n = n + 1 end end
  return n
end

-- Called every racing tick with the simulation events of that tick.
function Referee.judgeRace(h, events)
  local w, rules = h.world, h.rules
  local c = rules.crash
  local len = h.track.length

  -- tape: still a barrier right after release
  if h.phase == "racing" and Heat.tapeBlocking(h) then
    for i, hr in ipairs(h.riders) do
      if not w.riders[i].out and not hr.startFlagged and Heat.tapeClearance(h, i) <= 0 then
        hr.startFlagged = true
        local excl = rules.referee.tape_contact == "exclusion"
        Heat.apply(h, { code = "TAPE_CONTACT", rider = i, title = "TAPE CONTACT",
          detail = label(h, i) .. " TOUCHED THE TAPE",
          effect = excl and { exclude = true } or { penalty = rules.referee.tape_penalty } })
      end
    end
  end

  for _, ev in ipairs(events or {}) do
    if ev.type == "fall" and h.phase ~= "done" then
      h.ref.falls[#h.ref.falls + 1] = ev.tick
      local victim = ev.rider
      local text = ev.cause == "contact" and "CONTACT" or (ev.cause == "fence" and "FENCE" or "SLIDE")
      Heat.apply(h, { code = "CRASH", rider = victim, title = "CRASH",
        detail = label(h, victim) .. " DOWN (" .. text .. ")", effect = {} })
      local serious = ev.serious or recentFalls(h, ev.tick, math.floor(c.double_fall_window * HZ)) >= 2
      -- responsibility (contact falls only, never when a lying bike was involved)
      local cev = ev.contact
      if ev.cause == "contact" and cev and not h.ref.judged[cev] then
        h.ref.judged[cev] = true
        if not (cev.fallenA or cev.fallenB) then -- a lying bike is nobody's fault
          local assess = Referee.assessContact(cev, rules, len)
          if assess.kind == "clear" then
            local d = faultDecision(h, cev, ev, assess)
            Heat.apply(h, d)
          elseif assess.kind == "ambiguous" then
            Heat.apply(h, { code = "RACING_INCIDENT", title = "RACING INCIDENT",
              detail = "NO PENALTY - " .. assess.why:upper(), effect = {} })
          end
        end
      end
      -- serious incident: stop the heat (Simulation) while there is racing left to rerun
      if c.stop_heat and serious and h.phase == "racing" and leaderLaps(h) < rules.race.stop_before_laps then
        local eligible = Heat.eligibleCount(h)
        if eligible >= 1 then
          if canRestart(h) then
            Heat.apply(h, { code = "RACE_STOPPED", title = "RACE STOPPED",
              detail = "SERIOUS INCIDENT - " .. label(h, victim), effect = { stop = "serious incident" } })
          else
            Heat.apply(h, { code = "RACE_STOPPED", title = "RACE STOPPED",
              detail = "RESTART LIMIT REACHED - CLASSIFIED", effect = { endHeat = "restart limit" } })
          end
        end
      end
    end
  end

  -- grass shortcuts and wrong-way riding
  local order = Heat.order(h)
  for i, hr in ipairs(h.riders) do
    local rr = w.riders[i]
    if not rr.out and not hr.finished then
      local b = rr.bike
      if not rr.fall then
        if b.u < 0 then
          if not hr.onGrass then
            hr.onGrass, hr.grassM = true, 0
            for pos, idx in ipairs(order) do if idx == i then hr.grassPos = pos end end
          end
          hr.grassM = hr.grassM + b.speed / HZ
        elseif hr.onGrass then
          hr.onGrass = false
          local pos
          for p, idx in ipairs(order) do if idx == i then pos = p end end
          if hr.grassM >= rules.race.cut_grass_m and pos and hr.grassPos and pos < hr.grassPos then
            local excl = rules.referee.cutting == "exclusion"
            Heat.apply(h, { code = "CUTTING", rider = i, title = excl and "EXCLUDED" or "TIME PENALTY +" ..
              rules.referee.cutting_penalty .. "S",
              detail = label(h, i) .. " GAINED A PLACE CUTTING THE CORNER",
              effect = excl and { exclude = true } or { penalty = rules.referee.cutting_penalty } })
          end
        end
      end
      -- wrong way: heading against the direction of travel while moving
      local th = Track.headingAt(h.track, b.s)
      if not rr.fall and b.speed > 2 and cos(mathx.wrapAngle(b.heading - th)) < -0.3 then
        hr.wrongT = (hr.wrongT or 0) + 1 / HZ
        if hr.wrongT >= rules.referee.wrong_way_time then
          hr.wrongT = 0
          if rules.referee.wrong_way == "exclusion" then
            Heat.apply(h, { code = "WRONG_WAY", rider = i, title = "EXCLUDED",
              detail = label(h, i) .. " RODE THE WRONG WAY", effect = { exclude = true } })
          else
            Heat.apply(h, { code = "REPOSITION", rider = i, title = "REPOSITIONED",
              detail = label(h, i) .. " WRONG WAY", effect = { reposition = true } })
          end
        end
      else
        hr.wrongT = max(0, (hr.wrongT or 0) - 1 / HZ)
      end
    end
  end
end

return Referee
