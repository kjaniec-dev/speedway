-- Referee and race-status presentation model (pure Lua, no LOVE): which decision is shown how, for
-- how long, in which colour with which icon, and how simultaneous decisions stack. The drawing
-- lives in raceview.lua; this module only reads the heat and answers "what is on screen now".
--
-- Every decision code the referee or the heat can emit has a SPEC here (tests/test_hud.lua checks that
-- the list stays complete against src/sim/referee.lua and src/sim/heat.lua).
--
-- Stacking rules:
--   * the main banner is the active decision with the highest `prio`; equal priority: the newest;
--   * every other active decision becomes a compact line below it (newest first, at most 3);
--   * `compact` decisions (CRASH, RACING_INCIDENT) never take the main banner;
--   * a decision with `hold` stays up while the heat is stopped (red flag), until its restart;
--   * a decision repeated for the same rider with the same title within a second is shown once.
local World = require("src.sim.world")

local Banners = {}

local HZ = World.HZ
local abs = math.abs

-- icon: name in render/icons.lua. color: name resolved by raceview (red, yellow, orange, cyan, dim, white).
-- life: seconds on screen. prio: higher wins the main banner. head: headline (nil = decision title).
Banners.SPEC = {
  RACE_STOPPED = { icon = "redflag", color = "red", life = 5.0, prio = 100, head = "RACE STOPPED", hold = true },
  RESTART = { icon = "restart", color = "cyan", life = 3.5, prio = 95, restart = true },
  EXCLUDED = { icon = "noentry", color = "red", life = 6.0, prio = 90, head = "EXCLUDED", hold = true },
  WRONG_WAY = { icon = "uturn", color = "red", life = 6.0, prio = 85, head = "WRONG WAY", subTitle = true,
    hold = true },
  FALSE_START = { icon = "redflag", color = "red", life = 5.0, prio = 80, head = "FALSE START", hold = true },
  TAPE_CONTACT = { icon = "tape", color = "red", life = 5.0, prio = 75, head = "TAPE CONTACT", hold = true },
  TIME_PENALTY = { icon = "stopwatch", color = "yellow", life = 5.0, prio = 60 },
  CUTTING = { icon = "cut", color = "yellow", life = 5.0, prio = 55, head = "CORNER CUT", subTitle = true },
  REPOSITION = { icon = "reposition", color = "cyan", life = 3.5, prio = 45, head = "REPOSITIONED" },
  WARNING = { icon = "warn", color = "yellow", life = 4.0, prio = 40, head = "WARNING" },
  CRASH = { icon = "crash", color = "orange", life = 2.6, prio = 20, compact = true },
  RACING_INCIDENT = { icon = "info", color = "dim", life = 3.2, prio = 10, compact = true },
}

local GENERIC = { icon = "info", color = "white", life = 4.0, prio = 30 }

function Banners.spec(code)
  return Banners.SPEC[code] or GENERIC
end

Banners.GROW = 0.2 -- seconds a banner takes to grow in
Banners.FADE = 0.8 -- seconds of fade-out at the end of its life
Banners.MAX_COMPACT = 3

-- Headline and sub line of a decision (both uppercase, not yet fitted to a width).
function Banners.text(d)
  local s = Banners.spec(d.code)
  local head = s.head or d.title or d.code
  local sub = d.detail
  if s.subTitle and d.title then
    sub = d.title .. (d.detail and (" - " .. d.detail) or "")
  elseif d.code == "RESTART" and d.detail then
    sub = tostring(d.detail):upper()
  end
  return head, sub
end

-- Compact one-liner for the stacked list.
function Banners.line(d)
  local s = Banners.spec(d.code)
  local head, sub = Banners.text(d)
  if s.compact then return d.title and (d.title .. (d.detail and (" - " .. d.detail) or "")) or head end
  return head .. (sub and (" - " .. sub) or "")
end

local function lastRestartIndex(decisions)
  for k = #decisions, 1, -1 do
    if decisions[k].code == "RESTART" then return k end
  end
  return 0
end

-- Is decision number `k` (index in heat.decisions) on screen at `tick`? Returns age (s) or nil.
function Banners.age(heat, k, tick, lastRestart)
  local d = heat.decisions[k]
  local s = Banners.spec(d.code)
  local age = (tick - d.tick) / HZ
  if age < 0 then return nil end
  if age < s.life then return age end
  if s.hold and heat.phase == "stopped" and k > (lastRestart or lastRestartIndex(heat.decisions)) then
    return age
  end
  return nil
end

local active, compactList = {}, {}
local result = { main = nil, mainAge = 0, list = compactList, n = 0 }

-- What is on screen at `tick`: returns result { main = decision | nil, mainAge, list = {decision...}, ages = {}, n }.
-- The returned table is reused between calls.
function Banners.collect(heat, tick)
  local decisions = heat.decisions
  local lastRestart = lastRestartIndex(decisions)
  local nAct = 0
  for k = #decisions, 1, -1 do
    local age = Banners.age(heat, k, tick, lastRestart)
    if age then
      local d = decisions[k]
      -- duplicate suppression: same code, rider and title as a newer one within a second
      local dup = false
      for a = 1, nAct do
        local e = active[a]
        if e.d.code == d.code and e.d.rider == d.rider and e.d.title == d.title and abs(e.d.tick - d.tick) <= HZ then
          dup = true
          break
        end
      end
      if not dup and nAct < 12 then
        nAct = nAct + 1
        local e = active[nAct]
        if not e then e = {}; active[nAct] = e end
        e.d, e.age, e.k = d, age, k
      end
    end
  end
  -- main = highest prio among non-compact (newest wins a tie: the scan above runs newest first)
  local main
  for a = 1, nAct do
    local e = active[a]
    local s = Banners.spec(e.d.code)
    if not s.compact and (not main or s.prio > Banners.spec(main.d.code).prio) then main = e end
  end
  result.main = main and main.d or nil
  result.mainAge = main and main.age or 0
  local n = 0
  for a = 1, nAct do
    local e = active[a]
    if e ~= main and n < Banners.MAX_COMPACT then
      n = n + 1
      compactList[n] = e.d
      result[n] = e.age
    end
  end
  for i = n + 1, #compactList do compactList[i] = nil end
  result.n = n
  return result
end


-- Race status banners derived from the heat (no stored state, so they are right after a fast-forward
-- too): returns kind, age in seconds, or nil.
--   "go"        green flag, first 1.6 s of racing
--   "lastlap"   the leader has begun the final lap (first ~95 m of it)
--   "chequered" first rider took the flag (5 s)
Banners.GO_LIFE, Banners.LASTLAP_M, Banners.CHEQUERED_LIFE = 1.6, 95, 5.0

function Banners.leaderDist(heat)
  local best = 0
  for i = 1, #heat.riders do
    if not heat.riders[i].excluded then
      local d = heat.world.riders[i].dist
      if d > best then best = d end
    end
  end
  return best
end

function Banners.status(heat)
  local tick = heat.world.tick
  if heat.firstFinishTick and heat.phase ~= "done" then
    local age = (tick - heat.firstFinishTick) / HZ
    if age < Banners.CHEQUERED_LIFE then return "chequered", age end
    return nil
  end
  if heat.phase == "racing" then
    if heat.raceStartTick then
      local age = (tick - heat.raceStartTick) / HZ
      if age < Banners.GO_LIFE then return "go", age end
    end
    local p = Banners.leaderDist(heat) - (heat.laps - 1) * heat.track.length
    if p >= 0 and p < Banners.LASTLAP_M then return "lastlap", p / 24 end
  end
  return nil
end

-- Lap the leader is on (1..laps) and the laps in total.
function Banners.leaderLap(heat)
  local lap = math.floor(Banners.leaderDist(heat) / heat.track.length) + 1
  if lap > heat.laps then lap = heat.laps end
  if lap < 1 then lap = 1 end
  return lap, heat.laps
end

return Banners
