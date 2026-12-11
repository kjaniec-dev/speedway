-- Stadium art (G2-B): pure-logic checks that need no LÖVE. The floor plan must keep every structure off
-- the racing surface (kerb, fence, apron) at both logical resolutions; generators must be
-- deterministic; the spec must validate; the lighting shadow settings must be sane.
local Track = require("src.sim.track")
local Layout = require("src.render.layout")
local Plan = require("src.render.stadium.plan")
local Spec = require("src.render.stadium.spec")
local Rng = require("src.render.stadium.rng")
local Crowd = require("src.render.stadium.crowd")
local Lighting = require("src.render.lighting")

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  local specDef = require("stadiums.classic")
  local trackDef = require("tracks.classic")
  local tr = Track.build(trackDef)

  describe("stadium spec", function()
    it("resolves into colour tables and keeps the spec untouched", function()
      local before = specDef.palette.dirt_mid
      local R = Spec.resolve(specDef)
      expect.eq(specDef.palette.dirt_mid, before)
      expect.eq(type(R.P.dirt_mid[1]), "number")
      expect.eq(#R.P.grass, 3)
      expect.truthy(#R.sponsors >= 8, "enough sponsors for varied boards")
      expect.truthy(#R.crowd.clubsRGB >= 2)
      expect.eq(R.logo.year, "'96")
      for _, v in ipairs(R.P.dirt_mid) do expect.between(v, 0, 1) end
    end)
    it("rejects bad colours and missing keys with a clear error", function()
      expect.errors(function() Spec.hex("red") end, "bad colour")
      local bad = {}
      for k, v in pairs(specDef) do bad[k] = v end
      bad.palette = { concourse = "#000000" }
      expect.errors(function() Spec.resolve(bad) end, "palette.")
    end)
    it("uses unique fictional sponsor names", function()
      local seen = {}
      for _, s in ipairs(specDef.sponsors) do
        expect.truthy(not seen[s.text], "duplicate sponsor " .. s.text)
        seen[s.text] = true
      end
    end)
    it("carries no simulation keys", function()
      expect.eq(specDef.surface, nil)
      expect.eq(specDef.kerb, nil)
    end)
  end)

  describe("seeded generator", function()
    it("is deterministic and stays in range", function()
      local a, b, c = Rng.new(7), Rng.new(7), Rng.new(8)
      local differs = false
      for _ = 1, 200 do
        local x, y, z = a:random(), b:random(), c:random()
        expect.eq(x, y)
        expect.truthy(x >= 0 and x < 1)
        if x ~= z then differs = true end
      end
      expect.truthy(differs, "different seeds give different streams")
      for _ = 1, 200 do
        local n = a:random(3, 9)
        expect.between(n, 3, 9)
        expect.eq(n, math.floor(n))
      end
      expect.between(a:random(5), 1, 5)
    end)
  end)

  describe("floor plan", function()
    for _, res in ipairs({ "640x512", "512x384" }) do
      local L = Layout.fit(tr.bounds, res)
      local plan = Plan.compute(tr, L, specDef)
      it(res .. ": no structure touches the track surface, kerb, fence or apron", function()
        local worst, who = Plan.worstClearance(tr, L, plan, Track.project)
        if worst < 0.05 then error(("%s is %.2f m from the track"):format(tostring(who), worst)) end
      end)
      it(res .. ": bands keep clear of the HUD bars and the segments do not overlap", function()
        for _, band in ipairs({ plan.top, plan.bottom }) do
          expect.truthy(band.depth > 10, "band deep enough")
          local lo, hi = math.min(band.frontY, band.backY), math.max(band.frontY, band.backY)
          expect.truthy(lo >= L.hudTop, "below the top bar")
          expect.truthy(hi <= L.h - L.hudBottom, "above the bottom bar")
        end
        for _, band in ipairs({ plan.top, plan.bottom }) do
          local names = band == plan.top and { "pits", "stand", "plaza" } or { "yard", "stand", "plaza" }
          local prev = -1
          for _, n in ipairs(names) do
            local s = band[n]
            expect.truthy(s.x0 > prev, n .. " starts after the previous segment")
            expect.truthy(s.x1 <= L.w, n .. " inside the screen")
            prev = s.x1
          end
        end
      end)
      it(res .. ": the infield middle stays free for the gantry and banners", function()
        local cx, cy = L.w / 2, L.oy
        for _, r in ipairs(plan.rects) do
          if r.zone == "infield" then
            local overlaps = r.x < cx + 75 and r.x + r.w > cx - 75 and r.y < cy + 32 and r.y + r.h > cy - 50
            expect.truthy(not overlaps, r.id .. " blocks the middle of the infield")
          end
        end
      end)
      it(res .. ": towers sit in the four corner strips, inside the screen", function()
        expect.eq(#plan.towers, 4)
        for _, t in ipairs(plan.towers) do
          expect.truthy(t.x > 4 and t.x < L.w - 4)
          expect.truthy(t.y - plan.mastH - 10 > L.hudTop and t.y < L.h - L.hudBottom)
        end
      end)
    end
    it("the plan is deterministic", function()
      local L = Layout.fit(tr.bounds, "640x512")
      local a, b = Plan.compute(tr, L, specDef), Plan.compute(tr, L, specDef)
      expect.eq(#a.rects, #b.rects)
      for i, r in ipairs(a.rects) do
        expect.eq(r.x, b.rects[i].x)
        expect.eq(r.h, b.rects[i].h)
      end
    end)
  end)

  describe("crowd", function()
    local R = Spec.resolve(specDef)
    local function gen(seed)
      local rows = {}
      for r = 0, 4 do rows[#rows + 1] = { y = 100 + r * 5, x0 = 20, x1 = 420, depth01 = r / 5 } end
      return Crowd.generate(Rng.new(seed), { crowd = R.crowd }, rows, { 200 }, { x0 = 20, x1 = 420, clubs = 3 })
    end
    it("is reproducible and varied", function()
      local a, b, c = gen(3), gen(3), gen(4)
      expect.eq(#a.still, #b.still)
      expect.eq(#a.active, #b.active)
      for i = 1, math.min(#a.still, 50) do
        expect.eq(a.still[i].x, b.still[i].x)
        expect.eq(a.still[i].shirt, b.still[i].shirt)
      end
      expect.truthy(#a.still > 200, "a stand holds a crowd")
      expect.truthy(#a.still ~= #c.still or a.still[1].shirt ~= c.still[1].shirt, "another seed differs")
    end)
    it("keeps the aisle free and animates only a minority", function()
      local a = gen(5)
      for _, p in ipairs(a.still) do expect.truthy(math.abs(p.x - 200) > 4, "person in the aisle") end
      local share = #a.active / #a.still
      expect.between(share, 0.05, 0.45)
    end)
    it("pose patterns cover every frame and only use known poses", function()
      for name, pat in pairs(Crowd.PATTERNS) do
        expect.eq(#pat, Crowd.FRAMES, name)
        for _, v in ipairs(pat) do expect.between(v, 0, 5) end
      end
      for _, p in ipairs(gen(6).active) do
        for k = 1, Crowd.FRAMES do expect.between(Crowd.poseOf(p, k), 0, 5) end
      end
    end)
  end)

  describe("lighting shadows", function()
    local lamps = { { 0, 0, -1, 1, 10, 100 }, { 0, 0, 1, 1, 630, 100 }, { 0, 0, -1, -1, 10, 400 },
      { 0, 0, 1, -1, 630, 400 } }
    it("daylight: only the sun shadow, no extras", function()
      local ctx, at = Lighting.shadow(false, 640, lamps)
      expect.eq(ctx.shadowAlpha, 0.42)
      expect.eq(#ctx.extraShadows, 0)
      expect.eq(at(100, 100), ctx)
    end)
    it("floodlit: one extra shadow per tower, reused table, finite and away from the tower", function()
      local ctx, at = Lighting.shadow(true, 640, lamps, { alpha = 0.3, spread = 3 })
      expect.lt(ctx.shadowAlpha, 0.42)
      expect.eq(#ctx.extraShadows, 4)
      local first = ctx.extraShadows[1]
      local got = at(320, 260)
      expect.eq(got, ctx)
      expect.eq(ctx.extraShadows[1], first)
      for _, e in ipairs(ctx.extraShadows) do
        expect.finite(e[1]); expect.finite(e[2])
        expect.between(e[3], 0, 0.3)
        expect.truthy(math.abs(e[1]) <= 3.01 and math.abs(e[2]) <= 3.01)
      end
      -- a rider right of the left towers is shadowed to the right of them
      expect.gt(ctx.extraShadows[1][1], 0)
      expect.lt(ctx.extraShadows[2][1], 0)
    end)
  end)
end
