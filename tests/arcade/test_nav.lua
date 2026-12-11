-- Menu navigation events: fresh edges, repeats, opposite directions, re-arm, stuck input, focus, pad removal.
local Nav = require("src.arcade.nav")
local Config = require("config.arcade")

local function neutral()
  return { left = false, right = false, up = false, down = false, a = false, b = false }
end

-- phys(slot -> list of held controls) -> physical table
local function phys(spec)
  local out = { neutral(), neutral(), neutral(), neutral() }
  for slot, list in pairs(spec or {}) do
    for _, k in ipairs(list) do out[slot][k] = true end
  end
  return out
end

local function keys(events)
  local out = {}
  for _, e in ipairs(events) do out[#out + 1] = e.slot .. e.key end
  return table.concat(out, ",")
end

local DT = 0.02

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("arcade nav", function()
    it("creates events from fresh edges only and A / B never repeat", function()
      local n = Nav.new(Config.nav)
      expect.eq(keys(n:update(DT, phys({ [1] = { "a" } }), true)), "1a")
      local total = 0
      for _ = 1, 400 do total = total + #n:update(DT, phys({ [1] = { "a", "b" } }), true) end
      expect.eq(total, 1, "only the new B, A held for 8 s never repeats")
      n:update(DT, phys(), true)
      expect.eq(keys(n:update(DT, phys({ [1] = { "a" } }), true)), "1a", "pressed again after a release")
    end)

    it("a direction repeats after 0.40 s and then every 0.12 s", function()
      local n = Nav.new(Config.nav)
      local times = {}
      local t = 0
      for i = 1, 300 do
        local ev = n:update(0.01, phys({ [2] = { "down" } }), true)
        t = i * 0.01
        for _ in ipairs(ev) do times[#times + 1] = t end
      end
      expect.near(times[1], 0.01, 1e-9, "the fresh edge fires at once")
      expect.near(times[2] - times[1], 0.40, 0.011, "first repeat after the delay")
      expect.near(times[3] - times[2], 0.12, 0.011, "then at the repeat rate")
      expect.near(times[4] - times[3], 0.12, 0.011)
      -- 20 s later the control is stuck: the repeats stop
      for _ = 1, 2000 do n:update(0.01, phys({ [2] = { "down" } }), true) end
      expect.truthy(n:stuck(2, "down"))
      local late = 0
      for _ = 1, 100 do late = late + #n:update(0.01, phys({ [2] = { "down" } }), true) end
      expect.eq(late, 0)
    end)

    it("opposite directions cancel and the last of two perpendicular directions wins", function()
      local n = Nav.new(Config.nav)
      expect.eq(keys(n:update(DT, phys({ [1] = { "left", "right" } }), true)), "", "left+right cancel")
      n:update(DT, phys(), true)
      expect.eq(keys(n:update(DT, phys({ [1] = { "left" } }), true)), "1left")
      expect.eq(keys(n:update(DT, phys({ [1] = { "left", "up" } }), true)), "1up", "up pressed last wins")
      -- releasing the winner does not make the other one fire (no phantom move)
      expect.eq(keys(n:update(DT, phys({ [1] = { "left" } }), true)), "")
      -- a diagonal never produces two events in one frame
      n:update(DT, phys(), true)
      expect.eq(#n:update(DT, phys({ [1] = { "up", "left" } }), true), 1)
      -- cancelled direction does not repeat
      n:update(DT, phys(), true)
      n:update(DT, phys({ [1] = { "left" } }), true)
      local extra = 0
      for _ = 1, 100 do extra = extra + #n:update(0.01, phys({ [1] = { "left", "right" } }), true) end
      expect.eq(extra, 0)
    end)

    it("disarmAll: what is held must be released once before it acts again (A, B and directions)", function()
      local n = Nav.new(Config.nav)
      local held = phys({ [1] = { "a", "b", "left" }, [3] = { "down" } })
      n:disarmAll(held)
      for _ = 1, 100 do expect.eq(#n:update(0.01, held, true), 0) end
      expect.truthy(n:active(1), "still non-neutral for the idle logic")
      -- A released, B and left still held: A is armed again, the others are not
      n:update(DT, phys({ [1] = { "b", "left" }, [3] = { "down" } }), true)
      expect.eq(keys(n:update(DT, phys({ [1] = { "a", "b", "left" }, [3] = { "down" } }), true)), "1a")
    end)

    it("disarming without a physical table disarms what the nav itself saw held", function()
      local n = Nav.new(Config.nav)
      n:update(DT, phys({ [2] = { "a" } }), true)
      n:disarmAll()
      n:update(DT, phys({ [2] = { "a" } }), true)
      expect.eq(#n:update(DT, phys({ [2] = { "a" } }), true), 0)
      n:update(DT, phys(), true)
      expect.eq(keys(n:update(DT, phys({ [2] = { "a" } }), true)), "2a")
    end)

    it("a control held more than 20 s is stuck: no events and not active, until it is released", function()
      local n = Nav.new(Config.nav)
      for _ = 1, 2100 do n:update(0.01, phys({ [1] = { "b" }, [2] = { "left" } }), true) end
      expect.truthy(n:stuck(1, "b"))
      expect.truthy(not n:active(1), "a stuck button is not activity for the menu idle logic")
      expect.truthy(n:anyHeld(1), "but the race idle logic still sees it held")
      expect.truthy(n:held(1, "b"))
      expect.truthy(n:heldFor(1, "b") > 20)
      -- a stuck stick must not eat the other buttons of the station
      expect.eq(keys(n:update(DT, phys({ [1] = { "b", "a" }, [2] = { "left" } }), true)), "1a")
      n:update(DT, phys(), true)
      expect.truthy(not n:stuck(1, "b"))
      expect.eq(keys(n:update(DT, phys({ [1] = { "b" } }), true)), "1b")
    end)

    it("an unfocused window reports nothing and nothing counts as a release; on regain everything held is disarmed", function()
      local n = Nav.new(Config.nav)
      n:update(DT, phys({ [1] = { "a" } }), true)
      -- the OS reports everything released while unfocused: ignored
      for _ = 1, 20 do expect.eq(#n:update(DT, phys(), false), 0) end
      expect.truthy(n:held(1, "a"), "no release was counted")
      -- regain with A held again: disarmed, no event even after more frames
      expect.eq(#n:update(DT, phys({ [1] = { "a" } }), true), 0)
      expect.eq(#n:update(DT, phys({ [1] = { "a" } }), true), 0)
      n:update(DT, phys(), true)
      expect.eq(keys(n:update(DT, phys({ [1] = { "a" } }), true)), "1a")
      -- regain with nothing held: the next press works at once
      n:update(DT, phys(), false)
      expect.eq(#n:update(DT, phys(), true), 0)
      expect.eq(keys(n:update(DT, phys({ [4] = { "b" } }), true)), "4b")
    end)

    it("a removed pad (all-false table) is a release without an event; a missing table is neutral", function()
      local n = Nav.new(Config.nav)
      n:update(DT, phys({ [2] = { "a" } }), true)
      expect.eq(#n:update(DT, { neutral(), neutral() }, true), 0)
      expect.truthy(not n:held(2, "a"))
      expect.eq(#n:update(DT, nil, true), 0)
    end)

    it("simultaneous input of several stations comes out in slot order", function()
      local n = Nav.new(Config.nav)
      local ev = n:update(DT, phys({ [4] = { "a" }, [2] = { "b", "up" }, [1] = { "down" }, [3] = { "a" } }), true)
      expect.eq(keys(ev), "1down,2up,2b,3a,4a")
    end)

    it("station activity tracks any non-neutral control and each station separately", function()
      local n = Nav.new(Config.nav)
      n:update(DT, phys({ [3] = { "a" } }), true)
      local active, anyHeld, held = n:context()
      expect.truthy(active[3] and anyHeld[3] and held[3].a)
      expect.truthy(not active[1] and not anyHeld[2] and not held[4].b)
    end)
  end)
end
