-- Presentation models for the result screens (pure Lua, no LOVE): heat result rows, penalty lines,
-- standings with movement arrows and heat-by-heat points, the final podium layout and the next
-- heat's gate assignment. Reads the session and competition; never changes them.
local Competition = require("src.comp.competition")
local Banners = require("src.render.banners")

local Present = {}

-- "YOU" for a lone human, "P1".."P4" (the player slot) when several people play.
function Present.humanLabel(slot, humanCount)
  if humanCount == 1 then return "YOU" end
  return "P" .. slot
end

function Present.countHumans(items)
  local n = 0
  for _, it in ipairs(items) do if it.human then n = n + 1 end end
  return n
end

-- Heat result ---------------------------------------------------------------------------------------

-- Rows in classification order. status: "finished" | "dnf" | "excluded".
function Present.resultRows(result)
  local rows = {}
  local winnerTotal
  for _, e in ipairs(result.entries) do
    if e.finished and e.total and not winnerTotal then winnerTotal = e.total end
  end
  for i, e in ipairs(result.entries) do
    local status = e.excluded and "excluded" or (e.finished and "finished" or "dnf")
    rows[i] = {
      pos = e.position, slot = e.slot, rider = e.rider, name = e.name, color = e.color, human = e.human,
      gate = e.gate, status = status, total = e.total, raw = e.rawTime, penalty = e.penalty or 0,
      laps = e.laps, points = e.points or 0, warnings = e.warnings or 0, reason = e.reason,
      gap = (status == "finished" and winnerTotal and e.total and i > 1) and (e.total - winnerTotal) or nil,
      winner = (e.position == 1 and result.outcome ~= "void") or false,
    }
  end
  return rows
end

local SHOWN = {
  FALSE_START = true, TAPE_CONTACT = true, EXCLUDED = true, TIME_PENALTY = true, WARNING = true,
  CUTTING = true, WRONG_WAY = true, REPOSITION = true, RACE_STOPPED = true,
}

-- Referee notes for the result screen: penalties, warnings, exclusions, stoppages, in order.
-- Each: { text, code, rider (heat index or nil), icon, color }.
function Present.refereeLines(result, maxLines)
  local out = {}
  local lastKey
  for _, d in ipairs(result.decisions or {}) do
    if SHOWN[d.code] then
      local key = d.code .. ":" .. tostring(d.rider) .. ":" .. tostring(d.title)
      if key ~= lastKey then
        local s = Banners.spec(d.code)
        out[#out + 1] = { text = Banners.line(d), code = d.code, rider = d.rider, icon = s.icon, color = s.color }
      end
      lastKey = key
    end
  end
  if maxLines and #out > maxLines then
    local extra = #out - maxLines + 1
    for i = #out, maxLines, -1 do out[i] = nil end
    out[maxLines] = { text = "+" .. extra .. " MORE", code = "MORE", icon = "info", color = "dim" }
  end
  return out
end

-- Standings ------------------------------------------------------------------------------------------

-- Standings as of the first `upTo` recorded heats (a fresh table; the competition is not touched).
local function standingsAt(c, upTo)
  local fake = {
    slots = c.slots, tieBreak = c.tieBreak, points = {}, wins = {}, places = {}, heats = c.heats,
  }
  for s = 1, 4 do
    fake.points[s], fake.wins[s], fake.places[s] = 0, 0, { 0, 0, 0, 0 }
  end
  for h = 1, upTo do
    local rec = c.results[h]
    for s = 1, 4 do fake.points[s] = fake.points[s] + (rec.gained[s] or 0) end
    for _, e in ipairs(rec.result.entries) do
      if rec.outcome ~= "void" and not e.excluded and e.position then
        if e.position == 1 then fake.wins[e.slot] = fake.wins[e.slot] + 1 end
        if e.position <= 4 then fake.places[e.slot][e.position] = fake.places[e.slot][e.position] + 1 end
      end
    end
  end
  return Competition.standings(fake)
end
Present.standingsAt = standingsAt

-- Rows of the cumulative table: { pos, tied, slot, name, color, human, points, wins, gained (last heat),
-- delta (places gained since the previous heat, positive = moved up), perHeat = { points per heat } }.
function Present.standingsRows(c)
  local rows = Competition.standings(c)
  local prev = {}
  if c.played >= 2 then
    for _, r in ipairs(standingsAt(c, c.played - 1)) do prev[r.slot] = r.position end
  end
  local out = {}
  for i, r in ipairs(rows) do
    local per = {}
    for h = 1, c.played do per[h] = c.results[h].gained[r.slot] or 0 end
    out[i] = {
      pos = r.position, tied = r.tied or false, slot = r.slot, name = r.name, color = r.color, human = r.human,
      points = r.points, wins = r.wins, places = r.places, perHeat = per,
      gained = c.played > 0 and (c.results[c.played].gained[r.slot] or 0) or 0,
      delta = prev[r.slot] and (prev[r.slot] - r.position) or 0,
    }
  end
  return out
end

-- Podium arrangement for the final: columns left to right show positions 2, 1, 3 (and 4th beside them).
-- Returns { { row = standings row, step = 0..3 (step height units), place = position }, ... } in column order.
function Present.podium(rows)
  local pick = { 2, 1, 3, 4 }
  local cols = {}
  for _, idx in ipairs(pick) do
    local r = rows[idx]
    if r then
      local step = math.max(0, 4 - r.pos)
      cols[#cols + 1] = { row = r, step = step, place = r.pos }
    end
  end
  return cols
end

-- Gate assignment of the next heat: riders by gate (1 = inside).
function Present.nextGates(c)
  local spec = Competition.nextHeat(c)
  if not spec then return nil end
  local list = {}
  for _, rd in ipairs(spec.riders) do list[#list + 1] = rd end
  table.sort(list, function(a, b) return a.gate < b.gate end)
  return list, spec.heat
end

-- Visible heat-by-heat columns: the last `maxCols` heats, and whether earlier ones were left out.
function Present.heatColumns(played, maxCols)
  local first = math.max(1, played - maxCols + 1)
  return first, played, first > 1
end

return Present
