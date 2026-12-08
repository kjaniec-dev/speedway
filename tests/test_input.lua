local Actions = require("src.input.actions")

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("input mapping", function()
    it("maps raw joystick + buttons to race actions", function()
      local r = Actions.rawNeutral()
      r.left, r.a = true, true
      local a = Actions.fromRaw(r)
      expect.eq(a.steer, 1)
      expect.eq(a.throttle, true)
      expect.eq(a.slide, false)
      r.left, r.right, r.b = false, true, true
      a = Actions.fromRaw(r)
      expect.eq(a.steer, -1)
      expect.eq(a.slide, true)
    end)

    it("cancels opposite directions and allows A+B together", function()
      local a = Actions.fromRaw({ left = true, right = true, a = true, b = true })
      expect.eq(a.steer, 0)
      expect.truthy(a.throttle and a.slide)
    end)

    it("encodes every action losslessly in one character", function()
      local seen = {}
      for steer = -1, 1 do
        for _, thr in ipairs({ false, true }) do
          for _, sl in ipairs({ false, true }) do
            local c = Actions.encode({ steer = steer, throttle = thr, slide = sl })
            expect.eq(#c, 1)
            expect.truthy(not seen[c], "unique code")
            seen[c] = true
            local d = Actions.decode(c)
            expect.eq(d.steer, steer)
            expect.eq(d.throttle, thr)
            expect.eq(d.slide, sl)
          end
        end
      end
    end)

    it("packs and unpacks input streams", function()
      local chars = { "A", "A", "A", "E", "K", "K" }
      local packed = Actions.packStream(chars)
      expect.eq(packed, "A3,E1,K2")
      local back = Actions.unpackStream(packed)
      expect.eq(table.concat(back), table.concat(chars))
    end)

    it("player 1 keeps Z/LCtrl/Space for throttle and X/LAlt/LShift for slide", function()
      local keys = require("config.bindings").players[1].keys
      local function has(list, k)
        for _, v in ipairs(list) do if v == k then return true end end
        return false
      end
      for _, k in ipairs({ "z", "lctrl", "space" }) do expect.truthy(has(keys.a, k), "throttle " .. k) end
      for _, k in ipairs({ "x", "lalt", "lshift" }) do expect.truthy(has(keys.b, k), "slide " .. k) end
    end)

    it("default bindings give every player a joystick and two buttons", function()
      local b = require("config.bindings")
      expect.truthy(#b.players >= 2)
      for i, p in ipairs(b.players) do
        for _, c in ipairs({ "left", "right", "up", "down", "a", "b" }) do
          expect.truthy(p.keys[c] and #p.keys[c] > 0, "player " .. i .. " " .. c)
        end
      end
      -- no key is bound to two different controls
      local used = {}
      for _, p in ipairs(b.players) do
        for c, keys in pairs(p.keys) do
          for _, k in ipairs(keys) do
            expect.truthy(not used[k], "key '" .. k .. "' bound twice (" .. c .. ")")
            used[k] = true
          end
        end
      end
    end)
  end)
end
