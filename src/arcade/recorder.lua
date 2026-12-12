-- Turns finished heats into records, exactly once per heat. Pure Lua 5.1, no LÖVE (src/arcade/app.lua owns one).
--
-- When a heat ends (session state "result") the eligible riders' results are submitted in ONE Records:submitMany call.
-- The only thing that may delay that call is the closing lap of the last finisher (src/arcade/laptail.lua): at most
-- Tail.LIMIT ticks, in practice about 7, measured by stepping a copy of the rider with the controls the player really
-- holds. Anything that would replace the heat, the observer or the session first calls `flush`, which settles what
-- is pending and submits.
--
--   local rec = Recorder.new{ records = Records, stadiumId = "...", onNew = function(list) end,
--                             actionOf = function(slot) -> action end, ctx = function() -> eligibility ctx end }
--   rec:begin(observer, humans)           -- a new heat (or session) is about to be played
--   rec:update(dt, session, paused)       -- every frame
--   rec:flush(session)                    -- before the heat/observer/session is replaced or ends
--   rec.newRecords                        -- list of { kind, rank, slot, ms, colour } (the app clears it per session)
local Eligibility = require("src.arcade.eligibility")
local Tail = require("src.arcade.laptail")
local World = require("src.sim.world")

local Recorder = {}
Recorder.__index = Recorder

function Recorder.new(opts)
  return setmetatable({
    records = opts.records, stadiumId = opts.stadiumId, actionOf = opts.actionOf, ctx = opts.ctx,
    onNew = opts.onNew, newRecords = {}, obs = nil, humans = {}, resultHeat = nil, tail = nil, tailAcc = 0,
    collected = nil, submissions = 0,
  }, Recorder)
end

function Recorder:begin(obs, humans)
  self.obs, self.humans = obs, humans or {}
  self.collected, self.resultHeat, self.tail, self.tailAcc = nil, nil, nil, 0
end

function Recorder:submit(heat, profileId)
  self.collected = heat
  local entries = Eligibility.collect(heat, self.obs, self.ctx())
  if #entries == 0 then return end
  self.submissions = self.submissions + 1
  local ranks = self.records:submitMany(self.stadiumId, profileId, entries)
  local fresh = 0
  for i, e in ipairs(entries) do
    if ranks[i] then
      fresh = fresh + 1
      self.newRecords[#self.newRecords + 1] =
        { kind = e.kind, rank = ranks[i], slot = e.slot, ms = e.ms, colour = e.colour }
    end
  end
  if fresh > 0 and self.onNew then self.onNew(self.newRecords) end
end

function Recorder:flush(session)
  local heat = self.resultHeat
  if not heat then return end
  self.resultHeat, self.tailAcc = nil, 0
  if self.tail then
    self.tail:close()
    self.tail = nil
  end
  if self.collected ~= heat and self.obs and not self.ctx().demo then
    self:submit(heat, session and session.profileId)
  end
end

function Recorder:update(dt, session, paused)
  local ctx = self.ctx()
  if ctx.demo or not self.obs then
    self.resultHeat, self.tail = nil, nil
    return
  end
  local heat = session.heat
  if session.state == "result" and self.collected ~= heat and self.resultHeat ~= heat then
    self.resultHeat, self.tailAcc = heat, 0
    self.tail = Tail.new(heat, self.obs, self.humans, ctx)
  end
  if not self.resultHeat then return end
  local tail = self.tail
  if tail and tail:pending() and session.state == "result" and not paused then
    self.tailAcc = math.min(self.tailAcc + dt * World.HZ, 60)
    local n = math.floor(self.tailAcc)
    self.tailAcc = self.tailAcc - n
    tail:advance(n, self.actionOf)
  end
  if not tail or not tail:pending() then self:flush(session) end
end

return Recorder
