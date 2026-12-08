local mathx = require("src.core.mathx")
local rng = require("src.core.rng")
local serialize = require("src.core.serialize")

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("mathx", function()
    it("wraps angles into (-pi, pi]", function()
      expect.near(mathx.wrapAngle(3 * math.pi), math.pi, 1e-9)
      expect.near(mathx.wrapAngle(-math.pi / 2 - 2 * math.pi), -math.pi / 2, 1e-9)
    end)
    it("approaches without overshoot", function()
      expect.eq(mathx.approach(0, 1, 0.3), 0.3)
      expect.eq(mathx.approach(0.9, 1, 0.3), 1)
      expect.eq(mathx.approach(0, -1, 2), -1)
    end)
    it("interpolates piecewise curves", function()
      local c = { { 0, 0 }, { 1, 10 }, { 2, 0 } }
      expect.eq(mathx.curve(c, 0.5), 5)
      expect.eq(mathx.curve(c, 3), 0)
      expect.eq(mathx.curve(c, -1), 0)
    end)
  end)

  describe("rng", function()
    it("is reproducible for a seed", function()
      local a, b = rng.new(42), rng.new(42)
      for _ = 1, 100 do expect.eq(rng.next(a), rng.next(b)) end
    end)
    it("differs between seeds and stays in range", function()
      local a, b = rng.new(1), rng.new(2)
      expect.truthy(rng.next(a) ~= rng.next(b))
      local r = rng.new(7)
      for _ = 1, 1000 do
        local v = rng.next(r)
        expect.truthy(v >= 0 and v < 1)
        local k = rng.int(r, 3, 5)
        expect.truthy(k >= 3 and k <= 5 and k == math.floor(k))
      end
    end)
    it("matches a known sequence (cross-interpreter check)", function()
      local r = rng.new(12345)
      rng.next(r)
      expect.eq(r.state, (12345 * 48271) % 2147483647)
    end)
  end)

  describe("serialize", function()
    it("is stable regardless of insertion order", function()
      local a = { z = 1, a = { 3, 2.5 }, m = "x" }
      local b = { m = "x", a = { 3, 2.5 }, z = 1 }
      expect.eq(serialize.dump(a), serialize.dump(b))
    end)
    it("round-trips through load", function()
      local t = { a = 1.25, b = { 1, 2, 3 }, c = true, ["d-e"] = "q" }
      local s = serialize.dump(t, true)
      local back = (loadstring or load)("return " .. s)()
      expect.eq(serialize.dump(back), serialize.dump(t))
    end)
  end)
end
