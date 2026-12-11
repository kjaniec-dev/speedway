-- Presentation logic (G2-B): big font tables, tween/easing, text fitting, rider-tag declutter,
-- referee banner model and result/standings/podium models. All pure Lua (no LOVE).
local Bigfont = require("src.render.bigfont")
local Tween = require("src.render.tween")
local Format = require("src.render.format")
local Declutter = require("src.render.declutter")
local Banners = require("src.render.banners")
local Present = require("src.render.present")
local PixelFont = require("src.render.pixelfont")
local Icons = require("src.render.icons")
local Session = require("src.app.session")
local World = require("src.sim.world")

local function readFile(path)
  local f = assert(io.open(path, "r"))
  local s = f:read("*a")
  f:close()
  return s
end

-- a fake heat with just the fields the banner model reads
local function fakeHeat(over)
  local h = {
    decisions = {}, phase = "racing", laps = 4, track = { length = 100 },
    world = { tick = 0, riders = { { dist = 0 }, { dist = 0 }, { dist = 0 }, { dist = 0 } } },
    riders = { {}, {}, {}, {} },
  }
  for k, v in pairs(over or {}) do h[k] = v end
  return h
end

local function decision(code, tick, rider, title, detail)
  return { code = code, tick = tick, rider = rider, title = title or code, detail = detail }
end

local HZ = World.HZ

local function playAll(s)
  local guard = 0
  while s.state ~= "final" do
    if s.state == "heat" then
      Session.step(s, nil)
      guard = guard + 1
      if guard > HZ * 60 * 30 then error("session did not finish") end
    else
      Session.advance(s)
    end
  end
end

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("bigfont", function()
    it("has a numeral glyph of the declared size for every digit and clock character", function()
      for _, ch in ipairs({ "0", "1", "2", "3", "4", "5", "6", "7", "8", "9", ":", ".", "/", "+", "-", " " }) do
        local g = Bigfont.NUM_GLYPHS[ch]
        expect.truthy(g, "numeral " .. ch)
        expect.eq(#g, Bigfont.NUM_HEIGHT, "height of " .. ch)
        for _, row in ipairs(g) do expect.eq(#row, #g[1], "row width of " .. ch) end
      end
    end)

    it("smooths every 5x7 glyph into a 10x14 capital glyph", function()
      for ch in pairs(PixelFont.GLYPHS) do
        local g = Bigfont.CAPS_GLYPHS[ch]
        expect.truthy(g, ch)
        expect.eq(#g, 14)
        expect.eq(#g[1], 10)
      end
    end)

    it("Scale2x keeps solid pixels and rounds diagonals", function()
      local out = Bigfont.scale2x({ "#.", ".#" })
      expect.eq(#out, 4)
      expect.eq(#out[1], 4)
      -- a lone diagonal pair of pixels stays two blobs (no spurious fill)
      local n = 0
      for _, r in ipairs(out) do for c in r:gmatch("#") do n = n + #c end end
      expect.gt(n, 3)
    end)

    it("measures text widths without LOVE", function()
      expect.eq(Bigfont.width("num", ""), 0)
      expect.eq(Bigfont.width("num", "1"), 7)
      expect.eq(Bigfont.width("num", "11"), 15)
      expect.eq(Bigfont.width("num", "1:0", 1), 7 + 1 + 2 + 1 + 7)
      expect.eq(Bigfont.width("numi", "1"), 7 + 2)
      expect.eq(Bigfont.width("num", "1", 2), 14)
      expect.eq(Bigfont.height("caps"), 14)
      expect.eq(Bigfont.width("caps", "ab"), Bigfont.width("caps", "AB"))
    end)
  end)

  describe("icons", function()
    it("defines rectangular bitmaps with known colours for every banner icon", function()
      for _, spec in pairs(Banners.SPEC) do expect.truthy(Icons.DEFS[spec.icon], "missing icon " .. spec.icon) end
      for _, name in ipairs(Icons.NAMES) do
        local d = Icons.DEFS[name]
        for y, row in ipairs(d) do expect.eq(#row, #d[1], name .. " row " .. y) end
        local w, h = Icons.size(name)
        expect.eq(w, #d[1] + 2)
        expect.eq(h, #d + 2)
      end
    end)
  end)

  describe("tween", function()
    it("eases from 0 to 1 and clamps", function()
      for _, f in ipairs({ Tween.outCubic, Tween.inOutQuad, Tween.linear, Tween.outBack }) do
        expect.near(f(0), 0, 1e-9)
        expect.near(f(1), 1, 1e-9)
        expect.near(f(-3), 0, 1e-9)
        expect.near(f(4), 1, 1e-9)
      end
      expect.gt(Tween.outCubic(0.5), 0.5)
      expect.gt(Tween.outBack(0.8), 1) -- overshoots before settling
    end)

    it("staggers reveals by index", function()
      expect.eq(Tween.stagger(0.0, 2, 0.2, 0.3), 0)
      expect.gt(Tween.stagger(0.5, 2, 0.2, 0.3), 0)
      expect.eq(Tween.stagger(2, 2, 0.2, 0.3), 1)
    end)

    it("counts up to the target and never past it", function()
      expect.eq(Tween.countUp(0, 0, 1, 0, 9), 0)
      expect.eq(Tween.countUp(1, 0, 1, 0, 9), 9)
      expect.eq(Tween.countUp(5, 0, 1, 3, 9), 9)
      local prev = -1
      for i = 0, 20 do
        local v = Tween.countUp(i / 20, 0, 1, 0, 9)
        expect.truthy(v >= prev and v <= 9)
        prev = v
      end
    end)

    it("shapes a banner envelope: grow, hold, fade, gone", function()
      local _
      local g, a = Tween.envelope(0.1, 4, 0.2, 0.8)
      expect.near(g, 0.5, 1e-9)
      expect.eq(a, 1)
      g, a = Tween.envelope(2, 4, 0.2, 0.8)
      expect.eq(g, 1)
      expect.eq(a, 1)
      _, a = Tween.envelope(3.6, 4, 0.2, 0.8)
      expect.near(a, 0.5, 1e-9)
      _, a = Tween.envelope(4.0, 4, 0.2, 0.8)
      expect.eq(a, 0)
      _, a = Tween.envelope(-1, 4, 0.2, 0.8)
      expect.eq(a, 0)
    end)

    it("hash noise is deterministic and in range", function()
      for i = 1, 50 do
        local v = Tween.hash(i)
        expect.truthy(v >= 0 and v < 1)
        expect.eq(v, Tween.hash(i))
      end
    end)
  end)

  describe("format", function()
    it("formats the race clock and result times", function()
      expect.eq(Format.clock(0), "0:00.0")
      expect.eq(Format.clock(5.34), "0:05.3")
      expect.eq(Format.clock(65.3), "1:05.3")
      expect.eq(Format.clock(nil), "-:--.-")
      expect.eq(Format.time(62.349), "62.35")
      expect.eq(Format.time(nil), "--")
      expect.eq(Format.gap(63.5, 62.25), "+1.25")
      expect.eq(Format.gap(nil, 62), "")
      expect.eq(Format.place(2, true), "=2")
      expect.eq(Format.place(nil), "-")
      expect.eq(Format.ordinal(1), "1ST")
      expect.eq(Format.ordinal(2), "2ND")
      expect.eq(Format.ordinal(3), "3RD")
      expect.eq(Format.ordinal(4), "4TH")
      expect.eq(Format.ordinal(11), "11TH")
      expect.eq(Format.ordinal(22), "22ND")
    end)

    it("fits text into a pixel width with an ellipsis", function()
      expect.eq(Format.fit("ABC", 100, 1), "ABC")
      local t = Format.fit("A VERY LONG REFEREE MESSAGE", 60, 1)
      expect.truthy(PixelFont.width(t, 1) <= 60)
      expect.eq(t:sub(-2), "..")
      expect.eq(Format.fit("ABCDEF", 3, 1), "")
      expect.truthy(PixelFont.width(Format.fit("ABCDEF", 20, 2), 2) <= 20)
    end)

    it("wraps into lines that fit and truncates the last when over the limit", function()
      local lines = Format.wrap("ONE TWO THREE FOUR FIVE SIX", 60, 1, 5)
      for _, l in ipairs(lines) do expect.truthy(PixelFont.width(l, 1) <= 60, l) end
      expect.gt(#lines, 1)
      local two = Format.wrap("ONE TWO THREE FOUR FIVE SIX SEVEN EIGHT", 60, 1, 2)
      expect.eq(#two, 2)
      expect.truthy(PixelFont.width(two[2], 1) <= 60)
    end)
  end)

  describe("declutter", function()
    local function overlapsAny(out, items, n, body)
      for i = 1, n do
        for j = i + 1, n do
          if Declutter.overlap(out[i], out[j], 0) then return "tags " .. i .. " and " .. j end
        end
        for j = 1, n do
          local b = items[j]
          local r = { x = b.x - body, y = b.y - body, w = 2 * body, h = 2 * body }
          if Declutter.overlap(out[i], r, 0) then return "tag " .. i .. " hides rider " .. j end
        end
      end
      return nil
    end

    local function item(x, y, prio, human)
      return { x = x, y = y, w = human and 22 or 11, h = 9, mw = 5, mh = 5, prio = prio }
    end

    local OPTS = { clear = 18, body = 10, gap = 1, x0 = 0, y0 = 30, x1 = 640, y1 = 480 }

    it("keeps isolated tags straight above their riders without leader lines", function()
      local items = { item(100, 200, 2), item(250, 220, 3), item(400, 260, 1, true), item(550, 300, 4) }
      local out = Declutter.place(items, 4, OPTS, {})
      for i = 1, 4 do
        expect.truthy(not out[i].leader, "no leader for " .. i)
        expect.truthy(not out[i].mini)
        expect.eq(out[i].x + out[i].w / 2, items[i].x + (items[i].w % 2 == 1 and 0.5 or 0), "centred " .. i)
        expect.lt(out[i].y + out[i].h, items[i].y - OPTS.clear + 1)
      end
    end)

    it("separates four tags of riders bunched within a few pixels", function()
      local items = { item(300, 200, 2), item(306, 203, 3), item(312, 198, 4), item(296, 206, 1, true) }
      local out = Declutter.place(items, 4, OPTS, {})
      expect.eq(overlapsAny(out, items, 4, OPTS.body), nil)
      -- the human (prio 1, slot 4) keeps the default spot and the full-size tag
      expect.truthy(not out[4].mini)
      expect.truthy(not out[4].leader)
      expect.eq(out[4].w, 22)
    end)

    it("gives the human priority even when listed last", function()
      local items = { item(300, 200, 3), item(300, 200, 4), item(300, 200, 2), item(300, 200, 1, true) }
      local out = Declutter.place(items, 4, OPTS, {})
      expect.truthy(not out[4].moved)
      expect.truthy(not out[4].mini)
    end)

    it("shrinks to markers and keeps every tag inside the bounds", function()
      local items = { item(5, 40, 1, true), item(8, 42, 2), item(10, 41, 3), item(12, 44, 4) }
      local out = Declutter.place(items, 4, OPTS, {})
      for i = 1, 4 do
        expect.truthy(out[i].x >= OPTS.x0 and out[i].y >= OPTS.y0, "inside " .. i)
        expect.truthy(out[i].x + out[i].w <= OPTS.x1 and out[i].y + out[i].h <= OPTS.y1)
      end
      for i = 1, 4 do
        for j = i + 1, 4 do
          if not (out[i].forced or out[j].forced) then expect.truthy(not Declutter.overlap(out[i], out[j], 0)) end
        end
      end
    end)

    it("draws a leader line from a displaced tag to its rider", function()
      local items = { item(300, 200, 1, true), item(302, 200, 2) }
      local out = Declutter.place(items, 2, OPTS, {})
      expect.truthy(out[2].moved)
      expect.truthy(out[2].leader)
      expect.truthy(out[2].lx and out[2].ly and out[2].ax and out[2].ay)
    end)

    it("reuses the output tables between frames", function()
      local items = { item(100, 200, 1, true), item(103, 200, 2) }
      local out = Declutter.place(items, 2, OPTS, {})
      local first = out[2]
      Declutter.place(items, 2, OPTS, out)
      expect.truthy(out[2] == first)
    end)

    it("is deterministic and tolerates a single rider", function()
      local items = { item(100, 200, 1, true) }
      local a = Declutter.place(items, 1, OPTS, {})
      local b = Declutter.place(items, 1, OPTS, {})
      expect.eq(a[1].x, b[1].x)
      expect.eq(a[1].y, b[1].y)
    end)
  end)

  describe("banners", function()
    it("has a deliberate spec for every decision code in the referee and the heat", function()
      local seen = {}
      for _, path in ipairs({ "src/sim/referee.lua", "src/sim/heat.lua" }) do
        for code in readFile(path):gmatch('code = "([A-Z_]+)"') do seen[code] = true end
      end
      local n = 0
      for code in pairs(seen) do
        n = n + 1
        expect.truthy(Banners.SPEC[code], "no banner spec for " .. code)
        local s = Banners.SPEC[code]
        expect.truthy(s.icon and s.color and s.life and s.prio, "incomplete spec " .. code)
        expect.gt(s.life, 0)
      end
      expect.gt(n, 10)
      -- and the other way round: no spec for a code the simulation cannot emit
      for code in pairs(Banners.SPEC) do expect.truthy(seen[code], "stale spec " .. code) end
    end)

    it("falls back to a generic spec for an unknown code", function()
      local s = Banners.spec("SOMETHING_NEW")
      expect.truthy(s.icon and s.life)
    end)

    it("shows the highest priority decision as the main banner, others as compact lines", function()
      local h = fakeHeat()
      h.world.tick = 10 * HZ
      h.decisions = {
        decision("CRASH", 9 * HZ, 1, "CRASH", "RED DOWN"),
        decision("WARNING", 9.2 * HZ, 2, "WARNING", "BLUE - REAR CONTACT"),
        decision("TIME_PENALTY", 9.5 * HZ, 3, "TIME PENALTY +3S", "WHITE"),
      }
      local r = Banners.collect(h, h.world.tick)
      expect.eq(r.main.code, "TIME_PENALTY")
      expect.eq(r.n, 2)
      expect.eq(r.list[1].code, "WARNING") -- newest first among the rest
      expect.eq(r.list[2].code, "CRASH")
    end)

    it("never lets a compact decision take the main banner", function()
      local h = fakeHeat()
      h.world.tick = 10 * HZ
      h.decisions = { decision("CRASH", 9.9 * HZ, 1, "CRASH", "X DOWN"), decision("RACING_INCIDENT", 9.95 * HZ, nil) }
      local r = Banners.collect(h, h.world.tick)
      expect.eq(r.main, nil)
      expect.eq(r.n, 2)
    end)

    it("expires decisions after their life, holds red-flag ones while stopped until the restart", function()
      local h = fakeHeat({ phase = "racing" })
      h.decisions = { decision("WARNING", 0, 1) }
      h.world.tick = math.floor(3.9 * HZ)
      expect.eq(Banners.collect(h, h.world.tick).main.code, "WARNING")
      h.world.tick = math.floor(4.1 * HZ)
      expect.eq(Banners.collect(h, h.world.tick).main, nil)
      -- red flag: stays while stopped, however long
      h.decisions = { decision("RACE_STOPPED", 0, nil, "RACE STOPPED", "SERIOUS INCIDENT") }
      h.phase = "stopped"
      h.world.tick = 30 * HZ
      expect.eq(Banners.collect(h, h.world.tick).main.code, "RACE_STOPPED")
      -- the restart replaces it (higher priority) and the old one no longer holds
      h.phase = "grid"
      h.decisions[2] = decision("RESTART", 30 * HZ, nil, "RESTART 1/2", "serious incident")
      local r = Banners.collect(h, h.world.tick)
      expect.eq(r.main.code, "RESTART")
      expect.eq(r.n, 0)
    end)

    it("collapses a repeated identical decision within a second", function()
      local h = fakeHeat()
      h.world.tick = 5 * HZ
      h.decisions = { decision("WARNING", 4 * HZ, 2, "WARNING", "A"), decision("WARNING", 4 * HZ + 5, 2, "WARNING", "A") }
      local r = Banners.collect(h, h.world.tick)
      expect.eq(r.n, 0)
      expect.eq(r.main.code, "WARNING")
    end)

    it("caps the compact list", function()
      local h = fakeHeat()
      h.world.tick = 5 * HZ
      for k = 1, 8 do h.decisions[k] = decision("CRASH", 4 * HZ + k * 12, k % 4 + 1, "CRASH", "R" .. k) end
      local r = Banners.collect(h, h.world.tick)
      expect.eq(r.n, Banners.MAX_COMPACT)
    end)

    it("words every code deliberately", function()
      local h, s = Banners.text(decision("CUTTING", 0, 1, "TIME PENALTY +3S", "BLUE GAINED A PLACE"))
      expect.eq(h, "CORNER CUT")
      expect.eq(s, "TIME PENALTY +3S - BLUE GAINED A PLACE")
      h, s = Banners.text(decision("WRONG_WAY", 0, 1, "EXCLUDED", "RED RODE THE WRONG WAY"))
      expect.eq(h, "WRONG WAY")
      expect.truthy(s:find("EXCLUDED", 1, true))
      h, s = Banners.text(decision("RESTART", 0, nil, "RESTART 1/2", "false start"))
      expect.eq(h, "RESTART 1/2")
      expect.eq(s, "FALSE START")
      h = Banners.text(decision("TIME_PENALTY", 0, 1, "TIME PENALTY +3S", "x"))
      expect.eq(h, "TIME PENALTY +3S")
    end)

    it("derives GO, final lap and chequered status from the heat alone", function()
      local h = fakeHeat()
      h.raceStartTick = 100
      h.world.tick = 100 + math.floor(0.5 * HZ)
      local kind, age = Banners.status(h)
      expect.eq(kind, "go")
      expect.near(age, 0.5, 0.01)
      h.world.tick = 100 + 5 * HZ
      expect.eq(Banners.status(h), nil)
      h.world.riders[2].dist = 3 * 100 + 30 -- leader 30 m into the last lap
      kind, age = Banners.status(h)
      expect.eq(kind, "lastlap")
      expect.gt(age, 0)
      h.world.riders[2].dist = 3 * 100 + 200
      expect.eq(Banners.status(h), nil)
      h.firstFinishTick = h.world.tick - HZ
      h.phase = "finishing"
      kind = Banners.status(h)
      expect.eq(kind, "chequered")
      h.firstFinishTick = h.world.tick - 6 * HZ
      expect.eq(Banners.status(h), nil)
    end)

    it("reports the leader's lap", function()
      local h = fakeHeat()
      h.world.riders[3].dist = 250
      local lap, laps = Banners.leaderLap(h)
      expect.eq(lap, 3)
      expect.eq(laps, 4)
      h.world.riders[3].dist = 999
      expect.eq(Banners.leaderLap(h), 4)
    end)
  end)

  describe("present", function()
    it("labels humans YOU when alone and P1..P4 when several play", function()
      expect.eq(Present.humanLabel(1, 1), "YOU")
      expect.eq(Present.humanLabel(3, 1), "YOU")
      expect.eq(Present.humanLabel(1, 2), "P1")
      expect.eq(Present.humanLabel(4, 3), "P4")
    end)

    local s
    local function session()
      if not s then
        s = Session.new({ profile = "simulation", heats = 3, seed = 4, humans = { 2 } })
        playAll(s)
      end
      return s
    end

    it("builds result rows in classification order with gaps, status and winner", function()
      local ss = session()
      local rows = Present.resultRows(ss.comp.results[1].result)
      expect.eq(#rows, 4)
      for i = 1, 4 do
        local r = rows[i]
        expect.truthy(r.status == "finished" or r.status == "dnf" or r.status == "excluded")
        if r.status == "finished" and i > 1 then expect.truthy(r.gap == nil or r.gap >= 0) end
      end
      expect.truthy(rows[1].winner)
      expect.eq(rows[1].pos, 1)
      for i = 2, 4 do expect.truthy(not rows[i].winner) end
    end)

    it("builds standings rows ordered by points with per-heat points that add up", function()
      local ss = session()
      local rows = Present.standingsRows(ss.comp)
      expect.eq(#rows, 4)
      for i, r in ipairs(rows) do
        if i > 1 then expect.truthy(rows[i - 1].points >= r.points) end
        local sum = 0
        for _, g in ipairs(r.perHeat) do sum = sum + g end
        expect.eq(sum, r.points, r.name)
        expect.eq(#r.perHeat, ss.comp.played)
        expect.eq(r.gained, r.perHeat[#r.perHeat])
      end
    end)

    it("computes the movement since the previous heat from the recorded results", function()
      local ss = session()
      local prev = Present.standingsAt(ss.comp, ss.comp.played - 1)
      local posBefore = {}
      for _, r in ipairs(prev) do posBefore[r.slot] = r.position end
      for _, r in ipairs(Present.standingsRows(ss.comp)) do
        expect.eq(r.delta, posBefore[r.slot] - r.pos)
      end
      -- after heat 1 there is nothing to compare with
      local one = Session.new({ profile = "arcade", heats = 2, seed = 9 })
      while one.state == "heat" do Session.step(one, nil) end
      for _, r in ipairs(Present.standingsRows(one.comp)) do expect.eq(r.delta, 0) end
    end)

    it("does not modify the competition when computing earlier standings", function()
      local ss = session()
      local before = {}
      for i = 1, 4 do before[i] = ss.comp.points[i] end
      Present.standingsAt(ss.comp, 1)
      for i = 1, 4 do expect.eq(ss.comp.points[i], before[i]) end
    end)

    it("arranges the podium 2-1-3 with the 4th beside it and equal steps for a tie", function()
      local rows = {
        { pos = 1, name = "A" }, { pos = 2, name = "B" }, { pos = 3, name = "C" }, { pos = 4, name = "D" },
      }
      local cols = Present.podium(rows)
      expect.eq(#cols, 4)
      expect.eq(cols[1].row.name, "B")
      expect.eq(cols[2].row.name, "A")
      expect.eq(cols[3].row.name, "C")
      expect.eq(cols[4].row.name, "D")
      expect.eq(cols[2].step, 3)
      expect.eq(cols[1].step, 2)
      expect.eq(cols[3].step, 1)
      expect.eq(cols[4].step, 0)
      local tie = Present.podium({ { pos = 1 }, { pos = 1 }, { pos = 3 }, { pos = 4 } })
      expect.eq(tie[1].step, 3)
      expect.eq(tie[2].step, 3)
    end)

    it("lists the next heat's gates in gate order", function()
      local one = Session.new({ profile = "arcade", heats = 4, seed = 3 })
      local list, heatNo = Present.nextGates(one.comp)
      expect.eq(heatNo, 1)
      for g = 1, 4 do expect.eq(list[g].gate, g) end
      one.comp.played = 4
      expect.eq(Present.nextGates(one.comp), nil)
    end)

    it("limits the heat-by-heat columns to the most recent ones", function()
      local first, last, cut = Present.heatColumns(3, 8)
      expect.eq(first, 1); expect.eq(last, 3); expect.truthy(not cut)
      first, last, cut = Present.heatColumns(12, 8)
      expect.eq(first, 5); expect.eq(last, 12); expect.truthy(cut)
    end)

    it("summarises referee notes, collapsing repeats and capping the list", function()
      local result = { decisions = {
        decision("CRASH", 1, 1, "CRASH", "X"),
        decision("WARNING", 2, 2, "WARNING", "A"),
        decision("WARNING", 3, 2, "WARNING", "A"),
        decision("TIME_PENALTY", 4, 2, "TIME PENALTY +3S", "B"),
        decision("EXCLUDED", 5, 3, "EXCLUDED", "C"),
        decision("RESTART", 6, nil, "RESTART 1/2", "d"),
      } }
      local lines = Present.refereeLines(result)
      expect.eq(#lines, 3)
      expect.eq(lines[1].code, "WARNING")
      expect.eq(lines[3].code, "EXCLUDED")
      local capped = Present.refereeLines(result, 2)
      expect.eq(#capped, 2)
      expect.eq(capped[2].code, "MORE")
    end)
  end)
end
