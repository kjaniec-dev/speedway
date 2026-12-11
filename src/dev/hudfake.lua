-- Dev only: put referee decisions on the HUD without having to cause them, for presentation work and
-- documentation captures. Set SPEEDWAY_HUD_FAKE to a comma list of  CODE[:slot][@age_seconds]  items,
-- for example  TIME_PENALTY:2@0.4,CRASH:1@1.5,WARNING:3  (age defaults to 0.3 s, slot to 1).
-- `PHASE=stopped` also puts the heat into the red-flag phase; `HUMAN=2` marks a rider as human on
-- screen only; `PAUSE=dev|focus|controller` shows a pause banner. The decisions have the wording the referee
-- uses (src/sim/referee.lua). Nothing here touches the simulation rules, only the decision list shown.
local World = require("src.sim.world")

local Fake = {}

local TEXT = {
  FALSE_START = { "FALSE START", "%s MOVED BEFORE THE TAPE - WARNING AND RESTART" },
  TAPE_CONTACT = { "TAPE CONTACT", "%s TOUCHED THE TAPE" },
  EXCLUDED = { "EXCLUDED", "%s - DANGEROUS RIDING" },
  TIME_PENALTY = { "TIME PENALTY +3S", "%s - MOVED INTO THE OTHER, BLUE DOWN" },
  WARNING = { "WARNING", "%s - REAR CONTACT, BLUE DOWN" },
  CRASH = { "CRASH", "%s DOWN (CONTACT)" },
  RACING_INCIDENT = { "RACING INCIDENT", "NO PENALTY - BOTH CLOSED IN" },
  RACE_STOPPED = { "RACE STOPPED", "SERIOUS INCIDENT - %s" },
  RESTART = { "RESTART 1/2", "false start" },
  CUTTING = { "TIME PENALTY +3S", "%s GAINED A PLACE CUTTING THE CORNER" },
  WRONG_WAY = { "EXCLUDED", "%s RODE THE WRONG WAY" },
  REPOSITION = { "REPOSITIONED", "%s WRONG WAY" },
}

function Fake.apply(game, spec)
  local heat = game.session.heat
  for item in tostring(spec):gmatch("[^,]+") do
    if item:match("^HUMAN=") then
      -- cosmetic only: show this rider as a human (badge, frame, tag) although the AI rides it
      local slot = tonumber(item:match("^HUMAN=(%d)"))
      if slot and heat.riders[slot] then heat.riders[slot].human = true end
    elseif item:match("^PAUSE=") then
      local kind = item:match("^PAUSE=(%w+)")
      if kind == "controller" then
        -- pretend the pad of slot 1 is gone: the game pauses itself with the CONTROLLER LOST banner
        game.lostPads = function() return { 1 } end
      else
        game.paused, game.pauseReason = true, kind
      end
    elseif item:match("^PHASE=") then
      heat.phase = item:match("^PHASE=(%w+)")
      heat.phaseTick = 0
    else
      local code, slot, age = item:match("^([A-Z_]+):?(%d*)@?([%d%.]*)$")
      local text = TEXT[code]
      if text then
        slot = tonumber(slot) or 1
        age = tonumber(age) or 0.3
        local name = heat.riders[slot] and heat.riders[slot].name or "RIDER"
        heat.decisions[#heat.decisions + 1] = {
          code = code, rider = (code ~= "RACE_STOPPED" and code ~= "RESTART" and code ~= "RACING_INCIDENT") and slot
            or nil,
          title = text[1], detail = text[2]:format(name),
          tick = heat.world.tick - math.floor(age * World.HZ), heatTime = 0, effect = {},
        }
        if code == "TIME_PENALTY" or code == "CUTTING" then heat.riders[slot].penalty = 3 end
        if code == "WARNING" then heat.riders[slot].warnings = heat.riders[slot].warnings + 1 end
        if code == "EXCLUDED" or code == "WRONG_WAY" then
          heat.riders[slot].excluded = true
          heat.world.riders[slot].out = true
        end
      end
    end
  end
end

return Fake
