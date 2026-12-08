-- Reads physical devices (keyboard, gamepads) into raw per-player controls.
-- LÖVE-dependent; the mapping to race actions lives in src/input/actions.lua.
local Actions = require("src.input.actions")

local Devices = {}

local bindings = require("config.bindings")
local focused = true

function Devices.setFocus(f)
  focused = f
end

local function gamepadFor(index)
  local list = love.joystick.getJoysticks()
  local n = 0
  for _, j in ipairs(list) do
    if j:isConnected() and j:isGamepad() then
      n = n + 1
      if n == index then return j end
    end
  end
  return nil
end

local function anyKey(list)
  if not list then return false end
  for _, k in ipairs(list) do
    if love.keyboard.isDown(k) then return true end
  end
  return false
end

local function anyButton(j, list)
  if not (j and list) then return false end
  for _, btn in ipairs(list) do
    if j:isGamepadDown(btn) then return true end
  end
  return false
end

-- Raw controls for player `index` (1-based). Returns neutral when the window has no
-- focus, so keys held while alt-tabbing can never get stuck.
function Devices.raw(index)
  local raw = Actions.rawNeutral()
  if not focused then return raw end
  local pb = bindings.players[index]
  if not pb then return raw end
  local keys = pb.keys or {}
  for _, c in ipairs({ "left", "right", "up", "down", "a", "b" }) do
    raw[c] = anyKey(keys[c])
  end
  local gp = bindings.gamepad
  local j = pb.gamepad and gamepadFor(pb.gamepad)
  if j then
    for _, c in ipairs({ "left", "right", "up", "down", "a", "b" }) do
      raw[c] = raw[c] or anyButton(j, gp[c])
    end
    local t = gp.stick_threshold or 0.5
    local x, y = j:getGamepadAxis("leftx"), j:getGamepadAxis("lefty")
    raw.left = raw.left or x < -t
    raw.right = raw.right or x > t
    raw.up = raw.up or y < -t
    raw.down = raw.down or y > t
  end
  return raw
end

function Devices.action(index)
  return Actions.fromRaw(Devices.raw(index))
end

return Devices
