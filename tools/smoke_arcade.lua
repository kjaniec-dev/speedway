-- Arcade-loop smoke test (G3): drives the REAL application (main.lua, src/arcade/app.lua, Game, Devices, Router, Nav,
-- Machine, rendering) inside LÖVE, headless under Xvfb, with scripted stations on the keyboard bindings. Only the
-- keyboard backend (love.keyboard.isDown) is replaced; everything else is production code. Timers are scaled with
-- --arcade_scale=K (development builds only), so a full loop takes seconds.
--
--   xvfb-run -a love . --dev --arcade --arcade_scale=0.1 --smoke=loop
--
-- Scenarios (--smoke=NAME), each prints "[smoke] OK: ..." and exits 0, or "SMOKE FAIL: ..." / "SMOKE CRASH: ..." and exits 1:
--   loop      attract -> demo (no interruption by B or the stick, no records) -> A -> join -> mode -> options ->
--             1-heat race -> result -> podium -> rematch (new session) -> idle hand-over -> abandon -> attract
--   two       two seats (late join on MODE), a seat that goes idle (hand-over), the other keeps riding to the podium
--   lost      controller lost on a seat during the heat (pause, replug resumes; no keyboard needed)
--   records   a perfect "human" (the AI drives seat 1) sets a heat time and laps: persisted (run twice with
--             --smoke=records and a shared XDG_DATA_HOME: the second run must read the entries back)
--   lastlap   the human finishes LAST (held back at the start): the heat ends on its flag, the closing lap is measured after
--             the heat (src/arcade/laptail.lua), all laps are recorded, the heat is submitted exactly once
--   audiorec  one loop in real time (for recording the audio of the real game)
--   repeat    N full loops (--rounds=N, default 3) with timers at 0.05: bounded memory and counters across sessions
local SmokeArcade = {}

local STEP = 1 / 60
local UPDATES_PER_FRAME = 8
local MAX_UPDATES = 60 * 60 * 20

local held = {}

local KEYS = { -- config/bindings.lua, players 1 and 2
  { up = "up", down = "down", left = "left", right = "right", a = "z", b = "x" },
  { up = "w", down = "s", left = "a", right = "d", a = "g", b = "h" },
}

local function fail(msg)
  io.stdout:write("SMOKE FAIL: " .. msg .. "\n")
  io.stdout:flush()
  error({ smoke = msg }, 0)
end

local function log(fmt, ...)
  io.stdout:write(string.format("[smoke] t=%.1f " .. fmt .. "\n", love.timer.getTime(), ...))
  io.stdout:flush()
end

function SmokeArcade.install(app, args)
  local scenarioName = args.smoke
  local rounds = tonumber(args.rounds) or 3
  local m = app.machine
  local game = app.game

  love.keyboard.isDown = function(...)
    for i = 1, select("#", ...) do
      if held[(select(i, ...))] then return true end
    end
    return false
  end
  local function crash(msg, trace)
    io.stdout:write("SMOKE CRASH: " .. tostring(msg) .. "\n" .. tostring(trace or "") .. "\n")
    io.stdout:flush()
  end
  love.errorhandler = function(msg)
    crash(msg, debug.traceback("", 2))
    return function() return 1 end
  end

  local function tick() coroutine.yield() end
  local updates = 0

  local function key(slot, ctl) return KEYS[slot][ctl] end
  local function down(slot, ctl) held[key(slot, ctl)] = true end
  local function up(slot, ctl) held[key(slot, ctl)] = nil end
  local function releaseAll() for k in pairs(held) do held[k] = nil end end
  local function tap(slot, ctl, frames)
    down(slot, ctl)
    for _ = 1, frames or 3 do tick() end
    up(slot, ctl)
    for _ = 1, 3 do tick() end
  end

  local function session() return game.session end

  -- a human on seat 1 (and 2): clutch + throttle on the grid, throttle only once racing (the same as the G1 smoke)
  local drivers = { true, true }
  local function drive(slot)
    local s = session()
    if not (app.sessionLive and s.state == "heat" and m.state == "race") then return end
    local phase = s.heat.phase
    if drivers[slot] then
      down(slot, "a")
      if phase == "grid" or phase == "ready" or phase == "tape" then down(slot, "b") else up(slot, "b") end
    end
  end

  local function waitFor(cond, what, limit)
    local n = 0
    while not cond() do
      drive(1)
      drive(2)
      tick()
      n = n + 1
      if n > (limit or MAX_UPDATES) then
        fail(("timeout waiting for %s (state %s page %s, session %s)"):format(what, m.state, tostring(m.page),
          app.sessionLive and session().state or "none"))
      end
    end
  end

  local function expect(cond, what) if not cond then fail(what) end end
  local function inState(name) return function() return m.state == name end end

  local function untilIdle(seconds, check)
    for _ = 1, math.floor(seconds / STEP) do
      if check then check() end
      tick()
    end
  end

  local counters = { sessions = 0 }
  local lastLog
  local function note()
    local tag = m.state .. "/" .. tostring(m.page)
    if tag ~= lastLog then
      lastLog = tag
      log("state=%s page=%s session=%s", m.state, tostring(m.page), app.sessionLive and session().state or "-")
    end
  end

  local function toAttract()
    waitFor(inState("attract"), "attract")
    note()
  end

  -- attract -> join -> mode -> options -> start (host = seat 1), a quick 1-heat race
  local function startQuick(joinSeat2)
    waitFor(inState("attract"), "attract")
    tap(1, "a")
    waitFor(inState("join"), "join")
    note()
    if joinSeat2 then
      tap(2, "a")
      expect(m.seats[2].joined, "seat 2 did not join")
    end
    tap(1, "a") -- host confirms
    waitFor(inState("mode"), "mode")
    note()
    for _ = 1, 5 do -- the persisted last setup decides the preselected row
      if m.menu.modeRows[m.menu.modeSel].id == "quick" then break end
      tap(1, "up")
    end
    expect(m.menu.modeRows[m.menu.modeSel].id == "quick", "quick race not selected")
    tap(1, "a")
    waitFor(inState("options"), "options")
    note()
    expect(m.menu.optRows[m.menu.optSel].id == "start", "START not preselected")
    tap(1, "a")
    waitFor(inState("race"), "race")
    note()
    releaseAll()
  end

  local function playHeat()
    waitFor(function() return session().state ~= "heat" or m.state ~= "race" end, "the heat to end")
  end

  -- reachable-table census per root (package.loaded modules and the app object): finds what grows across sessions
  local function census()
    local seen, counts = {}, {}
    local function walk(v, root)
      if type(v) ~= "table" or seen[v] then return end
      seen[v] = true
      counts[root] = (counts[root] or 0) + 1
      for k, x in pairs(v) do
        walk(k, root)
        walk(x, root)
      end
      local mt = getmetatable(v)
      if mt then walk(mt, root) end
    end
    seen[counts] = true
    walk(app, "app")
    for name, mod in pairs(package.loaded) do
      if type(name) == "string" and (name:find("^src") or name:find("^config") or name:find("^tracks")) then
        walk(mod, "mod:" .. name)
      end
    end
    return counts
  end
  local scenarios = {}
  local mem, created = {}, nil
  local base

  function scenarios.loop()
    for round = 1, rounds do
      log("== round %d", round)
      toAttract()
      -- the demo
      waitFor(function() return m.state == "attract" and m.page == "demo" end, "the demo page")
      waitFor(function() return app.sessionLive end, "the demo session")
      expect(app.demo, "demo session not flagged")
      expect(next(session().human) and not (session().human[1] or session().human[2] or session().human[3] or session().human[4]),
        "the demo has a human rider")
      down(1, "b")
      down(1, "left")
      untilIdle(0.5)
      expect(m.state == "attract" and m.page == "demo", "B / the stick interrupted the demo")
      releaseAll()
      for _ = 1, 4 do tick() end
      startQuick(false)
      expect(not app.demo, "race flagged as demo")
      local first = session()
      expect(first.human[1] and not first.human[2], "seat 1 is not the only human")
      playHeat()
      note()
      expect(m.state == "race" and session().state == "result", "no result screen after the heat")
      for _ = 1, 20 do tick() end
      tap(1, "a")
      waitFor(inState("podium"), "podium")
      note()
      waitFor(function() return m.podium.canContinue end, "podium A allowed")
      tap(1, "a")
      waitFor(inState("rematch"), "rematch")
      note()
      tap(1, "a") -- RACE AGAIN
      waitFor(inState("race"), "rematch race")
      expect(session() ~= first and session().comp.played == 0, "rematch did not start a fresh competition")
      expect(session().heat.phase == "grid", "rematch heat does not begin on the grid")
      log("rematch seed %d (first %d)", session().heatSpec.seed, first.heatSpec.seed)
      -- abandon: neutral controls through the heat -> idle hand-over -> nobody left -> attract
      releaseAll()
      drivers[1] = false
      waitFor(inState("attract"), "abandon to attract (idle hand-over)")
      note()
      expect(not app.sessionLive, "session still live after the abandon")
      drivers[1] = true
      counters.sessions = counters.sessions + 1
      -- bounded resources across repeated sessions: Lua memory after a full collection, audio sources created
      collectgarbage()
      collectgarbage()
      local kb = collectgarbage("count")
      local st = app.audio and app.audio:stats()
      mem[round] = kb
      log("round %d resources: lua %.0f KB, audio sources created %s (peak playing %s)", round, kb,
        st and tostring(st.created) or "-", st and tostring(st.peakSources) or "-")
      if args.census then
        local c = census()
        if round == 2 then base = c
        elseif round >= 3 and base then
          for root, n in pairs(c) do
            if n > (base[root] or 0) then log("census: %s grew %d -> %d tables", root, base[root] or 0, n) end
          end
        end
      end
      if round >= 3 then
        expect(kb < mem[2] * 1.2 + 1024, ("Lua memory grows across sessions: %.0f KB -> %.0f KB"):format(mem[2], kb))
      end
      if st then
        created = created or st.created
        expect(st.created == created, "audio sources were created during play")
        expect((st.peakSources or 0) <= (app.cfg.max_sources or 32), "audio source cap exceeded")
      end
    end
  end

  function scenarios.two()
    startQuick(true)
    expect(session().human[1] and session().human[2], "two humans expected")
    -- seat 2 sits idle; seat 1 rides: seat 2 is handed to the AI, the competition continues
    drivers[2] = false
    waitFor(function() return not session().human[2] end, "seat 2 hand-over")
    note()
    expect(m.state == "race", "the machine left the race when one seat went idle")
    expect(session().human[1], "seat 1 lost its rider")
    playHeat()
    for _ = 1, 20 do tick() end
    tap(1, "a")
    waitFor(inState("podium"), "podium")
    expect(not (app.records:top("classic", "arcade", "heat", 5)[1]), "a hand-over competition created records")
  end

  function scenarios.lost()
    -- pads need a joystick object; the keyboard stands in: simulate a lost pad through the router by faking padsLost
    startQuick(false)
    local Devices = require("src.input.devices")
    local pad = { connected = true }
    function pad:isConnected() return self.connected end
    function pad:isGamepad() return true end
    function pad:isGamepadDown() return false end
    function pad:getGamepadAxis() return 0 end
    function pad:getGUID() return "smokepad" end
    Devices.joystickAdded(pad)
    for _ = 1, 10 do tick() end
    waitFor(function() return session().heat.phase == "racing" end, "racing")
    local tickBefore = session().heat.world.tick
    pad.connected = false
    Devices.joystickRemoved(pad)
    for _ = 1, 30 do tick() end
    expect(m.paused and m.overlay and m.overlay.kind == "controller_lost", "controller loss did not pause the heat")
    local t1 = session().heat.world.tick
    untilIdle(0.3)
    expect(session().heat.world.tick == t1, "the heat kept running while the controller was lost")
    expect(t1 >= tickBefore, "tick went backwards")
    pad.connected = true
    Devices.joystickAdded(pad)
    for _ = 1, 30 do tick() end
    expect(not m.paused, "replug did not resume by itself")
    note()
  end

  function scenarios.records()
    -- the AI drives seat 1 as a perfect human: a legitimate heat time and clean laps are recorded
    local Racer = require("src.ai.racer")
    local ai
    game.humanActions = function(self)
      local s = self.session
      local acts = {}
      if s.human[1] then
        ai = ai or Racer.new({ personality = "technician", difficulty = 0.9, seed = 5, base = s.rules.ai.corner,
          pace = s.rules.ai.pace.technician })
        acts[1] = Racer.act(ai, s.heat, 1)
      end
      return acts
    end
    local before = #app.records:top("classic", "arcade", "heat", 5)
    log("records before: %d heat entries", before)
    startQuick(false)
    drivers[1] = false
    down(1, "a") -- a real rider holds the throttle: not idle (the AI supplies the actual actions)
    playHeat()
    note()
    releaseAll()
    for _ = 1, 20 do tick() end
    tap(1, "a")
    waitFor(inState("podium"), "podium", 60 * 60 * 6)
    local list = app.records:top("classic", "arcade", "heat", 5)
    log("heat records now: %d (best %s ms)", #list, tostring(list[1] and list[1].ms))
    expect(#list >= 1, "no heat record after a clean AI-driven heat")
    local laps = app.records:top("classic", "arcade", "lap", 5)
    expect(#laps >= 1, "no lap record")
    local h = session().heat
    local order = h.riders[1].finishOrder
    local closing = app.obs and app.obs.closing and app.obs.closing[1]
    log("human finished %s of %d; closing lap measured after the flag: %s; lap records %d of %d laps", tostring(order),
      #h.riders, closing and "yes" or "no", #laps, h.laps)
    if before == 0 then expect(#laps == h.laps, "a clean heat must record every lap, the closing one included") end
    expect(#app.newRecords >= 1, "the app did not flag new records for the podium")
    app.settings:flush()
    app.records:flush()
    expect(not app.records:persistFailed(), "records could not be written")
    expect(love.filesystem.getInfo("records.dat", "file") ~= nil, "records.dat missing")
  end

  function scenarios.lastlap()
    -- the AI drives seat 1 as a perfect human: a legitimate heat time and clean laps are recorded
    local Racer = require("src.ai.racer")
    local ai, n = nil, 0
    game.humanActions = function(self)
      local s = self.session
      local acts = {}
      if s.human[1] then
        ai = ai or Racer.new({ personality = "technician", difficulty = 0.9, seed = 5, base = s.rules.ai.corner,
          pace = s.rules.ai.pace.technician })
        acts[1] = Racer.act(ai, s.heat, 1)
        -- a rider who stays off the throttle for the first 3 s of the race and then rides at full pace: it finishes last,
        -- so the heat ends on its own flag and its closing lap has to be measured after the heat
        local h = s.heat
        n = n + 1
        if acts[1] and h.phase == "racing" and h.world.tick - h.raceStartTick < 360 then
          acts[1] = { steer = acts[1].steer, throttle = false, slide = false }
        end
      end
      return acts
    end
    local before = #app.records:top("classic", "arcade", "heat", 5)
    log("records before: %d heat entries", before)
    startQuick(false)
    drivers[1] = false
    down(1, "a") -- a real rider holds the throttle: not idle (the AI supplies the actual actions)
    playHeat()
    note()
    releaseAll()
    for _ = 1, 20 do tick() end
    tap(1, "a")
    waitFor(inState("podium"), "podium", 60 * 60 * 6)
    local list = app.records:top("classic", "arcade", "heat", 5)
    log("heat records now: %d (best %s ms)", #list, tostring(list[1] and list[1].ms))
    expect(#list >= 1, "no heat record after a clean AI-driven heat")
    local laps = app.records:top("classic", "arcade", "lap", 5)
    expect(#laps >= 1, "no lap record")
    local h = session().heat
    local order = h.riders[1].finishOrder
    local closing = app.obs and app.obs.closing and app.obs.closing[1]
    log("human finished %s of %d; closing lap measured after the flag: %s; lap records %d of %d laps", tostring(order),
      #h.riders, closing and "yes" or "no", #laps, h.laps)
    if before == 0 then expect(#laps == h.laps, "a clean heat must record every lap, the closing one included") end
    expect(order == #h.riders, "the scripted human was meant to finish last, it finished " .. tostring(order))
    expect(closing and closing.lap == h.laps, "the last finisher's closing lap was not measured")
    expect(app.recorder.submissions == 1, "the heat was submitted " .. app.recorder.submissions .. " times")
    expect(#app.records:top("classic", "arcade", "heat", 5) == 1, "expected exactly one heat record")
    expect(#app.newRecords >= 1, "the app did not flag new records for the podium")
    app.settings:flush()
    app.records:flush()
    expect(not app.records:persistFailed(), "records could not be written")
    expect(love.filesystem.getInfo("records.dat", "file") ~= nil, "records.dat missing")
  end

  function scenarios.records_read()
    local list = app.records:top("classic", "arcade", "heat", 5)
    log("records read back after restart: %d heat entries", #list)
    expect(#list >= 1, "records did not survive the restart")
    expect(app.settings:get("setup") ~= nil, "settings did not survive the restart")
    tick()
  end

  function scenarios.repeat_loop()
    scenarios.loop()
  end

  -- real-time pass of one loop for recording the audio of the real game (tools/audio/capture/arcade.sh)
  function scenarios.audiorec()
    rounds = 1
    scenarios.loop()
  end

  local run = scenarios[scenarioName == "repeat" and "repeat_loop" or scenarioName]
  if not run then
    io.stdout:write("unknown arcade smoke scenario '" .. tostring(scenarioName) .. "'\n")
    love.event.quit(2)
    return
  end

  local co = coroutine.create(function()
    tick()
    run()
  end)

  local origUpdate = love.update
  local done = false
  local realtime = scenarioName == "audiorec" -- one update per frame with the real dt: sound runs at wall-clock speed
  love.update = function(dt)
    if done then return end
    for _ = 1, realtime and 1 or UPDATES_PER_FRAME do
      local ok, err = coroutine.resume(co)
      if not ok then
        done = true
        if type(err) == "table" and err.smoke then
          love.event.quit(1)
        else
          crash(err)
          love.event.quit(1)
        end
        return
      end
      if coroutine.status(co) == "dead" then
        done = true
        io.stdout:write(string.format("[smoke] OK: arcade/%s, %d updates, sessions %d\n", scenarioName, updates,
          counters.sessions))
        io.stdout:write("SMOKE OK\n")
        io.stdout:flush()
        love.event.quit(0)
        return
      end
      origUpdate(realtime and math.min(dt or STEP, 0.05) or STEP)
      updates = updates + 1
    end
  end
end

return SmokeArcade
