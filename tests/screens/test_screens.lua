-- Arcade screens (G3 stream E). The pure helpers are checked everywhere; the drawing tests need LÖVE and only run
-- inside `love . --test` (plain Lua skips them): every screen at both logical resolutions draws without error, no
-- canvas is created after the first frame, all text stays inside the canvas (PixelFont / Bigfont widths), the
-- number of draw calls per frame stays bounded, and a real machine driven through the whole arcade loop draws on
-- every frame.
local PixelFont = require("src.render.pixelfont")
local Bigfont = require("src.render.bigfont")
local C = require("src.render.arcade.common")
local Join = require("src.render.arcade.join")
local Machine = require("src.arcade.machine")
local Config = require("config.arcade")
local F = require("tests.screens.fixtures")

local RES = { "640x512", "512x384" }

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("arcade screens: pure helpers", function()
    it("formats record times and dates", function()
      expect.eq(C.fmtMs(15380), "15.38")
      expect.eq(C.fmtMs(62350), "1:02.35")
      expect.eq(C.fmtMs(599990), "9:59.99")
      expect.eq(C.fmtDate(nil), "--")
      expect.eq(C.fmtDate(1796000000), os.date("!%d %b %y", 1796000000):upper())
      expect.eq(C.fmtDate(1796000000), C.fmtDate(1796000000)) -- cached value
    end)

    it("geometry exists for both resolutions and leaves a body area", function()
      for _, w in ipairs({ 640, 512 }) do
        local L = { w = w, h = w == 640 and 512 or 384 }
        local g = C.geom(L)
        expect.truthy(g.bottom - g.top > L.h / 2)
        expect.eq(g.big, w == 640)
      end
    end)

    it("prompt rows are measured with the font metrics", function()
      local items = { { btn = "A", text = "JOIN" }, { btn = "B", text = "LEAVE" } }
      local w = C.footerWidth(items)
      expect.gt(w, PixelFont.width("JOIN") + PixelFont.width("LEAVE"))
      expect.lt(w, 300)
    end)

    it("JOIN countdown follows the join window, the maximum and the entry route", function()
      local seats = {}
      for i = 1, 4 do seats[i] = { joined = false, joinT = 0 } end
      seats[1].joined, seats[1].joinT = true, 1.0
      local m = { host = 1, seats = seats, t = 1.2, cfg = { join = { window = 4, max = 8 } }, x = { joinAuto = true } }
      expect.near(Join.countdown(m), 3.0, 0.001)
      seats[2].joined, seats[2].joinT = true, 0.5 -- a fresh join restarts the window
      expect.near(Join.countdown(m), 3.5, 0.001)
      m.t = 7.9
      expect.near(Join.countdown(m), 0.1, 0.001) -- the maximum wins
      m.x.joinAuto = false -- entered from MODE by B: no automatic advance
      expect.eq(Join.countdown(m), nil)
      m.x.joinAuto = true
      m.host = nil
      expect.eq(Join.countdown(m), nil)
    end)

    it("the fixtures cover every machine state, attract page and overlay kind", function()
      local seenState, seenPage, seenOverlay = {}, {}, {}
      for _, sc in ipairs(F.scenes()) do
        local m = sc.build()
        seenState[m.state] = true
        if m.state == "attract" then seenPage[m.page] = true end
        if m.overlay then seenOverlay[m.overlay.kind] = true end
      end
      for _, s in ipairs(Machine.STATES) do expect.truthy(seenState[s], "state " .. s) end
      for _, p in ipairs(Config.attract.pages) do expect.truthy(seenPage[p], "page " .. p) end
      for _, k in ipairs({ "still_there", "controller_lost", "focus", "seat_idle", "records_unsaved" }) do
        expect.truthy(seenOverlay[k], "overlay " .. k)
      end
    end)
  end)

  if not (love and love.graphics) then return end

  local Bikes = require("src.render.bikes")
  local AS = require("src.render.arcade_screens")

  local function newL(res)
    local Layout = require("src.render.layout")
    local r = Layout.RESOLUTIONS[res]
    return { w = r.w, h = r.h, res = res, hudTop = r.hudTop, hudBottom = r.hudBottom, ppm = 1, ox = 0, oy = r.h }
  end

  love.graphics.setDefaultFilter("nearest", "nearest")
  PixelFont.load()

  local curRes
  local function useRes(res)
    local L = newL(res)
    if curRes ~= res then
      Bikes.setResolution(res)
      curRes = res
    end
    AS.prepare(L)
    return L
  end

  -- luacheck: push ignore 122
  -- Wrap the text and draw primitives for the duration of fn; returns the recorded texts and the call count.
  local DRAWS = { "rectangle", "draw", "print", "polygon", "line", "circle" }
  local function instrument(_L, fn)
    local texts, calls, canvases = {}, 0, 0
    local origP, origB = PixelFont.print, Bigfont.print
    PixelFont.print = function(text, x, y, color, scale, shadow)
      texts[#texts + 1] = { kind = "pixel", text = tostring(text), x = x, y = y, w = PixelFont.width(tostring(text), scale or 1),
        h = 7 * (scale or 1) }
      return origP(text, x, y, color, scale, shadow)
    end
    Bigfont.print = function(kind, text, x, y, color, opts)
      local sc = opts and opts.scale or 1
      texts[#texts + 1] = { kind = kind, text = tostring(text), x = x, y = y, w = Bigfont.width(kind, text, sc),
        h = Bigfont.height(kind, sc) }
      return origB(kind, text, x, y, color, opts)
    end
    local orig = {}
    for _, name in ipairs(DRAWS) do
      local f = love.graphics[name]
      orig[name] = f
      love.graphics[name] = function(...)
        calls = calls + 1
        return f(...)
      end
    end
    local origCanvas = love.graphics.newCanvas
    love.graphics.newCanvas = function(...)
      canvases = canvases + 1
      return origCanvas(...)
    end
    local ok, err = pcall(fn)
    PixelFont.print, Bigfont.print = origP, origB
    for name, f in pairs(orig) do love.graphics[name] = f end
    love.graphics.newCanvas = origCanvas
    if not ok then error(err, 0) end
    return texts, calls, canvases
  end

  -- luacheck: pop

  local function withCanvas(L, fn)
    local cv = love.graphics.newCanvas(L.w, L.h)
    love.graphics.setCanvas(cv)
    love.graphics.clear(0, 0, 0, 1)
    local ok, err = pcall(fn)
    love.graphics.setCanvas()
    if not ok then error(err, 0) end
  end

  describe("arcade screens: drawing", function()
    for _, res in ipairs(RES) do
      it("every screen draws without error at " .. res, function()
        local L = useRes(res)
        for _, sc in ipairs(F.scenes()) do
          local m, env = sc.build()
          local ok, err = pcall(function() withCanvas(L, function() AS.draw(L, m, env) end) end)
          if not ok then error(sc.name .. ": " .. tostring(err), 0) end
        end
      end)

      it("every screen draws at the first instants and survives missing data at " .. res, function()
        local L = useRes(res)
        for _, sc in ipairs(F.scenes()) do
          for _, f in ipairs({ 0, 0.05, 0.3, 0.9 }) do
            local m, env = sc.build()
            m.t, m.pageT = f, f
            if m.podium then m.podium.t = f end
            for slot = 1, 4 do if m.seats[slot].joined then m.seats[slot].joinT = f end end
            env.time, env.anim = f, f
            local ok, err = pcall(function() withCanvas(L, function() AS.draw(L, m, env) end) end)
            if not ok then error(sc.name .. " at " .. f .. ": " .. tostring(err), 0) end
          end
        end
        -- no records provider, no session, no env at all
        local m = F.scenes()[2].build() -- title
        withCanvas(L, function() AS.draw(L, m, nil) end)
        m.page = "records"
        withCanvas(L, function() AS.draw(L, m, { time = 1 }) end)
        local pm = F.podium({ 1 })
        withCanvas(L, function() AS.draw(L, pm, { time = 1 }) end)
      end)

      it("draws no canvas after the first frame at " .. res, function()
        local L = useRes(res)
        local list = F.scenes()
        for _, sc in ipairs(list) do -- first frame of everything: canvases may be built
          local m, env = sc.build()
          withCanvas(L, function() AS.draw(L, m, env) end)
        end
        local made = 0
        for _, sc in ipairs(list) do
          local m, env = sc.build()
          local _, _, n = instrument(L, function() withCanvas(L, function() AS.draw(L, m, env) end) end)
          -- withCanvas itself makes one canvas for the target: that is the test's, not the screens'
          made = made + (n - 1)
        end
        expect.eq(made, 0)
      end)

      it("keeps every text inside the canvas at " .. res, function()
        local L = useRes(res)
        for _, sc in ipairs(F.scenes()) do
          if not sc.name:find("^transition_") then
            local m, env = sc.build()
            local texts = instrument(L, function() withCanvas(L, function() AS.draw(L, m, env) end) end)
            for _, t in ipairs(texts) do
              local what = sc.name .. " '" .. t.text .. "'"
              expect.truthy(t.x >= -0.5, what .. " starts left of the canvas (" .. t.x .. ")")
              expect.truthy(t.x + t.w <= L.w + 0.5, what .. " ends right of the canvas (" .. (t.x + t.w) .. " > " .. L.w .. ")")
              expect.truthy(t.y >= -0.5, what .. " starts above the canvas")
              expect.truthy(t.y + t.h <= L.h + 0.5, what .. " ends below the canvas (" .. (t.y + t.h) .. ")")
            end
          end
        end
      end)

      it("stays within a draw-call budget per frame at " .. res, function()
        local L = useRes(res)
        local worst, worstName = 0, ""
        for _, sc in ipairs(F.scenes()) do
          local m, env = sc.build()
          local _, calls = instrument(L, function() withCanvas(L, function() AS.draw(L, m, env) end) end)
          if os.getenv("SCREENS_CALLS") then io.write(string.format("\n%s %s %d", res, sc.name, calls)) end
          if calls > worst then worst, worstName = calls, sc.name end
        end
        expect.lt(worst, 900, "worst scene " .. worstName .. " makes " .. worst .. " draw calls")
      end)
    end

    it("long and extreme record lists, four humans and a lost pad still fit", function()
      for _, res in ipairs(RES) do
        local L = useRes(res)
        local m, env = F.scenes()[3].build() -- records
        local data = {}
        for _, kind in ipairs({ "lap", "heat" }) do
          data[kind] = {}
          for _, prof in ipairs({ "arcade", "simulation" }) do
            local list = {}
            for i = 1, 5 do list[i] = { ms = 599999 - i, colour = "yellow", players = 4, time = 1799999999 } end
            data[kind][prof] = list
          end
        end
        env.records = { top = function(kind, prof) return data[kind][prof] end }
        local texts = instrument(L, function() withCanvas(L, function() AS.draw(L, m, env) end) end)
        for _, t in ipairs(texts) do expect.truthy(t.x + t.w <= L.w and t.x >= 0, "records text '" .. t.text .. "'") end
        local pm = F.rematch({ 1, 2, 3, 4 })
        pm.menu.rematchConfirm = { [2] = 5, [3] = 0.2, [4] = 4.9 }
        local penv = F.env({ session = F.finalSession({ 1, 2, 3, 4 }, 3) })
        texts = instrument(L, function() withCanvas(L, function() AS.draw(L, pm, penv) end) end)
        for _, t in ipairs(texts) do expect.truthy(t.x + t.w <= L.w and t.x >= 0, "rematch text '" .. t.text .. "'") end
        local lost = F.attract()
        lost.state, lost.race = "race", { state = "heat", humansActive = {}, t = 3 }
        lost.overlay = { kind = "controller_lost", slots = { 1, 2, 3, 4 }, remaining = 29.9, canHandOver = true }
        texts = instrument(L, function() withCanvas(L, function() AS.draw(L, lost, F.env()) end) end)
        for _, t in ipairs(texts) do expect.truthy(t.x + t.w <= L.w and t.x >= 0, "lost text '" .. t.text .. "'") end
      end
    end)

    it("returns false for the race and the demo (the integrator draws them) and true for screens", function()
      local L = useRes("640x512")
      local results = {}
      for _, sc in ipairs(F.scenes()) do
        local m, env = sc.build()
        withCanvas(L, function() results[sc.name] = AS.draw(L, m, env) end)
      end
      expect.eq(results.demo, false)
      expect.eq(results.overlay_controller_lost, false)
      expect.eq(results.title, true)
      expect.eq(results.join_three, true)
      expect.eq(results.podium, true)
    end)

    it("a real machine driven through the whole loop draws on every frame", function()
      local L = useRes("640x512")
      local m = Machine.new({ config = Config, baseSeed = 5 })
      local session = F.finalSession({ 1, 2 }, 3)
      local script = {
        { at = 1, ev = { slot = 1, key = "a" } }, { at = 4, ev = { slot = 2, key = "a" } },
        { at = 7, ev = { slot = 1, key = "a" } }, -- host leaves JOIN
        { at = 10, ev = { slot = 1, key = "down" } }, { at = 13, ev = { slot = 1, key = "a" } }, -- MODE -> OPTIONS
        { at = 16, ev = { slot = 1, key = "up" } }, { at = 19, ev = { slot = 1, key = "a" } }, -- AUDIO page
        { at = 22, ev = { slot = 1, key = "left" } }, { at = 25, ev = { slot = 1, key = "b" } },
        { at = 28, ev = { slot = 1, key = "down" } }, { at = 31, ev = { slot = 1, key = "a" } }, -- START
      }
      local states, pages = {}, {}
      local ctxFocused = true
      for frame = 1, 520 do
        local events = {}
        for _, s in ipairs(script) do if s.at == frame then events[1] = s.ev end end
        local ctx = { focused = ctxFocused }
        if m.state == "race" then
          ctx.race = { state = frame > 120 and "final" or "heat", phase = "racing", humansActive = { true } }
        end
        if frame == 60 then ctxFocused = false end
        if frame == 64 then ctxFocused = true end
        if m.state == "podium" and m.podium.canContinue and not events[1] then events[1] = { slot = 1, key = "a" } end
        Machine.update(m, 0.25, events, ctx)
        states[m.state] = true
        if m.state == "attract" then pages[m.page] = true end
        local env = F.env({ time = frame * 0.25, anim = frame * 0.25, session = (m.state == "podium" or m.state == "rematch") and session or nil })
        withCanvas(L, function() AS.draw(L, m, env) end)
      end
      for _, s in ipairs({ "boot", "attract", "join", "mode", "options" }) do expect.truthy(states[s], "reached " .. s) end
      expect.truthy(pages.title and pages.records and pages.howto)
    end)
  end)
end
