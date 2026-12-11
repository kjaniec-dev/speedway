-- Menu navigation events from the physical controls of up to four stations (G3, plan 4.1). Pure Lua 5.1.
--
--   local n = Nav.new(cfg.nav)                      -- { repeat_delay, repeat_rate, stuck }
--   local events = n:update(dt, physical, focused)  -- physical[slot] = { left, right, up, down, a, b } (Router)
--   n:disarmAll(physical)                           -- screen transition: what is held now must be released first
--
-- Events are `{ slot = 1..4, key = "up"|"down"|"left"|"right"|"a"|"b" }`, ordered by slot (then up, down, left, right,
-- a, b), produced only from FRESH edges of the physical state:
--   * A and B never repeat; a direction repeats after repeat_delay, then every repeat_rate while it is still the
--     effective direction;
--   * opposite directions cancel (no event, repeat stops); of two perpendicular directions the one pressed last wins
--     (never a diagonal); when the winner is released the other one does NOT fire again (no phantom move);
--   * disarmed controls (held across a transition or when the window regained focus) are ignored until released once;
--   * a control held longer than cfg.stuck is "stuck": ignored for events and for active() until released;
--   * an unfocused window reports nothing; on regain everything held is disarmed. A missing pad is passed as an
--     all-false table: a release without an event.
local Nav = {}
Nav.__index = Nav

local KEYS = { "up", "down", "left", "right", "a", "b" }
local DIRS = { up = true, down = true, left = true, right = true }
local OPPOSITE = { up = "down", down = "up", left = "right", right = "left" }

Nav.KEYS = KEYS

local function newControl()
  return { held = false, armed = true, heldT = 0, order = 0, repT = 0, repeating = false, fired = false }
end

function Nav.new(cfg)
  cfg = cfg or {}
  local self = setmetatable({}, Nav)
  self.repeatDelay = cfg.repeat_delay or 0.40
  self.repeatRate = cfg.repeat_rate or 0.12
  self.stuckAfter = cfg.stuck or 20
  self.focused = true
  self.stamp = 0
  self.c = {}
  for slot = 1, 4 do
    self.c[slot] = {}
    for _, k in ipairs(KEYS) do self.c[slot][k] = newControl() end
  end
  return self
end

local function isStuck(self, ctl)
  return ctl.held and ctl.heldT > self.stuckAfter
end

-- The effective direction of a station: opposites cancel, the latest pressed of the rest wins. nil when none.
local function effectiveDir(self, slot)
  local c = self.c[slot]
  local best, bestOrder
  for k in pairs(DIRS) do
    local ctl = c[k]
    if ctl.held and ctl.armed and not isStuck(self, ctl) then
      local opp = c[OPPOSITE[k]]
      local cancelled = opp.held and opp.armed and not isStuck(self, opp)
      if not cancelled and (not best or ctl.order > bestOrder) then best, bestOrder = k, ctl.order end
    end
  end
  return best
end

function Nav:update(dt, physical, focused)
  local events = {}
  if focused == false then
    -- nothing is reported and nothing counts as a release; the held state freezes
    self.focused = false
    return events
  end
  if not self.focused then
    -- window regained: adopt what is held now, but nothing of it acts until it has been released once
    self.focused = true
    self:disarmAll(physical)
    return events
  end
  for slot = 1, 4 do
    local c = self.c[slot]
    local phys = (physical and physical[slot]) or {}
    local fresh = {}
    for _, k in ipairs(KEYS) do
      local ctl = c[k]
      local down = phys[k] == true
      if down then
        if not ctl.held then
          ctl.held, ctl.heldT = true, 0
          self.stamp = self.stamp + 1
          ctl.order = self.stamp
          if ctl.armed then fresh[#fresh + 1] = k end
        else
          ctl.heldT = ctl.heldT + dt
        end
      else
        ctl.held, ctl.heldT = false, 0
        ctl.armed = true -- released once: armed again
        ctl.repeating = false
      end
    end
    local eff = effectiveDir(self, slot)
    -- repeats of a direction that already fired: only while it is still the effective direction
    for _, k in ipairs(KEYS) do
      local ctl = c[k]
      if ctl.repeating then
        if k ~= eff or not ctl.held or not ctl.armed or isStuck(self, ctl) then
          ctl.repeating = false
        else
          ctl.repT = ctl.repT + dt
          local threshold = ctl.fired and self.repeatRate or self.repeatDelay
          if ctl.repT >= threshold then
            ctl.repT = ctl.repT - threshold
            if ctl.repT >= threshold then ctl.repT = 0 end -- a long frame fires once, not a burst
            ctl.fired = true
            events[#events + 1] = { slot = slot, key = k }
          end
        end
      end
    end
    -- fresh edges; a direction only counts when it is the effective one (cancel / last wins)
    for _, k in ipairs(fresh) do
      if DIRS[k] then
        if k == eff then
          events[#events + 1] = { slot = slot, key = k }
          c[k].repeating, c[k].repT, c[k].fired = true, 0, false
        end
      else
        events[#events + 1] = { slot = slot, key = k }
      end
    end
  end
  return events
end

-- Screen transition: everything held now (per `physical`, or per the internal state when nil) is disarmed until it
-- has been released once. Also restarts the stuck clock of what is held.
function Nav:disarmAll(physical)
  for slot = 1, 4 do
    local phys = physical and physical[slot]
    for _, k in ipairs(KEYS) do
      local ctl = self.c[slot][k]
      local down
      if phys then down = phys[k] == true else down = ctl.held end
      if down then
        if not ctl.held then
          self.stamp = self.stamp + 1
          ctl.held, ctl.heldT, ctl.order = true, 0, self.stamp
        end
        ctl.armed = false
        ctl.repeating = false
      end
    end
  end
end

-- true while the station has any non-neutral control that is not stuck (menu idle logic).
function Nav:active(slot)
  for _, k in ipairs(KEYS) do
    local ctl = self.c[slot][k]
    if ctl.held and not isStuck(self, ctl) then return true end
  end
  return false
end

-- true while the station has any non-neutral control at all, stuck or not (race idle logic: a throttle held all lap
-- is activity).
function Nav:anyHeld(slot)
  for _, k in ipairs(KEYS) do
    if self.c[slot][k].held then return true end
  end
  return false
end

-- true while the control is physically held (armed or not, stuck or not).
function Nav:held(slot, key)
  local ctl = self.c[slot] and self.c[slot][key]
  return ctl ~= nil and ctl.held
end

-- Seconds the control has been held (0 when it is not).
function Nav:heldFor(slot, key)
  local ctl = self.c[slot] and self.c[slot][key]
  return (ctl and ctl.held) and ctl.heldT or 0
end

function Nav:stuck(slot, key)
  local ctl = self.c[slot] and self.c[slot][key]
  return ctl ~= nil and isStuck(self, ctl)
end

-- Snapshot for the machine context: { active = {[slot]=bool}, anyHeld = {[slot]=bool}, held = {[slot]={b=..}} }.
function Nav:context()
  local active, anyHeld, held = {}, {}, {}
  for slot = 1, 4 do
    active[slot] = self:active(slot)
    anyHeld[slot] = self:anyHeld(slot)
    held[slot] = {}
    for _, k in ipairs(KEYS) do held[slot][k] = self.c[slot][k].held end
  end
  return active, anyHeld, held
end

return Nav
