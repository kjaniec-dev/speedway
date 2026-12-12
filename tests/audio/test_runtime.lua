-- The audio runtime against the recording null backend: voice budget, pools, stop behaviour, volumes, ducking,
-- engine voice (anchors, crossfade, seek fallback), crash / recovery / red flag, watchdog, error tolerance.
local H = require("tests.audio.helpers")
local EngineModel = require("src.audio.engine_model")
local Prng = require("src.audio.prng")

local function engineSources(backend)
  local out = {}
  for _, s in ipairs(backend.sources) do
    if s.playing and s.path:find("engine_", 1, true) then out[#out + 1] = s end
  end
  return out
end

local function racingSession(opts)
  local s = H.session(opts)
  s.heat.phase, s.heat.flag, s.heat.tape.state = "racing", "green", "up"
  for i = 1, 4 do
    local b = H.bike(s, i)
    b.clutch, b.speed, b.throttle, b.revs = false, 9 + i * 0.6, 1, 0
  end
  return s
end

local function playing(backend, pattern)
  local n = 0
  for _, s in ipairs(backend.sources) do
    if s.playing and s.path:find(pattern, 1, true) then n = n + 1 end
  end
  return n
end

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("audio runtime", function()
    it("engines of all four riders play from loaded pools; the pools never grow", function()
      local audio, backend = H.newAudio()
      local created = audio:stats().created
      expect.gt(created, 0)
      expect.eq(audio:stats().missing, 0, "every catalogue file is in the (full) manifest")
      local s = racingSession()
      H.run(audio, backend, s, 120)
      expect.gt(playing(backend, "engine_"), 3)
      expect.eq(audio:stats().created, created)
      expect.eq(backend.created, created)
      expect.eq(audio:stats().errors + audio:stats().frameErrors, 0)
    end)

    it("four riders sound different: two characters, four distinct pitches at the same speed", function()
      local audio, backend = H.newAudio()
      local s = racingSession()
      for i = 1, 4 do H.bike(s, i).speed = 11 end
      H.run(audio, backend, s, 150)
      local chars, pitches = {}, {}
      for i = 1, 4 do
        local v = audio.riders[i].voice
        chars[i] = v.character
        pitches[i] = v.lastPitch
      end
      expect.eq(chars[1], "tight")
      expect.eq(chars[2], "deep")
      expect.eq(chars[3], "tight")
      expect.eq(chars[4], "deep")
      local lo, hi = math.huge, 0
      for i = 1, 4 do
        for j = i + 1, 4 do expect.truthy(math.abs(pitches[i] / pitches[j] - 1) > 0.02, "riders " .. i .. " and " .. j) end
        lo, hi = math.min(lo, pitches[i]), math.max(hi, pitches[i])
      end
      expect.gt(hi / lo, 1.15)
    end)

    it("pitch follows speed: a faster bike plays a higher pulse rate", function()
      local audio, backend = H.newAudio()
      local s = racingSession()
      H.bike(s, 1).speed = 7
      H.run(audio, backend, s, 120)
      local slow = audio.riders[1].model.rpm
      H.bike(s, 1).speed = 14
      H.run(audio, backend, s, 120)
      expect.gt(audio.riders[1].model.rpm, slow * 1.3)
    end)

    it("the anchor does not flip-flop when the rpm hovers around a switching point", function()
      local audio, backend = H.newAudio()
      local s = racingSession()
      H.run(audio, backend, s, 60)
      local v = audio.riders[1].voice
      local before = v.switches
      -- sit on the geometric midpoint of two anchors, wobbling by +-2 % (inside the hysteresis band)
      local mid = math.sqrt(4600 * 6400) / audio.riders[1].voice.detune
      local speed0 = (mid - EngineModel.PARAMS.idle) / (EngineModel.PARAMS.limit - EngineModel.PARAMS.idle) * EngineModel.PARAMS.vRef
      for f = 1, 240 do
        H.bike(s, 1).speed = speed0 * (1 + 0.02 * math.sin(f * 0.4))
        H.run(audio, backend, s, 1)
      end
      expect.truthy(v.switches - before <= 2, "switches near the boundary: " .. (v.switches - before))
    end)

    it("a rev sweep crosses the anchors in order with bounded sources", function()
      local audio, backend = H.newAudio()
      local s = racingSession()
      s.heat.phase = "ready" -- sweep with the clutch held: the rpm covers the whole range
      local b = H.bike(s, 1)
      b.clutch, b.speed, b.revs = true, 0, 0
      local peak, last, seen = 0, nil, {}
      H.run(audio, backend, s, 60)
      for f = 1, 600 do
        b.revs = f / 600
        H.run(audio, backend, s, 1)
        local n = audio.riders[1].voice:openCount()
        if n > peak then peak = n end
        local idx = audio.riders[1].voice.curIdx
        if idx ~= last then seen[#seen + 1] = idx; last = idx end
      end
      expect.truthy(peak <= 6, "open sources of one engine: " .. peak)
      for i = 2, #seen do expect.truthy(seen[i] > seen[i - 1], "anchors rise monotonically while accelerating") end
      expect.gt(#seen, 4)
    end)

    it("anchor changes seek to the same pulse phase; without a working seek they still play", function()
      for _, works in ipairs({ true, false }) do
        local audio, backend = H.newAudio{ seekWorks = works, record = true }
        local s = racingSession()
        H.bike(s, 1).speed = 3
        H.run(audio, backend, s, 30)
        for f = 1, 400 do
          H.bike(s, 1).speed = 3 + 11 * f / 400
          H.run(audio, backend, s, 1)
        end
        local st = audio:stats()
        expect.eq(st.errors + st.frameErrors, 0, "seekWorks=" .. tostring(works))
        expect.gt(audio.riders[1].voice.switches, 2)
        expect.truthy(playing(backend, "engine_") > 0)
        if works then
          -- the loops that were started mid-sweep were started at a non-zero position (phase locked)
          local nonzero = 0
          for _, e in ipairs(backend.log) do
            if e.op == "play" and e.path:find("engine_", 1, true) and e.pos > 0.001 then nonzero = nonzero + 1 end
          end
          expect.gt(nonzero, 2)
        end
      end
    end)

    it("throttle release crossfades the ON layer to the OFF layer without silencing the engine", function()
      local audio, backend = H.newAudio()
      local s = racingSession()
      for i = 1, 4 do H.bike(s, i).speed = 13 end
      H.run(audio, backend, s, 120)
      local v = audio.riders[1].voice
      local onG, offG = v.lastGOn, v.lastGOff
      expect.gt(onG, offG * 4)
      H.bike(s, 1).throttle = 0
      H.run(audio, backend, s, 60)
      expect.gt(v.lastGOff, v.lastGOn, "overrun layer dominates after the lift")
      expect.gt(v.lastGOff, onG * 0.3, "still audible")
      expect.truthy(playing(backend, "_off") > 0)
    end)

    it("a crash silences that engine within 0.5 s and a recovery restarts it with the restart bark", function()
      local audio, backend = H.newAudio{ record = true }
      local s = racingSession()
      H.run(audio, backend, s, 120)
      expect.gt(audio.riders[2].voice:openCount(), 0)
      s.heat.world.riders[2].fall = { t = 0 }
      H.run(audio, backend, s, 30, nil, function(f)
        if f == 1 then return { { type = "fall", rider = 2, serious = true } } end
      end)
      expect.eq(audio.riders[2].voice:openCount(), 0, "no engine sound while the rider is down")
      expect.gt(audio.riders[1].voice:openCount(), 0, "the others keep running")
      expect.truthy(playing(backend, "crash_heavy") + playing(backend, "stall") >= 1 or #backend.log > 0)
      local sawBark = false
      s.heat.world.riders[2].fall = nil
      H.bike(s, 2).speed = 0
      H.run(audio, backend, s, 90, nil, function(f)
        if f == 1 then return { { type = "recover", rider = 2 } } end
      end)
      for _, e in ipairs(backend.log) do if e.op == "play" and e.path:find("restart_bark", 1, true) then sawBark = true end end
      expect.truthy(sawBark, "restart bark played")
      expect.gt(audio.riders[2].voice:openCount(), 0, "engine back after the recovery")
    end)

    it("a red flag drops every engine to idle rpm", function()
      local audio, backend = H.newAudio()
      local s = racingSession()
      for i = 1, 4 do H.bike(s, i).speed = 14 end
      H.run(audio, backend, s, 120)
      expect.gt(audio.riders[1].model.rpm, 8000)
      s.heat.phase, s.heat.flag = "stopped", "red"
      for i = 1, 4 do H.bike(s, i).speed, H.bike(s, i).throttle = 0, 0 end
      H.run(audio, backend, s, 120)
      for i = 1, 4 do expect.near(audio.riders[i].model.rpm, EngineModel.PARAMS.idle, 150) end
    end)

    it("the pre-start procedure: clutch revving moves the rpm before the race starts", function()
      local audio, backend = H.newAudio()
      local s = H.session()
      s.heat.phase = "ready"
      local b = H.bike(s, 1)
      b.clutch, b.throttle, b.revs = true, 1, 0
      H.run(audio, backend, s, 30)
      expect.near(audio.riders[1].model.rpm, EngineModel.PARAMS.idle, 400)
      for f = 1, 90 do
        b.revs = math.min(1, f / 60)
        H.run(audio, backend, s, 1)
      end
      expect.gt(audio.riders[1].model.rpm, 9500)
      expect.truthy(audio.riders[1].voice:openCount() > 0, "audible while held on the clutch")
    end)

    it("stopAll and leaving the race silence every loop; the master keeps working afterwards", function()
      local audio, backend = H.newAudio()
      local s = racingSession()
      H.run(audio, backend, s, 120)
      expect.gt(backend.playing(), 3)
      audio:stopAll()
      expect.eq(backend.playing(), 0)
      H.run(audio, backend, s, 60)
      expect.gt(backend.playing(), 3, "engines come back when the heat is still running")
      -- leaving the heat for a menu: engines fade out and give their sources back
      local menu = { state = "menu" }
      for _ = 1, 90 do
        audio:update(1 / 60, { mode = "menu", session = menu, events = {}, humans = {} })
        backend.advance(1 / 60)
      end
      expect.eq(playing(backend, "engine_"), 0)
      -- an explicit silent mode
      H.run(audio, backend, s, 30)
      audio:update(1 / 60, { mode = "silent" })
      expect.eq(backend.playing(), 0)
    end)

    it("session_end and heat_start cues reset the layer state", function()
      local audio, backend = H.newAudio()
      local s = racingSession()
      H.run(audio, backend, s, 100)
      audio:cue("heat_start")
      expect.near(audio.riders[1].model.rpm, EngineModel.PARAMS.idle, 1)
      audio:cue("session_end")
      expect.eq(backend.playing(), 0)
    end)

    it("user volumes scale the bus gains with the squared taper; mute and master reach the backend", function()
      local audio, backend = H.newAudio{ settings = { master = 10, engines = 10, effects = 10, crowd = 10, music = 10 } }
      local s = racingSession()
      H.run(audio, backend, s, 90)
      local function engineVolume()
        local best = 0
        for _, src in ipairs(engineSources(backend)) do best = math.max(best, src.volume) end
        return best
      end
      local full = engineVolume()
      expect.gt(full, 0)
      audio:setVolumes{ engines = 5 }
      H.run(audio, backend, s, 30)
      expect.near(engineVolume() / full, 0.25, 0.04)
      audio:setVolumes{ engines = 0 }
      H.run(audio, backend, s, 30)
      expect.eq(engineVolume(), 0)
      audio:setVolumes{ engines = 10, master = 5 }
      H.run(audio, backend, s, 60)
      expect.near(backend.masterVolume, 0.25, 0.01)
      audio:setVolumes{ muted = true }
      H.run(audio, backend, s, 60)
      expect.eq(backend.masterVolume, 0)
      expect.eq(audio.mix:bus("effects"), 0)
      audio:setVolumes{ muted = false, master = 10 }
      H.run(audio, backend, s, 60)
      expect.near(backend.masterVolume, 1, 0.001)
    end)

    it("settings may be a store-like object with :get", function()
      local store = { get = function(_, k) return ({ volume_master = 3, volume_engines = 10, muted = false })[k] end }
      local audio = H.newAudio{ settings = store }
      expect.near(audio.mix.vol.master, 3, 1e-9)
      expect.near(audio.mix.vol.engines, 10, 1e-9)
    end)

    it("music ducks under the loud one-shots and recovers", function()
      local audio, backend = H.newAudio()
      local s = racingSession()
      H.run(audio, backend, s, 30)
      local before = audio.mix.duckMul
      expect.eq(before, 1)
      audio:cue("crash_heavy")
      H.run(audio, backend, s, 20)
      expect.lt(audio.mix.duckMul, 0.7)
      H.run(audio, backend, s, 300)
      expect.near(audio.mix.duckMul, 1, 0.01)
    end)

    it("the window focus fades the master; a paused game fades the engines but not the interface sounds", function()
      local audio, backend = H.newAudio()
      local s = racingSession()
      H.run(audio, backend, s, 60)
      audio:focus(false)
      H.run(audio, backend, s, 40)
      expect.lt(backend.masterVolume, 0.01)
      audio:focus(true)
      H.run(audio, backend, s, 40)
      expect.gt(backend.masterVolume, 0.3)
      H.run(audio, backend, s, 1, { paused = true })
      H.run(audio, backend, s, 30, { paused = true })
      expect.eq(audio.mix:bus("engines"), 0)
      expect.gt(audio.mix:bus("effects"), 0)
    end)

    it("the watchdog restarts a loop that the platform stopped behind our back", function()
      local audio, backend = H.newAudio()
      local s = racingSession()
      H.run(audio, backend, s, 90)
      local victims = engineSources(backend)
      expect.gt(#victims, 0)
      for _, src in ipairs(victims) do src:stop() end
      expect.eq(#engineSources(backend), 0)
      H.run(audio, backend, s, 90) -- 1.5 s > watchdog period
      expect.gt(#engineSources(backend), 0)
      expect.gt(audio:stats().watchdogRestarts, 0)
    end)

    it("survives backend errors: no exception escapes, the errors are counted, sound resumes", function()
      local audio, backend = H.newAudio()
      local s = racingSession()
      H.run(audio, backend, s, 60)
      backend.failNext = 60
      for _ = 1, 30 do
        local ok = pcall(function() H.run(audio, backend, s, 1) end)
        expect.truthy(ok)
      end
      expect.gt(audio:stats().errors + audio:stats().backoffs, 0)
      backend.failNext = 0
      H.run(audio, backend, s, 300)
      expect.gt(playing(backend, "engine_"), 2, "engines back after the errors stop")
    end)

    it("garbage input never raises: nil context, missing session, unknown cues, odd dt", function()
      local audio = H.newAudio()
      audio:update(nil, nil)
      audio:update(1 / 60, {})
      audio:update(5, { mode = "race", session = {} })
      audio:update(-1, { mode = "race", session = { state = "heat", heat = {} } })
      audio:cue("no_such_cue")
      audio:cue(nil)
      audio:setVolumes(nil)
      audio:setVolumes{ master = "loud" }
      expect.eq(audio:stats().unknownCues, 2) -- "no_such_cue" and nil
    end)

    it("works without any engine assets (a missing group degrades to silence, not an error)", function()
      local Catalog = require("src.audio.catalog")
      local m = { version = 1, entries = {} }
      for _, f in ipairs(Catalog.allFiles()) do
        if f.group ~= "engine" then
          m.entries[f.id] = { file = f.group .. "/" .. f.id .. ".wav", group = f.group, rate = 22050, frames = 8000, bytes = 16044 }
        end
      end
      local audio, backend = H.newAudio{ manifest = m }
      local s = racingSession()
      H.run(audio, backend, s, 120)
      expect.eq(audio:stats().frameErrors, 0)
      expect.eq(playing(backend, "engine_"), 0)
    end)

    it("the source cap holds with a small budget; human engines outrank AI engines", function()
      local audio, backend = H.newAudio{ config = { max_sources = 6 } }
      local s = racingSession{ humans = { 3 } }
      local seen = 0
      H.run(audio, backend, s, 240, { humans = { [3] = true } }, function(f)
        if f % 10 == 0 then return { { type = "contact", a = 1, b = 2, closing = 5, x = 0 }, { type = "fall", rider = 1 } } end
      end)
      local st = audio:stats()
      expect.truthy(st.peakSources <= 6, "peak " .. st.peakSources)
      expect.truthy(backend.peakPlaying <= 6, "backend peak " .. backend.peakPlaying)
      expect.gt(st.clips, 0, "something had to be stolen or dropped")
      expect.gt(audio.riders[3].voice:openCount(), 0, "the human's engine survives")
      seen = seen + 1
      expect.eq(seen, 1)
    end)

    it("scripted full-heat run: source count bounded, no growth, no errors", function()
      local Scenario = require("tools.audio.scenario")
      local audio, backend = H.newAudio{ config = { max_sources = 32 } }
      local created = audio:stats().created
      local sc = Scenario.new("heat", 3)
      local peak = 0
      for _ = 1, 60 * 24 do
        local evs = {}
        for _ = 1, 2 do
          local e = sc:step()
          if e then for _, x in ipairs(e) do evs[#evs + 1] = x end end
        end
        audio:update(1 / 60, { mode = "race", session = sc.session, events = evs, humans = sc.humans })
        backend.advance(1 / 60)
        if backend.playing() > peak then peak = backend.playing() end
      end
      local st = audio:stats()
      expect.truthy(peak <= 32)
      expect.gt(peak, 4)
      expect.eq(st.created, created)
      expect.eq(st.errors + st.frameErrors, 0)
      expect.eq(st.unknownCues, 0)
    end)

    it("fuzz: random states, events, mode changes and backend failures keep the voice count bounded", function()
      local audio, backend = H.newAudio{ config = { max_sources = 10 } }
      local created = audio:stats().created
      local rng = Prng.new(99)
      local s = racingSession()
      local modes = { "race", "race", "race", "attract", "menu", "silent" }
      local peak = 0
      local phases = { "grid", "ready", "tape", "racing", "finishing", "stopped", "done" }
      for f = 1, 1800 do
        if f % 7 == 0 then
          for i = 1, 4 do
            local b = H.bike(s, i)
            b.speed, b.throttle, b.revs = rng:next() * 16, rng:next() < 0.7 and 1 or 0, rng:next()
            b.clutch, b.sliding, b.spin = rng:next() < 0.2, rng:next() < 0.2, rng:next() < 0.2
            b.impact, b.alphaR, b.beta = rng:next() * 6, rng:noise() * 0.6, rng:noise()
            b.onGrass = rng:next() < 0.1
            s.heat.world.riders[i].fall = rng:next() < 0.1 and { t = 0 } or nil
            s.heat.riders[i].finished = rng:next() < 0.05
          end
        end
        if f % 50 == 0 then s.heat.phase = phases[rng:int(1, #phases)] end
        if f % 61 == 0 then s.heat.flag = ({ "red", "green", "none", "yellow", "chequered" })[rng:int(1, 5)] end
        if f % 97 == 0 then backend.failNext = rng:int(0, 5) end
        local events = {}
        if rng:next() < 0.2 then events[1] = { type = "contact", a = rng:int(1, 4), b = rng:int(1, 4), closing = rng:next() * 8, x = rng:noise() * 30 } end
        if rng:next() < 0.05 then events[#events + 1] = { type = "fall", rider = rng:int(1, 4), serious = rng:next() < 0.5 } end
        if rng:next() < 0.05 then events[#events + 1] = { type = "recover", rider = rng:int(1, 4) } end
        local mode = modes[rng:int(1, #modes)]
        if f % 30 ~= 0 then mode = "race" end
        H.tick(s, 1 / 60)
        audio:update(1 / 60, { mode = mode, session = s, events = events, humans = { [rng:int(1, 4)] = true } })
        backend.advance(1 / 60)
        if backend.playing() > peak then peak = backend.playing() end
      end
      expect.truthy(peak <= 10, "backend peak " .. peak)
      expect.truthy(audio:stats().peakSources <= 10)
      expect.eq(audio:stats().created, created)
      audio:stopAll()
      expect.eq(backend.playing(), 0)
    end)
  end)
end
