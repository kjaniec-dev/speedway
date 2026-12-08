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
--   * losing window focus releases every control.
local Actions = require("src.input.actions")

local Router = {}
Router.__index = Router

local CONTROLS = { "left", "right", "up", "down", "a", "b" }

function Router.new(bindings, backend)
  local self = setmetatable({}, Router)
  self.bindings = bindings
  self.backend = backend
  self.focused = true
  self.pads = {}       -- padIndex -> joystick currently attached
  self.lastGuid = {}   -- padIndex -> guid of the pad that was attached
  self.everSeen = {}   -- padIndex -> true once a pad was attached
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

-- Raw controls of player `slot` (1-based): left right up down a b.
function Router:raw(slot)
  local raw = Actions.rawNeutral()
  if not self.focused then return raw end
  local pb = self.bindings.players[slot]
  if not pb then return raw end
  local keys = pb.keys or {}
  for _, c in ipairs(CONTROLS) do raw[c] = anyKey(self.backend, keys[c]) end
  local j = self:padFor(slot)
  if j then
    local gp = self.bindings.gamepad
    for _, c in ipairs(CONTROLS) do raw[c] = raw[c] or anyButton(j, gp[c]) end
    local t = gp.stick_threshold or 0.5
    local x, y = j:getGamepadAxis("leftx"), j:getGamepadAxis("lefty")
    raw.left = raw.left or x < -t
    raw.right = raw.right or x > t
    raw.up = raw.up or y < -t
    raw.down = raw.down or y > t
  end
  return raw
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

-- True when any key or button of any player is pressed (used to resume / skip screens).
function Router:anyPressed()
  for slot = 1, #self.bindings.players do
    local r = self:raw(slot)
    for _, c in ipairs(CONTROLS) do if r[c] then return true end end
  end
  return false
end

return Router
