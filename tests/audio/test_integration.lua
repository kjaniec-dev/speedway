-- The audio layer against a REAL Session: it must not influence the simulation in any way (no shared RNG, no writes),
-- and it must follow the real heat through its phases.
local H = require("tests.audio.helpers")
local Scenario = require("tools.audio.scenario")
local serialize = require("src.core.serialize")
local Wav = require("tools.audio.lib.wav")
local Null = require("src.audio.backend_null")
local Audio = require("src.audio")
local A = require("tools.audio.analysis")

local FILES = { "backend_love", "backend_null", "catalog", "cues", "engine_model", "engine_voice", "init", "loader", "mix",
  "observe", "prng", "voices" }

local function slurp(path)
  local f = io.open(path, "rb")
  if not f and love and love.filesystem then return love.filesystem.read(path) end
  if not f then return nil end
  local s = f:read("*a")
  f:close()
  return s
end

-- Everything of the running heat that the simulation owns and that a faulty observer could disturb.
local function simHash(session)
  local h = session.heat
  local riders = {}
  for i, r in ipairs(h.world.riders) do riders[i] = { bike = r.bike, fall = r.fall, out = r.out, dist = r.dist } end
  return serialize.hash(serialize.dump({
    tick = h.world.tick, worldRng = h.world.rng.state, heatRng = h.rng.state, phase = h.phase, flag = h.flag,
    tape = h.tape, riders = riders, heatRiders = h.riders, decisions = h.decisions, delay = h.delayTicks,
    restarts = h.restarts, startNo = h.startNo,
  }))
end

local function runHeat(seed, seconds, withAudio)
  local sc = Scenario.new("heat", seed)
  local audio, backend
  if withAudio then audio, backend = H.newAudio() end
  local hashes = {}
  for frame = 1, math.floor(seconds * 60) do
    local evs = {}
    for _ = 1, 2 do
      local e = sc:step()
      if e then for _, x in ipairs(e) do evs[#evs + 1] = x end end
    end
    if audio then
      audio:update(1 / 60, { mode = "race", session = sc.session, events = evs, humans = sc.humans })
      backend.advance(1 / 60)
    end
    if frame % 60 == 0 then hashes[#hashes + 1] = simHash(sc.session) end
  end
  return hashes, audio, backend, sc
end

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("audio and the simulation", function()
    it("src/audio uses neither math.random nor the simulation's rng module", function()
      local checked = 0
      for _, name in ipairs(FILES) do
        local src = slurp("src/audio/" .. name .. ".lua")
        expect.truthy(src, "cannot read src/audio/" .. name .. ".lua")
        checked = checked + 1
        local code = src:gsub("%-%-[^\n]*", "") -- comments may mention them
        expect.truthy(not code:find("math%.random"), name .. " uses math.random")
        expect.truthy(not code:find("core%.rng"), name .. " requires the simulation rng")
        expect.truthy(not code:find("love%.math"), name .. " uses love.math")
        expect.truthy(not code:find("os%.time") and not code:find("os%.clock"), name .. " reads the wall clock")
      end
      expect.eq(checked, #FILES)
    end)

    it("the audio layer never requires simulation modules that could mutate (only the read-only surface sampler)", function()
      for _, name in ipairs(FILES) do
        local src = slurp("src/audio/" .. name .. ".lua")
        for mod in src:gmatch('require%("src%.([%w_.]+)"%)') do
          local ok = mod:find("^audio") or mod == "sim.surface"
          expect.truthy(ok, name .. " requires src." .. mod)
        end
      end
    end)

    it("a full heat has the identical state hash with and without Audio attached", function()
      local plain = runHeat(3, 12, false)
      local heard, audio, backend = runHeat(3, 12, true)
      expect.eq(#plain, #heard)
      expect.gt(#plain, 10)
      for i = 1, #plain do expect.eq(plain[i], heard[i], "second " .. i) end
      expect.gt(backend.playing(), 0, "the audio really ran")
      expect.eq(audio:stats().frameErrors, 0)
    end)

    it("the same holds in a solo scripted run with a human, a crash and a restart", function()
      local function run(withAudio)
        local sc = Scenario.new("solo", 3)
        local audio, backend
        if withAudio then audio, backend = H.newAudio() end
        local hs = {}
        for frame = 1, 60 * 24 do
          local evs = {}
          for _ = 1, 2 do
            local e = sc:step()
            if e then for _, x in ipairs(e) do evs[#evs + 1] = x end end
          end
          if audio then
            audio:update(1 / 60, { mode = "race", session = sc.session, events = evs, humans = sc.humans, silentSlots = sc.silentSlots })
            backend.advance(1 / 60)
          end
          if frame % 60 == 0 then hs[#hs + 1] = simHash(sc.session) end
        end
        return hs
      end
      local a, b = run(false), run(true)
      for i = 1, #a do expect.eq(a[i], b[i], "second " .. i) end
    end)

    it("audio:update is read-only: the session is bit-identical before and after, even for repeated updates", function()
      local sc = Scenario.new("heat", 4)
      for _ = 1, 600 do sc:step() end
      local audio, backend = H.newAudio()
      local before = simHash(sc.session)
      for _ = 1, 120 do
        local ev = { { type = "contact", a = 1, b = 2, closing = 5, x = 0 } }
        audio:update(1 / 60, { mode = "race", session = sc.session, events = ev, humans = { [1] = true } })
        backend.advance(1 / 60)
      end
      expect.eq(simHash(sc.session), before)
    end)

    it("two Audio instances with the same seed and inputs make the identical sound (deterministic, own generator)", function()
      local function trace()
        local audio, backend = H.newAudio{ seed = 21, record = true }
        local sc = Scenario.new("heat", 6)
        for _ = 1, 60 * 7 do
          local evs = {}
          for _ = 1, 2 do
            local e = sc:step()
            if e then for _, x in ipairs(e) do evs[#evs + 1] = x end end
          end
          audio:update(1 / 60, { mode = "race", session = sc.session, events = evs, humans = {} })
          backend.advance(1 / 60)
        end
        local parts = {}
        for _, e in ipairs(backend.log) do
          parts[#parts + 1] = string.format("%.4f %s %s %.4f %.4f", e.t, e.op, e.path, e.vol or 0, e.pitch or 0)
        end
        return serialize.hash(table.concat(parts, "\n")), #backend.log
      end
      local h1, n1 = trace()
      local h2, n2 = trace()
      expect.eq(h1, h2)
      expect.eq(n1, n2)
      expect.gt(n1, 20)
    end)

    it("level budget: four engines at full tilt peak below -9 dBFS at volume 10 (real samples through the real mixer)", function()
      local manifest = H.fullManifest()
      local cache = {}
      local backend = Null.new{ manifest = manifest, data = function(path)
        local f = io.open(path, "rb")
        if not f then return nil end
        f:close()
        if not cache[path] then local x, r = Wav.read(path); cache[path] = { x, r } end
        return cache[path][1], cache[path][2]
      end }
      local audio = Audio.new{ backend = backend, manifest = manifest, config = { max_sources = 32 }, seed = 3,
        settings = { master = 10, engines = 10, effects = 10, crowd = 10, music = 10 } }
      local worst, loudest = -99, -99
      for _, case in ipairs({ { "ready", true, 0, 1, 1 }, { "racing", false, 14.5, 1, 0 } }) do
        local s = H.session()
        s.heat.phase = case[1]
        for i = 1, 4 do
          local b = H.bike(s, i)
          b.clutch, b.speed, b.throttle, b.revs = case[2], case[3] + (case[2] and 0 or i * 0.3), case[4], case[5]
        end
        local samples = {}
        for f = 1, 150 do
          H.tick(s, 1 / 60)
          audio:update(1 / 60, { mode = "race", session = s, events = {}, humans = {} })
          local c = backend.render(1 / 60)
          if f > 60 then for i = 1, #c do samples[#samples + 1] = c[i] end end
        end
        local pk, rms = A.peakRms(samples)
        worst = math.max(worst, A.db(pk))
        loudest = math.max(loudest, A.db(rms))
        audio:stopAll()
      end
      expect.truthy(worst <= -9, "engine bus peak " .. worst .. " dBFS")
      expect.truthy(loudest > -40, "and it is not silent (rms " .. loudest .. " dBFS)")
    end)

    it("plays the start procedure from the real heat phases: lamp, tape, horn, launch barks, in that order", function()
      local sc = Scenario.new("heat", 3)
      local audio, backend = H.newAudio{ record = true }
      local firstPlay = {}
      for _ = 1, 60 * 8 do
        local evs = {}
        for _ = 1, 2 do
          local e = sc:step()
          if e then for _, x in ipairs(e) do evs[#evs + 1] = x end end
        end
        audio:update(1 / 60, { mode = "race", session = sc.session, events = evs, humans = {} })
        backend.advance(1 / 60)
      end
      for _, e in ipairs(backend.log) do
        if e.op == "play" and not firstPlay[e.path] then firstPlay[e.path] = e.t end
      end
      expect.truthy(firstPlay["assets/audio/sfx/start_lamp.wav"], "start lamp played")
      expect.truthy(firstPlay["assets/audio/sfx/start_tape_release.wav"], "tape release played")
      expect.truthy(firstPlay["assets/audio/sfx/start_horn.wav"], "start horn played")
      expect.truthy(firstPlay["assets/audio/sfx/start_lamp.wav"] < firstPlay["assets/audio/sfx/start_tape_release.wav"])
      expect.truthy(firstPlay["assets/audio/sfx/start_tape_release.wav"] <= firstPlay["assets/audio/sfx/start_horn.wav"] + 1e-6)
      local launch = false
      for path in pairs(firstPlay) do if path:find("launch_bark", 1, true) then launch = true end end
      expect.truthy(launch, "launch barks played at the clutch release")
    end)
  end)
end
