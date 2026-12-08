local Track = require("src.sim.track")
local Surface = require("src.sim.surface")
local Layout = require("src.render.layout")

local function copy(t)
  local o = {}
  for k, v in pairs(t) do o[k] = type(v) == "table" and copy(v) or v end
  return o
end

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect
  local def = require("tracks.classic")
  local tr = Track.build(def)

  describe("track geometry", function()
    it("builds the classic stadium with plausible size", function()
      -- inner kerb: 2 straights of 36 m + 2 semicircles of r = 12 m
      expect.near(tr.length, 2 * 36 + 2 * math.pi * 12, 0.5)
      expect.near(tr.bounds.maxX, -tr.bounds.minX, 0.2, "symmetric x")
    end)

    it("round-trips track coordinates through world space", function()
      for s = 0, tr.length, 7.3 do
        for _, d in ipairs({ -1.0, 0.0, 2.5, 6.0 }) do
          local x, y = Track.pointAt(tr, s, d)
          local s2, d2 = Track.project(tr, x, y)
          local ds = math.abs(s2 - s)
          ds = math.min(ds, tr.length - ds)
          expect.lt(ds, 0.1, "s at " .. s)
          expect.near(d2, d, 0.05, "d at " .. s)
        end
      end
    end)

    it("hinted projection matches brute force along a lap", function()
      local hint
      for s = 0, tr.length, 0.4 do
        local x, y = Track.pointAt(tr, s, 3.1)
        local s1, d1, idx = Track.project(tr, x, y, hint)
        local s2, d2 = Track.project(tr, x, y)
        hint = idx
        expect.near(s1, s2, 1e-6)
        expect.near(d1, d2, 1e-6)
      end
    end)

    it("is wider in the bends than on the straights", function()
      local straight = Track.widthAt(tr, 0) -- start line is on the home straight
      local maxW = 0
      for i = 1, tr.n do maxW = math.max(maxW, tr.w[i]) end
      expect.near(straight, def.straight_width, 0.05)
      expect.gt(maxW, straight + 1)
      expect.lt(maxW, 8.5 + 1e-6)
    end)

    it("races counterclockwise (infield on the left)", function()
      -- heading at the start line points +x on the bottom straight
      expect.near(Track.headingAt(tr, 0), 0, 0.01)
      local _, d = Track.project(tr, 0, 0)
      expect.lt(d, 0, "centre of the stadium is infield")
    end)

    it("supports asymmetric layouts", function()
      local a = {
        id = "asym", straight_width = 7, start = { edge = 4, at = 0.5 },
        kerb = {
          { x = 34, y = -10, r = 10, w = 8 },
          { x = 28, y = 14, r = 14, w = 9 },
          { x = -30, y = 12, r = 9, w = 8 },
          { x = -30, y = -12, r = 12, w = 8.5 },
        },
      }
      local t2 = Track.build(a)
      expect.gt(t2.length, 100)
      local x, y = Track.pointAt(t2, 40, 2)
      local s2, d2 = Track.project(t2, x, y)
      expect.near(s2, 40, 0.1)
      expect.near(d2, 2, 0.05)
    end)

    it("rejects invalid definitions with clear errors", function()
      local cw = copy(def)
      cw.kerb = { cw.kerb[4], cw.kerb[3], cw.kerb[2], cw.kerb[1] }
      expect.errors(function() Track.build(cw) end, "not a left turn")
      local big = copy(def)
      big.kerb[1].r = 40
      expect.errors(function() Track.build(big) end, "too large")
      local nostart = copy(def)
      nostart.start = nil
      expect.errors(function() Track.build(nostart) end, "start")
    end)
  end)

  describe("surface", function()
    local sf = Surface.new(tr)
    it("is slick inside, grippy outside, grass is worst", function()
      local gin = Surface.sample(sf, 20, 0.05)
      local gmid = Surface.sample(sf, 20, 0.5)
      local gout, looseOut = Surface.sample(sf, 20, 0.95)
      local ggrass, _, drag = Surface.sample(sf, 20, -0.1)
      expect.lt(gin, gmid)
      expect.lt(gmid, gout)
      expect.gt(looseOut, 0.3)
      expect.lt(ggrass, gin)
      expect.gt(drag, 0)
    end)
  end)

  describe("stadium visibility", function()
    it("every stadium fits both logical resolutions readably", function()
      for _, id in ipairs(require("tracks.index")) do
        local t = Track.build(require("tracks." .. id))
        for res in pairs(Layout.RESOLUTIONS) do
          local L = Layout.fit(t.bounds, res)
          expect.gt(L.ppm, Layout.MIN_PPM, id .. " @ " .. res)
          local x0, y0 = Layout.toScreen(L, t.bounds.minX, t.bounds.maxY)
          local x1, y1 = Layout.toScreen(L, t.bounds.maxX, t.bounds.minY)
          expect.truthy(x0 >= 0 and x1 <= L.w, id .. " horizontal fit @ " .. res)
          expect.truthy(y0 >= L.hudTop and y1 <= L.h - L.hudBottom, id .. " vertical fit @ " .. res)
        end
      end
    end)
  end)
end
