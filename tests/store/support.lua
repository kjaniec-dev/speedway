-- Shared helpers of the store/eligibility tests (not a test module: not listed in tests/store/index.lua).
local Session = require("src.app.session")
local Racer = require("src.ai.racer")
local Actions = require("src.input.actions")
local E = require("src.arcade.eligibility")

local S = {}

-- A "human" slot driven by the AI's action source: the Session believes the slot is a human, so
-- everything downstream (heat.riders[i].human, entries) behaves as for a real player.
function S.aiAsHuman(s, slot, personality)
  local p = personality or "technician"
  return Racer.new({ personality = p, difficulty = 0.5, seed = 100 + slot, base = s.rules.ai.corner,
    pace = s.rules.ai.pace[p] })
end

-- opts = { profile, seed, laps (default: the profile's), humans = { 2 }, watchAll (observe every human rider),
--          observe = list|nil (default = humans), hook = fn(s, tick, drivers),
--          script = fn(s, slot, tick) -> action | nil (nil: the AI-as-human drives), maxTicks }
-- Runs one heat to its result. Returns session, observer.
function S.run(opts)
  local s = Session.new({ profile = opts.profile or "arcade", heats = 1, seed = opts.seed or 3,
    humans = opts.humans or {}, rulesOverride = opts.laps and { laps = opts.laps } or nil })
  local obs = E.observer((not opts.watchAll) and (opts.observe or opts.humans or {}) or nil)
  local drivers = {}
  for _, slot in ipairs(opts.humans or {}) do drivers[slot] = S.aiAsHuman(s, slot) end
  local tick, limit = 0, opts.maxTicks or 120 * 60 * 6
  while s.state == "heat" do
    tick = tick + 1
    if opts.hook then opts.hook(s, tick, drivers) end
    local acts = {}
    for _, slot in ipairs(opts.humans or {}) do
      local a = opts.script and opts.script(s, slot, tick) or nil
      acts[slot] = a or Racer.act(drivers[slot], s.heat, slot) or Actions.neutral()
    end
    local events = Session.step(s, acts)
    if not (opts.skip and opts.skip(tick)) then obs:onEvents(events, s.heat) end
    if tick > limit then error("heat did not finish") end
  end
  return s, obs
end

function S.entryOf(s, slot)
  for _, e in ipairs(s.result.entries) do if e.slot == slot then return e end end
end

return S
