-- Multi-heat competition: gate rotation, scoring, cumulative standings, ties.
-- Pure Lua 5.1, no LÖVE.
--
-- Identity: riders are slots 1..4; name, colour and human/AI belong to the slot and never
-- change with the gate. Gate rotation: gate = ((slot - 1) + (heat - 1)) % 4 + 1, so over
-- any four consecutive heats every slot rides every gate once. Gate 1 is the inside.
--
-- Points per heat come from the heat result (3-2-1-0 by finishing position, excluded
-- riders 0, void heats 0 for everybody). A heat is recorded exactly once; recording the
-- same heat again is rejected, so a restarted or interrupted heat can never score twice.
--
-- Standings ties: riders with equal points share a position (standard competition
-- ranking: 1, 2, 2, 4). With tieBreak enabled, ties are broken by most heat wins, then
-- by most second places, third places and fourth places; riders still level share the
-- position.
local Competition = {}

Competition.PRESETS = {
  quick = 1, mini = 4, gp = 8, championship = 12,
}
Competition.MIN_HEATS, Competition.MAX_HEATS = 1, 15

local COLORS = { "red", "blue", "white", "yellow" }
Competition.COLORS = COLORS

-- opts = { heats = 1..15 | preset, slots = { {name, human, personality, difficulty}, ... } (4),
--          tieBreak = bool, seed = n }
function Competition.new(opts)
  local heats = opts.heats
  if type(heats) == "string" then heats = Competition.PRESETS[heats] end
  heats = heats or Competition.PRESETS.mini
  assert(type(heats) == "number" and heats >= Competition.MIN_HEATS and heats <= Competition.MAX_HEATS
    and heats == math.floor(heats), "a competition has 1 to 15 heats")
  local c = {
    heats = heats, tieBreak = opts.tieBreak or false, seed = opts.seed or 1,
    profile = opts.profile or "arcade",
    slots = {}, results = {}, points = {}, wins = {}, places = {}, played = 0,
  }
  for s = 1, 4 do
    local o = (opts.slots and opts.slots[s]) or {}
    c.slots[s] = {
      slot = s, id = "p" .. s, color = COLORS[s],
      name = o.name or COLORS[s]:upper(),
      human = o.human or false,
      personality = o.personality, difficulty = o.difficulty,
    }
    c.points[s], c.wins[s] = 0, 0
    c.places[s] = { 0, 0, 0, 0 }
  end
  return c
end

function Competition.gateFor(slot, heat)
  return ((slot - 1) + (heat - 1)) % 4 + 1
end

function Competition.finished(c)
  return c.played >= c.heats
end

-- Number of the heat to ride next (1-based), or nil when the competition is over.
function Competition.nextHeatNo(c)
  if Competition.finished(c) then return nil end
  return c.played + 1
end

-- Riders for the next heat, in slot order, with their gates.
function Competition.nextHeat(c)
  local n = Competition.nextHeatNo(c)
  if not n then return nil end
  local riders = {}
  for s, sl in ipairs(c.slots) do
    riders[s] = {
      id = sl.id, color = sl.color, slot = s, name = sl.name, human = sl.human,
      gate = Competition.gateFor(s, n),
    }
  end
  return { heat = n, riders = riders, seed = c.seed * 1009 + n }
end

-- Record the result of heat number `heatNo` (Heat.result). Returns true, or false and a
-- reason when the heat was already recorded or is out of order.
function Competition.record(c, heatNo, result)
  if heatNo ~= c.played + 1 then
    return false, (heatNo <= c.played) and "heat already recorded" or "heat out of order"
  end
  if not result or not result.entries then return false, "no result" end
  local gained = {}
  for s = 1, 4 do gained[s] = 0 end
  for _, e in ipairs(result.entries) do
    local pts = e.excluded and 0 or (e.points or 0)
    gained[e.slot] = pts
    c.points[e.slot] = c.points[e.slot] + pts
    if result.outcome ~= "void" and not e.excluded and e.position then
      if e.position == 1 then c.wins[e.slot] = c.wins[e.slot] + 1 end
      if e.position <= 4 then c.places[e.slot][e.position] = c.places[e.slot][e.position] + 1 end
    end
  end
  c.played = c.played + 1
  c.results[c.played] = { heat = heatNo, outcome = result.outcome, gained = gained, result = result }
  return true
end

-- Standings sorted by points (and the tie-break when enabled). Each row:
-- { slot, name, color, points, wins, position, tied }
function Competition.standings(c)
  local rows = {}
  for s = 1, 4 do
    rows[s] = { slot = s, name = c.slots[s].name, color = c.slots[s].color, human = c.slots[s].human,
      points = c.points[s], wins = c.wins[s], places = c.places[s] }
  end
  local function better(a, b)
    if a.points ~= b.points then return a.points > b.points end
    if c.tieBreak then
      if a.wins ~= b.wins then return a.wins > b.wins end
      for p = 2, 4 do
        if a.places[p] ~= b.places[p] then return a.places[p] > b.places[p] end
      end
    end
    return false
  end
  table.sort(rows, function(a, b)
    if better(a, b) then return true end
    if better(b, a) then return false end
    return a.slot < b.slot -- stable display order for riders that share a position
  end)
  for i, r in ipairs(rows) do
    if i > 1 and not better(rows[i - 1], r) and not better(r, rows[i - 1]) then
      r.position = rows[i - 1].position
      r.tied = true
      rows[i - 1].tied = true
    else
      r.position = i
    end
  end
  return rows
end

-- Winners (everybody sharing first place).
function Competition.winners(c)
  local out = {}
  for _, r in ipairs(Competition.standings(c)) do
    if r.position == 1 then out[#out + 1] = r end
  end
  return out
end

return Competition
