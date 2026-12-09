-- Interactive-lifecycle smoke test: drives the REAL application (main.lua, Game, Devices, the
-- router, rendering) inside LÖVE, headless under Xvfb, with a scripted human on player 1's keyboard.
--
--   xvfb-run -a love . --heats=1 --smoke=single [--profile=simulation] [--behaviour=creep]
--
-- Everything goes through the production update/draw loop: love.update runs Game:update with a
-- fixed 1/60 s step (several per frame so a competition takes seconds, not minutes), love.draw
-- renders every frame, and the keyboard is the only input (love.keyboard.isDown is replaced by the
-- script's virtual keys, so the same Devices/Router code reads it as for a real player).
-- Nothing is mocked in the game itself; main.lua only calls install() when --smoke is given and
-- the build allows dev tools.
--
-- Scenarios (--smoke=NAME):
--   single  one heat: result screen, final screen (waits for the player), explicit rematch, repeated
--   heats   the whole competition (--heats=N): result -> standings -> next heat ... -> final -> rematch
-- Behaviours (--behaviour=NAME): clean (proper clutch start), creep (B let go early: a false start),
--   gas (A held all the time, also across screens: a false start in Simulation), idle,
--   carry (first heat clean; afterwards A is still held when each next heat or the rematch begins: a
--   false start in Simulation).
--
-- Exit code 0 = every check passed; 1 = a check failed or the game crashed (the Lua error is printed
-- as "SMOKE CRASH").
local Smoke = {}

local STEP = 1 / 60
local UPDATES_PER_FRAME = 8
local MAX_UPDATES_PER_PHASE = 60 * 60 * 6 -- a heat can take minutes of game time

local held = {}

local function fail(msg)
  io.stdout:write("SMOKE FAIL: " .. msg .. "\n")
  io.stdout:flush()
  error({ smoke = msg }, 0)
end

local function log(fmt, ...)
  io.stdout:write(string.format("[smoke] " .. fmt .. "\n", ...))
  io.stdout:flush()
end

function Smoke.install(game, args)
  local scenarioName = args.smoke
  local behaviour = args.behaviour or "clean"
  local rounds = tonumber(args.rounds) or 2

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
  -- LÖVE would otherwise show its blue error screen and wait forever
  love.errorhandler = function(msg)
    crash(msg, debug.traceback("", 2))
    return function() return 1 end -- the replacement main loop: quit with exit code 1
  end

  local function session() return game.session end
  local firstSession = game.session

  -- the human (player 1: Z = A throttle, X = B clutch/slide) --------------------------------
  local function drive()
    local s = session()
    local h = s.heat
    local phase = h.phase
    local z, x = false, false
    local mode = behaviour
    -- carry: the first heat is ridden properly; every later heat (next heat of the competition, or
    -- the rematch) begins with A still held down from pressing through the screens
    if mode == "carry" then mode = (s == firstSession and s.heatNo == 1) and "clean" or "gas" end
    if s.state == "heat" then
      if mode == "clean" then
        -- clutch + throttle on the grid, B let go as the tape rises
        z = true
        x = phase == "grid" or phase == "ready" or phase == "tape"
      elseif mode == "creep" then
        z = true
        x = (phase == "grid") or (phase == "ready" and h.phaseTick <= 10)
      elseif mode == "gas" then
        z = true
      end
    elseif behaviour == "gas" or behaviour == "carry" then
      z = true -- still holding the throttle on every screen
    end
    held.z, held.x = z, x
  end

  -- scenario plumbing: a coroutine that yields once per Game update ------------------------
  local function tick() coroutine.yield() end

  local function untilCond(cond, what)
    local n = 0
    while not cond() do
      drive()
      tick()
      n = n + 1
      if n > MAX_UPDATES_PER_PHASE then fail("timeout waiting for " .. what) end
    end
  end

  local function idleFor(seconds, check)
    for _ = 1, math.floor(seconds / STEP) do
      drive()
      if check then check() end
      tick()
    end
  end

  -- a fresh press (screens advance on the press edge; the key may stay down afterwards)
  local function press()
    local z = held.z
    held.z, held.x = false, false
    tick()
    tick()
    held.z = true
    tick()
    tick()
    held.z = z
  end

  local stats = { states = {}, restarts = 0, stoppedBeforeTape = 0 }
  local lastState
  local lastStart
  local function watch()
    local s = session()
    if s.state ~= lastState then
      lastState = s.state
      stats.states[#stats.states + 1] = s.state
      log("state=%s heat=%s/%s played=%d phase=%s", s.state, tostring(s.heatNo), tostring(s.comp.heats),
        s.comp.played, s.heat.phase)
    end
    if s.state == "heat" then
      local h = s.heat
      if h.startNo ~= lastStart and h.startNo > 1 then
        stats.restarts = stats.restarts + 1
        log("restart -> start %d", h.startNo)
      end
      lastStart = h.startNo
      if h.phase == "stopped" and h.raceStartTick == nil and not stats.inStop then
        stats.inStop = true
        stats.stoppedBeforeTape = stats.stoppedBeforeTape + 1
        log("stopped before the tape (%s)", tostring(h.stopReason))
      elseif h.phase ~= "stopped" then
        stats.inStop = false
      end
    else
      lastStart = nil
    end
  end

  local function playHeat()
    local s = session()
    untilCond(function()
      watch()
      return session().state ~= "heat" or session() ~= s
    end, "the heat to end")
    watch()
  end

  local function expectState(name)
    if session().state ~= name then fail("expected state " .. name .. ", got " .. session().state) end
  end

  -- keeps the application running on a screen and checks that nothing moves on by itself
  local function stayOn(stateName, seconds)
    local s = session()
    local played, heat = s.comp.played, s.heat
    idleFor(seconds, function()
      watch()
      if session() ~= s or s.state ~= stateName then fail("left the " .. stateName .. " screen by itself") end
      if s.comp.played ~= played then fail("played count changed on the " .. stateName .. " screen") end
      if s.heat ~= heat then fail("a new heat was built on the " .. stateName .. " screen") end
    end)
  end

  local function competition(expectHeats)
    local s = session()
    local profile = s.profileId
    log("competition: %d heats, profile=%s, behaviour=%s", s.comp.heats, profile, behaviour)
    if expectHeats and s.comp.heats ~= expectHeats then fail("expected " .. expectHeats .. " heats") end
    for n = 1, s.comp.heats do
      if s.state ~= "heat" then fail("heat " .. n .. " did not start (state " .. s.state .. ")") end
      if s.heatNo ~= n then fail("expected heat " .. n .. ", got " .. tostring(s.heatNo)) end
      playHeat()
      expectState("result")
      if s.comp.played ~= n then fail("played " .. s.comp.played .. " after heat " .. n) end
      stayOn("result", 2.5) -- waits for the player
      press()
      watch()
      if n < s.comp.heats then
        expectState("standings")
        stayOn("standings", 2.5)
        press()
        watch()
      else
        expectState("final")
      end
    end
    stayOn("final", 5) -- the application keeps updating on the final table
    if s.comp.played ~= s.comp.heats then fail("competition length " .. s.comp.played) end
  end

  local scenarios = {}
  function scenarios.single()
    if session().comp.heats ~= 1 then fail("scenario 'single' needs --heats=1") end
    for round = 1, rounds do
      log("== round %d", round)
      local before = session()
      competition(1)
      if session() ~= before then fail("a new session appeared before the explicit rematch") end
      press() -- explicit rematch
      watch()
      if session() == before then fail("rematch did not start a new competition") end
      expectState("heat")
      if session().comp.played ~= 0 then fail("rematch kept old results") end
      if session().heat.phase ~= "grid" then fail("rematch heat does not begin on the grid") end
    end
    -- last rematch: ride the new heat through its start (still holding whatever the player holds)
    untilCond(function() watch() return session().heat.phase == "racing" or session().state ~= "heat" end,
      "the rematch heat to start")
    log("rematch heat is racing (phase=%s, restarts=%d)", session().heat.phase, session().heat.restarts)
  end

  function scenarios.heats()
    for round = 1, rounds do
      log("== round %d", round)
      local before = session()
      competition()
      if session() ~= before then fail("a new session appeared before the explicit rematch") end
      press()
      watch()
      if session() == before then fail("rematch did not start a new competition") end
    end
    expectState("heat")
  end

  local run = scenarios[scenarioName]
  if not run then
    io.stdout:write("unknown smoke scenario '" .. tostring(scenarioName) .. "'\n")
    love.event.quit(2)
    return
  end

  local co = coroutine.create(function()
    -- the game starts with the start screens' held keys cleared; give it a moment
    tick()
    run()
  end)

  local origUpdate = love.update
  local frames, updates = 0, 0
  local done = false
  love.update = function()
    if done then return end
    for _ = 1, UPDATES_PER_FRAME do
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
        log("OK: %s/%s behaviour=%s, %d updates, states: %s, restarts=%d, stops before the tape=%d",
          scenarioName, session().profileId, behaviour, updates, table.concat(stats.states, ">"),
          stats.restarts, stats.stoppedBeforeTape)
        io.stdout:write("SMOKE OK\n")
        io.stdout:flush()
        love.event.quit(0)
        return
      end
      origUpdate(STEP)
      updates = updates + 1
    end
    frames = frames + 1
  end
end

return Smoke
