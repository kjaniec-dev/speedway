-- Scripted scenarios for the audio tools: they drive a REAL Session (real simulation, real AI steering) so the audio
-- layer sees real state. Used by tools/audio/runup.lua (offline render) and tools/audio/capture/main.lua (real LÖVE
-- audio under the OpenAL wave driver). Pure Lua 5.1, no LÖVE.
--
--   local Scenario = require("tools.audio.scenario")
--   local sc = Scenario.new("solo" | "heat", seed)
--   sc.session, sc.humans, sc.silentSlots, sc.seconds
--   sc:step()  -> events of one 120 Hz simulation tick (the caller concatenates two per 60 Hz frame)
--
-- "solo": the human slot 1 is driven by a script (idle, a blip, revving on the clutch, feathering under the tape,
--   launch, full throttle with throttle lifts, a crash and the restart) while the AI steers; slots 2 to 4 are muted
--   by the caller through ctx.silentSlots. "heat": a plain 4-bike AI heat start.
local Session = require("src.app.session")
local Racer = require("src.ai.racer")
local Crash = require("src.sim.crash")

local Scenario = {}
Scenario.__index = Scenario

local SCRIPT = {
  grid = function(t) return t > 0.75 and t < 0.95 end,                          -- one blip at idle
  ready = function(t)
    if t < 0.25 then return true end                                             -- rev up on the clutch
    if t < 0.55 then return false end                                            -- let it fall
    return true                                                                  -- hold it near the limiter
  end,
  tape = function(t) return (t % 0.7) < 0.48 end,                                -- feathering under the tape
}
local LIFTS = { { 4.5, 5.9 }, { 8.6, 10.2 }, { 13.0, 14.0 } } -- throttle lifts, race seconds
local CRASH_AT = 15.5

function Scenario.new(kind, seed)
  seed = seed or 3
  local solo = kind == "solo"
  local humans = solo and { 1 } or {}
  local s = Session.new{ profile = "arcade", heats = 1, seed = seed, humans = humans }
  local self = setmetatable({
    session = s, kind = kind, solo = solo,
    humans = solo and { [1] = true } or {},
    silentSlots = solo and { [2] = true, [3] = true, [4] = true } or nil,
    seconds = solo and 26 or 20,
    crashed = false,
  }, Scenario)
  self.ai1 = Racer.new{ personality = Session.PERSONALITIES[1], difficulty = 0.5, seed = seed * 17 + 1,
    base = s.rules.ai.corner, pace = s.rules.ai.pace[Session.PERSONALITIES[1]] }
  return self
end

function Scenario:step()
  local s = self.session
  local heat = s.heat
  local acts
  if self.solo then
    acts = {}
    local act = Racer.act(self.ai1, heat, 1)
    local f = SCRIPT[heat.phase]
    if f then
      act.throttle = f(heat.phaseTick / 120)
      act.slide = heat.phase == "ready" or heat.phase == "tape" -- hold the clutch (B) while revving
    elseif heat.phase == "racing" then
      local rt = (heat.world.tick - (heat.raceStartTick or heat.world.tick)) / 120
      act.slide = false
      act.throttle = true
      for _, w in ipairs(LIFTS) do if rt >= w[1] and rt < w[2] then act.throttle = false end end
      if not self.crashed and rt >= CRASH_AT then
        self.crashed = true
        Crash.fall(heat.world, 1, "slide", nil, 9)
      end
    end
    acts[1] = act
  end
  return (Session.step(s, acts))
end

return Scenario
