-- luacheck: globals love
-- Real-game audio capture: a tiny self-contained LÖVE game (run.sh copies the repo's src, config, tracks, tools/audio
-- and assets/audio next to this file) that drives the REAL audio layer (src/audio with the real backend_love) from a
-- real Session. OpenAL Soft's wave driver (ALSOFT_CONF, set by run.sh) records exactly what the game plays; analyse.lua
-- then measures the recording.
--
--   love <game dir> heat [seconds]     a 4-bike AI heat start with all engines
--   love <game dir> solo [seconds]     the scripted solo run (idle, revving, launch, lifts, crash, restart)
--   love <game dir> probe              capture probe: seek-before-play, pan, pitch and a real engine loop
-- Prints "[audiocap] ..." lines; the last line is "[audiocap] OK" or "[audiocap] FAIL ...".
local scenario, duration
local audio, sc, backend, manifest
local acc, elapsed, cap = 0, 0, 32
local created0, peakReal, evs = 0, 0, {}
local probe = { t = 0, fired = {} }
local lastReport = 0
local failures = {}

local function fail(msg) failures[#failures + 1] = msg; print("[audiocap] FAIL " .. msg) end

function love.load(args)
  scenario = args[1] or "heat"
  duration = tonumber(args[2])
  love.filesystem.setRequirePath("?.lua;?/init.lua;" .. love.filesystem.getRequirePath())
  backend = require("src.audio.backend_love").new(love)
  if scenario == "probe" then
    duration = 7.0
    return
  end
  manifest = love.filesystem.load("assets/audio/manifest.lua")()
  local Audio = require("src.audio")
  local Scenario = require("tools.audio.scenario")
  audio = Audio.new{ backend = backend, manifest = manifest, config = { max_sources = cap }, seed = 11,
    settings = { master = 10, engines = 10, effects = 10, crowd = 10, music = 10 } }
  sc = Scenario.new(scenario, 3)
  duration = duration or sc.seconds
  created0 = audio:stats().created
  print(string.format("[audiocap] scenario %s, %.0f s, %d sources created at load, %d files missing", scenario, duration, created0, audio:stats().missing))
end

local function tone(seconds, rate, hz, from)
  local n = math.floor(seconds * rate)
  local sd = love.sound.newSoundData(n, rate, 16, 1)
  for i = 0, n - 1 do
    local v = 0
    if i / rate >= (from or 0) then v = 0.5 * math.sin(2 * math.pi * hz * i / rate) end
    sd:setSample(i, v)
  end
  return sd
end

local function runProbe(dt)
  probe.t = probe.t + dt
  local t = probe.t
  local function slot(k) return 0.5 + 1.5 * (k - 1) end
  local function fire(k, fn)
    if t >= slot(k) and not probe.fired[k] then probe.fired[k] = true; fn() end
  end
  fire(1, function() -- seek before play on a static source whose first second is silent
    local src = love.audio.newSource(tone(2, 22050, 440, 1.0), "static")
    src:seek(1.0)
    src:play()
    probe.a = src
  end)
  fire(2, function() -- positional pan hard left (no distance attenuation)
    local src = love.audio.newSource(tone(1.2, 22050, 440), "static")
    pcall(src.setRolloff, src, 0)
    src:setPosition(-1, 0, -1)
    src:play()
    probe.b = src
  end)
  fire(3, function() -- pitch x2
    local src = love.audio.newSource(tone(1.2, 22050, 440), "static")
    src:setPitch(2)
    src:play()
    probe.c = src
  end)
  fire(4, function() -- a real engine loop through the real backend
    local src = backend.load("assets/audio/engine/engine_tight_6400_on.wav", "static")
    if not src then fail("backend_love could not load the engine loop"); return end
    src:setLooping(true)
    src:setVolume(0.7)
    src:play()
    probe.d = src
  end)
  for _, k in ipairs({ "a", "b", "c", "d" }) do
    if probe[k] and t > 0.5 + 1.5 * (({ a = 1, b = 2, c = 3, d = 4 })[k] - 1) + 1.2 then
      probe[k]:stop()
      probe[k] = nil
    end
  end
end

function love.update(dt)
  if dt > 0.1 then dt = 0.1 end
  elapsed = elapsed + dt
  if scenario == "probe" then
    runProbe(dt)
  else
    acc = acc + dt
    local steps = 0
    evs = {}
    while acc >= 1 / 120 and steps < 12 do
      local e = sc:step()
      if e then for _, x in ipairs(e) do evs[#evs + 1] = x end end
      acc = acc - 1 / 120
      steps = steps + 1
    end
    audio:update(dt, { mode = "race", session = sc.session, events = evs, humans = sc.humans, silentSlots = sc.silentSlots })
    local real = love.audio.getActiveSourceCount()
    if real > peakReal then peakReal = real end
    if elapsed - lastReport >= 2 then
      lastReport = elapsed
      local st = audio:stats()
      print(string.format("[audiocap] t=%4.1f phase=%-8s sources=%d (LÖVE reports %d) peak=%d created=%d errors=%d", elapsed,
        sc.session.heat.phase, st.sources, real, st.peakSources, st.created, st.errors + st.frameErrors))
    end
  end
  if elapsed >= duration then
    love.event.quit()
  end
end

function love.quit()
  if audio then
    local st = audio:stats()
    if st.created ~= created0 then fail(string.format("sources created during play: %d -> %d", created0, st.created)) end
    if st.errors + st.frameErrors > 0 then fail("audio errors: " .. tostring(st.lastError)) end
    if st.peakSources > cap then fail("peak sources " .. st.peakSources .. " above the cap " .. cap) end
    print(string.format("[audiocap] peak sources %d (counter) / %d (LÖVE), cap %d, created %d", st.peakSources, peakReal, cap, st.created))
  end
  if #failures == 0 then print("[audiocap] OK") end
  return false
end
