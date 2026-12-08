-- Lap and sector timing from track progress (s). Times are integer ticks, converted
-- to seconds by the caller (exact, no float accumulation). Pure Lua 5.1.
--
-- A lap counts when the start line is crossed forwards after passing every sector in
-- order. Crossing the line backwards (or skipping sectors) invalidates the current lap.
local mathx = require("src.core.mathx")

local Laps = {}

Laps.SECTORS = 4

function Laps.new()
  return {
    started = false,   -- timing starts at the first forward line crossing
    lap = 0,           -- completed laps
    lapStart = 0,      -- tick when the current lap started
    sector = 1,        -- current sector (1..SECTORS)
    sectorStart = 0,
    nextSector = 2,    -- sector that must be reached next for a valid lap
    valid = true,
    lastS = nil,
    distance = 0,      -- signed distance travelled along the track
    lapTimes = {}, sectorTimes = {}, currentSectors = {},
    bestLap = nil, bestSectors = {},
    lastLap = nil,
  }
end

local function finishSector(L, tick)
  local t = tick - L.sectorStart
  L.currentSectors[L.sector] = t
  local best = L.bestSectors[L.sector]
  if not best or t < best then L.bestSectors[L.sector] = t end
  L.sectorStart = tick
end

-- Update with the rider's current s. Returns "lap" when a lap was completed.
function Laps.update(L, track, s, tick)
  local len = track.length
  local event = nil
  if L.lastS == nil then
    L.lastS = s
    L.sector = math.floor(s / len * Laps.SECTORS) + 1
    return nil
  end
  local ds = s - L.lastS
  if ds > len / 2 then ds = ds - len elseif ds < -len / 2 then ds = ds + len end
  L.distance = L.distance + ds
  local crossedForward = ds > 0 and s < L.lastS
  local crossedBackward = ds < 0 and s > L.lastS
  L.lastS = s

  if crossedBackward then
    L.valid = false
  elseif crossedForward then
    if L.started then
      finishSector(L, tick)
      if L.valid and L.nextSector > Laps.SECTORS then
        local t = tick - L.lapStart
        L.lap = L.lap + 1
        L.lapTimes[#L.lapTimes + 1] = t
        L.lastLap = t
        if not L.bestLap or t < L.bestLap then L.bestLap = t end
        event = "lap"
      end
    end
    L.started = true
    L.valid = true
    L.lapStart = tick
    L.sectorStart = tick
    L.sector = 1
    L.nextSector = 2
    L.currentSectors = {}
    return event
  end

  local sec = math.floor(mathx.wrap(s, len) / len * Laps.SECTORS) + 1
  if sec > Laps.SECTORS then sec = Laps.SECTORS end
  if sec ~= L.sector then
    if L.started and sec == L.nextSector then
      finishSector(L, tick)
      L.nextSector = L.nextSector + 1
    end
    L.sector = sec
  end
  return event
end

return Laps
