-- Reads physical devices (keyboard, gamepads) into raw per-player controls through the
-- pure router (src/input/router.lua). LÖVE-dependent glue only.
local Router = require("src.input.router")

local Devices = {}

local router = Router.new(require("config.bindings"), {
  keyDown = function(k) return love.keyboard.isDown(k) end,
})

function Devices.init()
  for _, j in ipairs(love.joystick.getJoysticks()) do router:joystickAdded(j) end
end

function Devices.setFocus(f) router:setFocus(f) end
function Devices.joystickAdded(j) router:joystickAdded(j) end
function Devices.joystickRemoved(j) router:joystickRemoved(j) end
function Devices.requireRelease(slots) router:requireRelease(slots) end
function Devices.update() router:update() end
function Devices.latched(slot) return router:latched(slot) end
function Devices.physical(slot) return router:physical(slot) end
function Devices.raw(slot) return router:raw(slot) end
function Devices.action(slot) return router:action(slot) end
function Devices.missing() return router:missing() end
function Devices.hasKeys(slot) return router:hasKeys(slot) end
function Devices.anyPressed() return router:anyPressed() end

return Devices
