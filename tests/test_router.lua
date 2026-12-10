local Router = require("src.input.router")
local bindings = require("config.bindings")

local function fakeBackend()
  local down = {}
  return { keyDown = function(k) return down[k] == true end, down = down }
end

local nextId = 0
local function fakePad(guid)
  nextId = nextId + 1
  local pad = { id = nextId, connected = true, buttons = {}, axes = { leftx = 0, lefty = 0 }, guid = guid or ("g" .. nextId) }
  function pad:isConnected() return self.connected end
  function pad:isGamepad() return true end
  function pad:isGamepadDown(b) return self.buttons[b] == true end
  function pad:getGamepadAxis(a) return self.axes[a] or 0 end
  function pad:getGUID() return self.guid end
  return pad
end

local function newRouter()
  local be = fakeBackend()
  return Router.new(bindings, be), be
end

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("local multiplayer input", function()
    it("reads four players independently and simultaneously", function()
      local r, be = newRouter()
      be.down.left, be.down.z = true, true      -- P1: steer left + throttle
      be.down.d, be.down.h = true, true          -- P2: steer right + B
      be.down.i, be.down.n = true, true          -- P3: up + A
      be.down.kp6, be.down.kp1 = true, true      -- P4: right + A
      local a1, a2, a3, a4 = r:action(1), r:action(2), r:action(3), r:action(4)
      expect.eq(a1.steer, 1); expect.truthy(a1.throttle); expect.truthy(not a1.slide)
      expect.eq(a2.steer, -1); expect.truthy(not a2.throttle); expect.truthy(a2.slide)
      expect.eq(a3.steer, 0); expect.truthy(a3.throttle)
      expect.eq(a4.steer, -1); expect.truthy(a4.throttle)
    end)

    it("one player's keys never leak into another player's controls", function()
      local r, be = newRouter()
      for slot = 1, 4 do
        for k in pairs(be.down) do be.down[k] = nil end
        for _, keys in pairs(bindings.players[slot].keys) do
          for _, k in ipairs(keys) do be.down[k] = true end
        end
        for other = 1, 4 do
          local raw = r:raw(other)
          local any = raw.left or raw.right or raw.up or raw.down or raw.a or raw.b
          if other == slot then expect.truthy(any, "slot " .. slot .. " sees its own keys")
          else expect.truthy(not any, "slot " .. other .. " must not see slot " .. slot .. "'s keys") end
        end
      end
    end)

    it("gamepads belong to the player they were first given to", function()
      local r = newRouter()
      local p1, p2 = fakePad(), fakePad()
      r:joystickAdded(p1); r:joystickAdded(p2)
      p1.buttons.a = true
      p2.buttons.b = true
      expect.truthy(r:raw(1).a and not r:raw(1).b)
      expect.truthy(r:raw(2).b and not r:raw(2).a)
      expect.truthy(not r:raw(3).a and not r:raw(4).a)
    end)

    it("unplugging the first pad does not shift the second pad to player 1", function()
      local r = newRouter()
      local p1, p2 = fakePad(), fakePad()
      r:joystickAdded(p1); r:joystickAdded(p2)
      r:joystickRemoved(p1)
      p2.buttons.a = true
      expect.truthy(not r:raw(1).a, "player 1 has no pad now")
      expect.truthy(r:raw(2).a, "player 2 keeps its own pad")
      local m = r:missing()
      expect.eq(#m, 1); expect.eq(m[1], 1)
    end)

    it("a disconnected pad reads neutral even if a button was held (no stuck throttle)", function()
      local r = newRouter()
      local p1 = fakePad()
      r:joystickAdded(p1)
      p1.buttons.a, p1.axes.leftx = true, -1
      expect.truthy(r:raw(1).a and r:raw(1).left)
      p1.connected = false
      local raw = r:raw(1)
      expect.truthy(not (raw.a or raw.left or raw.b or raw.right))
    end)

    it("a replugged pad returns to its old player", function()
      local r = newRouter()
      local p1, p2 = fakePad("AAA"), fakePad("BBB")
      r:joystickAdded(p1); r:joystickAdded(p2)
      r:joystickRemoved(p1)
      local again = fakePad("AAA")
      r:joystickAdded(again)
      again.buttons.a = true
      expect.truthy(r:raw(1).a)
      expect.eq(#r:missing(), 0)
    end)

    it("losing focus releases everything and regaining it reads the real state", function()
      local r, be = newRouter()
      local p = fakePad()
      r:joystickAdded(p)
      be.down.left, be.down.z, p.buttons.b = true, true, true
      r:setFocus(false)
      for slot = 1, 4 do
        local raw = r:raw(slot)
        expect.truthy(not (raw.left or raw.a or raw.b), "slot " .. slot)
      end
      r:setFocus(true)
      expect.truthy(r:raw(1).left and r:raw(1).a and r:raw(1).b)
    end)

    it("the left stick works as a digital joystick with a dead zone", function()
      local r = newRouter()
      local p = fakePad()
      r:joystickAdded(p)
      p.axes.leftx = 0.3
      expect.truthy(not r:raw(1).right)
      p.axes.leftx = 0.8
      expect.truthy(r:raw(1).right)
    end)

    it("opposite directions cancel and A+B work together for every player", function()
      local r, be = newRouter()
      for slot = 1, 4 do
        for k in pairs(be.down) do be.down[k] = nil end
        local keys = bindings.players[slot].keys
        be.down[keys.left[1]], be.down[keys.right[1]] = true, true
        be.down[keys.a[1]], be.down[keys.b[1]] = true, true
        local a = r:action(slot)
        expect.eq(a.steer, 0)
        expect.truthy(a.throttle and a.slide)
      end
    end)

    it("ignores devices that are not gamepads", function()
      local r = newRouter()
      local stick = fakePad()
      function stick:isGamepad() return false end
      r:joystickAdded(stick)
      expect.eq(#r:missing(), 0)
      stick.buttons.a = true
      expect.truthy(not r:raw(1).a)
    end)
  end)

  describe("release latch (P1-02: held buttons carried over from a screen)", function()
    it("a held A or B reads released until it has been let go once, then works at once", function()
      local r, be = newRouter()
      be.down.z, be.down.x = true, true
      r:requireRelease()
      local raw = r:raw(1)
      expect.truthy(not raw.a and not raw.b, "both are blocked while still held")
      expect.truthy(not r:action(1).throttle and not r:action(1).slide)
      be.down.z = false
      expect.truthy(not r:raw(1).a); expect.truthy(not r:raw(1).b, "B is still held and still blocked")
      be.down.z = true
      expect.truthy(r:raw(1).a, "a fresh A press after the release is a real input")
      expect.truthy(not r:raw(1).b)
      be.down.x = false; r:raw(1); be.down.x = true
      expect.truthy(r:raw(1).b)
    end)

    it("buttons that were not held, and the joystick, are never delayed", function()
      local r, be = newRouter()
      be.down.left, be.down.up = true, true -- directions held while a screen is dismissed
      be.down.z = true
      r:requireRelease()
      local raw = r:raw(1)
      expect.truthy(raw.left and raw.up, "directions are not latched")
      expect.truthy(not raw.a)
      be.down.x = true                      -- B was not held at the transition
      expect.truthy(r:raw(1).b, "B pressed after the transition acts immediately")
    end)

    it("is independent for every player", function()
      local r, be = newRouter()
      be.down.z = true                      -- P1 holds A
      be.down.n = true                      -- P3 holds A
      r:requireRelease({ 1 })               -- only P1 is latched
      expect.truthy(not r:raw(1).a)
      expect.truthy(r:raw(3).a, "P3 was not latched")
      be.down.g = true                      -- P2 presses A after the transition
      expect.truthy(r:raw(2).a)
      r:requireRelease()                    -- everybody
      expect.truthy(not r:raw(3).a and not r:raw(2).a and not r:raw(1).a)
      be.down.n = false
      expect.truthy(not r:raw(3).a)
      be.down.n = true
      expect.truthy(r:raw(3).a, "P3 released and pressed again")
      expect.truthy(not r:raw(1).a and not r:raw(2).a, "P1 and P2 are still blocked")
    end)

    it("is independent for every device of a player (keyboard and gamepad)", function()
      local r, be = newRouter()
      local p = fakePad()
      r:joystickAdded(p)
      be.down.z, p.buttons.a = true, true   -- same player holds A on both devices
      r:requireRelease()
      expect.truthy(not r:raw(1).a)
      be.down.z = false                     -- keyboard released ...
      expect.truthy(not r:raw(1).a, "... nothing is pressed any more")
      be.down.z = true                      -- ... and pressed again: a fresh keyboard press
      expect.truthy(r:raw(1).a, "the keyboard latch ended with the keyboard release")
      be.down.z = false
      expect.truthy(not r:raw(1).a, "the pad A is still the carried-over press: still blocked")
      expect.truthy(#r:latched(1) == 1 and r:latched(1)[1] == "pad:a")
    end)

    it("a device that was not held at the transition works at once while the other is blocked", function()
      local r, be = newRouter()
      local p = fakePad()
      r:joystickAdded(p)
      p.buttons.b = true                    -- only the pad's B is held at the transition
      r:requireRelease()
      expect.truthy(not r:raw(1).b)
      be.down.x = true                      -- the keyboard B is a fresh press
      expect.truthy(r:raw(1).b, "keyboard B is a different device")
      be.down.x = false
      expect.truthy(not r:raw(1).b, "the pad B is still blocked")
      p.buttons.b = false; r:raw(1); p.buttons.b = true
      expect.truthy(r:raw(1).b, "released once, then pressed: works")
    end)

    it("update() ends a latch on its own, so a press between two reads is not swallowed", function()
      local r, be = newRouter()
      be.down.z = true
      r:requireRelease()
      be.down.z = false
      r:update()                            -- a frame passes on a screen: nobody asks for controls
      be.down.z = true
      expect.truthy(r:raw(1).a)
    end)

    it("screens still see the held button (fresh-press detection is physical)", function()
      local r, be = newRouter()
      be.down.z = true
      r:requireRelease()
      expect.truthy(r:anyPressed(), "a held button is a pressed button for screens")
      expect.truthy(r:physical(1).a)
      expect.truthy(not r:raw(1).a)
      be.down.z = false
      expect.truthy(not r:anyPressed())
    end)

    it("losing focus does not count as a release", function()
      local r, be = newRouter()
      be.down.z = true
      r:requireRelease()
      r:setFocus(false); r:raw(1); r:update()
      r:setFocus(true)
      expect.truthy(not r:raw(1).a, "A is still down after the window comes back")
    end)

    it("a gamepad that was unplugged and replugged with a button held is blocked once armed", function()
      local r = newRouter()
      local p = fakePad("AAA")
      r:joystickAdded(p)
      r:joystickRemoved(p)
      local again = fakePad("AAA")
      r:joystickAdded(again)
      again.buttons.a = true
      r:requireRelease()
      expect.truthy(not r:raw(1).a)
      again.buttons.a = false; r:raw(1); again.buttons.a = true
      expect.truthy(r:raw(1).a)
    end)
  end)
end
