-- A play session: a competition (1-15 heats) of heats ridden by up to four humans and AI
-- riders filling the other slots. Pure Lua 5.1, no LÖVE: the game, the headless
-- competition simulator and the tests all drive the same object.
--
-- Flow: "heat" (racing) -> "result" (heat result) -> "standings" (cumulative) -> next heat
--       ... -> "final". advance() moves from one screen to the next.
local Heat = require("src.sim.heat")
local Track = require("src.sim.track")
local Params = require("src.sim.params")
local Rules = require("src.sim.rules")
local Competition = require("src.comp.competition")
local Racer = require("src.ai.racer")
local Actions = require("src.input.actions")

local Session = {}

Session.PERSONALITIES = { "technician", "aggressive", "inside", "outside" }

local trackCache = {}

-- opts = { profile = "arcade", heats = 4 | preset, humans = { 1, 3 }, difficulty = 0.5,
--          tieBreak = false, seed = 1, track = "classic", names = { "ANNA", ... }, overrides = params }
function Session.new(opts)
  opts = opts or {}
  local s = {
    profileId = opts.profile or "arcade",
    difficulty = opts.difficulty or 0.5,
    trackId = opts.track or "classic",
    human = { false, false, false, false },
    state = "heat",
  }
  s.profile = Params.loadProfile(s.profileId)
  s.params = Params.build(s.profile, opts.overrides)
  s.rules = Rules.build(s.profile, opts.rulesOverride)
  if not trackCache[s.trackId] then trackCache[s.trackId] = Track.build(require("tracks." .. s.trackId)) end
  s.track = trackCache[s.trackId]
  for _, slot in ipairs(opts.humans or {}) do
    assert(slot >= 1 and slot <= 4, "human slots are 1..4")
    s.human[slot] = true
  end
  local slots = {}
  for i = 1, 4 do
    local name = opts.names and opts.names[i]
    slots[i] = { human = s.human[i], name = name or (s.human[i] and ("P" .. i) or nil) }
  end
  s.comp = Competition.new({ heats = opts.heats or "mini", slots = slots, tieBreak = opts.tieBreak,
    seed = opts.seed or 1, profile = s.profileId })
  -- riders without a name show their helmet colour
  s.ais = {}
  Session.startHeat(s)
  return s
end

local function aiFor(s, slot, heatSeed)
  return Racer.new({
    personality = Session.PERSONALITIES[slot], difficulty = s.difficulty,
    seed = heatSeed * 17 + slot, base = s.rules.ai.corner,
    pace = s.rules.ai.pace[Session.PERSONALITIES[slot]],
  })
end

-- Build the next heat from the competition (called by new() and advance()).
function Session.startHeat(s)
  local spec = Competition.nextHeat(s.comp)
  s.heatNo, s.heatSpec = spec.heat, spec
  s.heat = Heat.new({
    track = s.track, params = s.params, rules = s.rules, seed = spec.seed, riders = spec.riders,
  })
  s.ais = {}
  for slot = 1, 4 do
    if not s.human[slot] then s.ais[slot] = aiFor(s, slot, spec.seed) end
  end
  s.state = "heat"
  s.result = nil
end

-- A human leaves (controller lost): an AI takes over the rider for the rest of the session.
function Session.handOverToAI(s, slot)
  if not s.human[slot] then return end
  s.human[slot] = false
  s.comp.slots[slot].human = false
  s.heat.riders[slot].human = false
  s.ais[slot] = aiFor(s, slot, s.heatSpec.seed)
end

-- Advance the running heat by one tick. humanActions[slot] = race action (steer/throttle/slide).
function Session.step(s, humanActions)
  if s.state ~= "heat" then return end
  local h = s.heat
  local acts = {}
  for slot = 1, 4 do
    if s.human[slot] then
      acts[slot] = humanActions and humanActions[slot] or Actions.neutral()
    else
      acts[slot] = Racer.act(s.ais[slot], h, slot)
    end
  end
  local events = Heat.step(h, acts)
  if h.phase == "done" and h.result and s.state == "heat" then
    Competition.record(s.comp, s.heatNo, h.result)
    s.result = h.result
    s.state = "result"
  end
  return events, acts
end

-- result -> standings -> (next heat | final)
function Session.advance(s)
  if s.state == "result" then
    s.state = Competition.finished(s.comp) and "final" or "standings"
    if s.state == "final" then s.winners = Competition.winners(s.comp) end
  elseif s.state == "standings" then
    Session.startHeat(s)
  end
  return s.state
end

function Session.standings(s)
  return Competition.standings(s.comp)
end

return Session
