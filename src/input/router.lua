-- Input routing for up to four local players. Pure Lua 5.1: all device access goes
-- through a `backend` (real LÖVE in src/input/devices.lua, fakes in the tests).
--
--   backend.keyDown(name) -> bool
--   joystick objects: isConnected(), isGamepad(), isGamepadDown(button), getGamepadAxis(axis)
--
-- Guarantees (all tested):
--   * each player's controls are read independently, nothing is shared between players;
--   * a gamepad stays attached to the player it was first given to; unplugging one pad
--     never shifts the others, and a replugged pad returns to its old player;
--   * a missing pad reads as neutral (never a stuck button) and is reported by missing();
--   * losing window focus releases every control;
--   * release latch (P1-02): a button A / B that was held when a screen was dismissed or a
--     heat began does not count as a gameplay input until it has been released once. The
--     latch is per player AND per device (keyboard / gamepad), so releasing the keyboard
--     button never un-blocks a pad button that is still held, and a latch on one player
--     never touches another player or the stick directions.
local Actions = require("src.input.actions")

local Router = {}
Router.__index = Router

local CONTROLS = { "left", "right", "up", "down", "a", "b" }
local LATCHED = { "a", "b" }            -- buttons that need a release after a screen / heat change
local SOURCES = { "key", "pad" }

function Router.new(bindings, backend)
  local self = setmetatable({}, Router)
  self.bindings = bindings
  self.backend = backend
  self.focused = true
  self.pads = {}       -- padIndex -> joystick currently attached
  self.lastGuid = {}   -- padIndex -> guid of the pad that was attached
  self.everSeen = {}   -- padIndex -> true once a pad was attached
  self.latch = {}      -- slot -> source ("key" | "pad") -> control ("a" | "b") -> true while masked
  return self
end

function Router:setFocus(f)
  self.focused = f and true or false
end

local function guidOf(j)
  if j.getGUID then return j:getGUID() end
  return nil
end

-- A gamepad was connected: give it a player slot (its old one when it is a replug).
function Router:joystickAdded(j)
  if j.isGamepad and not j:isGamepad() then return end
  for _, p in pairs(self.pads) do if p == j then return end end
  local guid = guidOf(j)
  local pick
  for idx = 1, 4 do
    if not self.pads[idx] and self.everSeen[idx] and guid and self.lastGuid[idx] == guid then pick = idx break end
  end
  if not pick then
    for idx = 1, 4 do
      if not self.pads[idx] and not self.everSeen[idx] then pick = idx break end
    end
  end
  if not pick then
    for idx = 1, 4 do if not self.pads[idx] then pick = idx break end end
  end
  if not pick then return end
  self.pads[pick] = j
  self.lastGuid[pick] = guid
  self.everSeen[pick] = true
end

function Router:joystickRemoved(j)
  for idx, p in pairs(self.pads) do
    if p == j then self.pads[idx] = nil end
  end
end

local function anyKey(backend, list)
  if not list then return false end
  for _, k in ipairs(list) do
    if backend.keyDown(k) then return true end
  end
  return false
end

local function anyButton(j, list)
  if not list then return false end
  for _, btn in ipairs(list) do
    if j:isGamepadDown(btn) then return true end
  end
  return false
end

-- The pad belonging to player `slot`, or nil when none is attached.
function Router:padFor(slot)
  local pb = self.bindings.players[slot]
  if not pb or not pb.gamepad then return nil end
  local j = self.pads[pb.gamepad]
  if j and j:isConnected() then return j end
  return nil
end

-- Physical controls of player `slot` (1-based), split by device: { key = raw, pad = raw }.
-- Both are neutral while the window has no focus. No latch applied.
function Router:sources(slot)
  local key, pad = Actions.rawNeutral(), Actions.rawNeutral()
  local out = { key = key, pad = pad }
  if not self.focused then return out end
  local pb = self.bindings.players[slot]
  if not pb then return out end
  local keys = pb.keys or {}
  for _, c in ipairs(CONTROLS) do key[c] = anyKey(self.backend, keys[c]) end
  local j = self:padFor(slot)
  if j then
    local gp = self.bindings.gamepad
    for _, c in ipairs(CONTROLS) do pad[c] = anyButton(j, gp[c]) end
    local t = gp.stick_threshold or 0.5
    local x, y = j:getGamepadAxis("leftx"), j:getGamepadAxis("lefty")
    pad.left = pad.left or x < -t
    pad.right = pad.right or x > t
    pad.up = pad.up or y < -t
    pad.down = pad.down or y > t
  end
  return out
end

local function merge(src)
  local raw = Actions.rawNeutral()
  for _, c in ipairs(CONTROLS) do raw[c] = src.key[c] or src.pad[c] end
  return raw
end

-- What the hardware reports for player `slot`, ignoring the release latch (screens use this
-- to detect fresh presses).
function Router:physical(slot)
  return merge(self:sources(slot))
end

-- Raw controls of player `slot` (1-based): left right up down a b, with the release latch
-- applied. A latched button reads false until its device has reported it released.
function Router:raw(slot)
  local src = self:sources(slot)
  local lt = self.latch[slot]
  if lt and self.focused then -- an unfocused window reports nothing, which is not a release
    for _, source in ipairs(SOURCES) do
      local m = lt[source]
      if m then
        for _, c in ipairs(LATCHED) do
          if m[c] then
            if src[source][c] then src[source][c] = false else m[c] = nil end
          end
        end
      end
    end
  end
  return merge(src)
end

-- Call when a screen was dismissed, a heat begins or a pause ends: every A / B that is held
-- right now (on whichever device) must be released before it acts as a gameplay input again.
-- `slots` limits it to some players (default: all).
function Router:requireRelease(slots)
  local list = slots
  if not list then
    list = {}
    for slot = 1, #self.bindings.players do list[slot] = slot end
  end
  for _, slot in ipairs(list) do
    local src = self:sources(slot)
    for _, source in ipairs(SOURCES) do
      for _, c in ipairs(LATCHED) do
        if src[source][c] then
          self.latch[slot] = self.latch[slot] or {}
          self.latch[slot][source] = self.latch[slot][source] or {}
          self.latch[slot][source][c] = true
        end
      end
    end
  end
end

-- Observe the devices once (every frame, on every screen): a latch ends as soon as its device
-- reports the button released, even if nobody asked for the player's controls meanwhile.
function Router:update()
  for slot in pairs(self.latch) do self:raw(slot) end
end

-- true while a latch still blocks one of the player's buttons (for tests / diagnostics)
function Router:latched(slot)
  local out = {}
  local src = self:sources(slot)
  local lt = self.latch[slot]
  if lt then
    for _, source in ipairs(SOURCES) do
      for _, c in ipairs(LATCHED) do
        if lt[source] and lt[source][c] and src[source][c] then out[#out + 1] = source .. ":" .. c end
      end
    end
  end
  return out
end

function Router:action(slot)
  return Actions.fromRaw(self:raw(slot))
end

-- true when the player has a keyboard binding (so it keeps working without a pad)
function Router:hasKeys(slot)
  local pb = self.bindings.players[slot]
  return pb ~= nil and pb.keys ~= nil and next(pb.keys) ~= nil
end

-- Players whose gamepad was attached once and is gone now.
function Router:missing()
  local out = {}
  for slot, pb in ipairs(self.bindings.players) do
    local idx = pb.gamepad
    if idx and self.everSeen[idx] and not self.pads[idx] then out[#out + 1] = slot end
  end
  return out
end

-- True when any key or button of any player is physically pressed (used to resume / skip
-- screens; deliberately ignores the release latch).
function Router:anyPressed()
  for slot = 1, #self.bindings.players do
    local r = self:physical(slot)
    for _, c in ipairs(CONTROLS) do if r[c] then return true end end
  end
  return false
end

return Router
