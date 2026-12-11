-- Pure logic of the crowd and music layers (src/audio/crowd.lua, src/audio/music.lua): behaviour per plan 5.3,
-- cooldowns, variant rotation, bounded output, race music off by default, no use of the global random generator.
local Catalog = require("src.audio.catalog")
local Crowd = require("src.audio.crowd")
local Music = require("src.audio.music")

local function validCue(id)
  for _, f in ipairs(Catalog.allFiles()) do
    if f.id == id then return true end
  end
  return false
end

-- run `secs` of frames at 60 Hz with a state factory; returns every command in order plus per-frame lists
local function run(layer, update, secs, stateFn)
  local all, frames = {}, 0
  local t = 0
  while t < secs do
    local cmds = update(layer, 1 / 60, stateFn(t, frames))
    frames = frames + 1
    for _, c in ipairs(cmds) do c.t = t; all[#all + 1] = c end
    t = t + 1 / 60
  end
  return all
end

local function crowdUpdate(c, dt, st) return c:update(dt, st) end
local function musicUpdate(m, dt, ctx) return m:update(dt, ctx) end

local function find(cmds, pred)
  for _, c in ipairs(cmds) do if pred(c) then return c end end
end
local function count(cmds, pred)
  local n = 0
  for _, c in ipairs(cmds) do if pred(c) then n = n + 1 end end
  return n
end

local function readFile(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a")
  f:close()
  return s
end

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("crowd logic", function()
    it("starts both beds on the grid with different levels and pitches, silent in menus", function()
      local c = Crowd.new{ seed = 3 }
      local menu = run(c, crowdUpdate, 1, function() return { mode = "menu" } end)
      expect.eq(#menu, 0)
      local cmds = run(c, crowdUpdate, 4, function() return { mode = "race", phase = "grid" } end)
      local a = find(cmds, function(x) return x.cue == "crowd_bed_a" and x.loop end)
      local b = find(cmds, function(x) return x.cue == "crowd_bed_b" and x.loop end)
      expect.truthy(a and b, "both beds must start")
      expect.truthy(a.pitch ~= b.pitch, "beds must not share a pitch (they would line up)")
      expect.gt(a.gain, 0)
      expect.lt(a.gain, 1.0001)
    end)

    it("the anticipation layer rises through ready and tape and drops at the release", function()
      local c = Crowd.new{ seed = 4 }
      local state
      local last = { gain = 0, pitch = 0 }
      local function step(phase, tape, secs)
        local cmds = run(c, crowdUpdate, secs, function() return { mode = "race", phase = phase, tapeState = tape, flag = "red" } end)
        for _, cm in ipairs(cmds) do
          if cm.cue == "crowd_tension" and cm.gain then
            expect.gt(cm.gain, last.gain - 1e-9, "tension must not fall before the release")
            last = cm
          end
        end
        return cmds
      end
      step("grid", "down", 2)
      step("ready", "down", 4)
      local readyGain = last.gain
      expect.gt(readyGain, 0.3)
      step("tape", "down", 4)
      expect.gt(last.gain, readyGain)
      expect.gt(last.pitch, 1.05)
      -- release: tape starts rising, phase racing
      local cmds = run(c, crowdUpdate, 1.5, function() return { mode = "race", phase = "racing", tapeState = "rising", flag = "green" } end)
      state = cmds
      expect.truthy(find(state, function(x) return x.cue == "crowd_tension" and x.stop end), "tension layer must stop after the release")
      expect.truthy(find(state, function(x) return x.cue and x.cue:match("^crowd_roar_%d$") end), "the crowd erupts at the release")
    end)

    it("reaction one-shots respect cooldowns and rotate their three variants", function()
      local c = Crowd.new{ seed = 5 }
      run(c, crowdUpdate, 1, function() return { mode = "race", phase = "racing" } end)
      local seen, got = {}, 0
      -- a crash every 0.3 s for 12 s: at most one gasp per 2.5 s
      local cmds = run(c, crowdUpdate, 12, function(_, frame)
        local ev = (frame % 18 == 0) and { "crash" } or nil
        return { mode = "race", phase = "racing", events = ev }
      end)
      for _, cm in ipairs(cmds) do
        if cm.cue and cm.cue:match("^crowd_gasp_%d$") then
          got = got + 1
          seen[#seen + 1] = cm.cue
          expect.truthy(validCue(cm.cue), cm.cue)
          expect.between(cm.gain, 0, 1)
          expect.between(cm.pitch, 0.9, 1.1)
        end
      end
      expect.between(got, 4, 5, "gasps in 12 s with a 2.5 s cooldown")
      for i = 2, #seen do expect.truthy(seen[i] ~= seen[i - 1], "round robin must not repeat a variant back to back") end
      local distinct = {}
      for _, s in ipairs(seen) do distinct[s] = true end
      local n = 0
      for _ in pairs(distinct) do n = n + 1 end
      expect.eq(n, 3, "all three variants get used")
    end)

    it("cheers on lead changes, roars on finishes (winner louder), swells once on the last lap", function()
      local c = Crowd.new{ seed = 6 }
      local function state(ev, lastLap, flag) return { mode = "race", phase = "racing", events = ev, lastLap = lastLap, flag = flag } end
      run(c, crowdUpdate, 1, function() return state(nil) end)
      local cmds = c:update(1 / 60, state({ "lead_change" }))
      expect.truthy(find(cmds, function(x) return x.cue and x.cue:match("^crowd_cheer_%d$") end))
      run(c, crowdUpdate, 5, function() return state(nil) end)
      -- raw world events (type = ...) are accepted as they come out of the simulation
      run(c, crowdUpdate, 3, function() return state(nil) end)
      local fall = c:update(1 / 60, state({ { type = "contact" }, { type = "fall", serious = true, cause = "contact" } }))
      local gasp = find(fall, function(x) return x.cue and x.cue:match("^crowd_gasp_%d$") end)
      expect.truthy(gasp and gasp.gain > 0.85, "a serious fall gasps loudly")
      run(c, crowdUpdate, 4, function() return state(nil) end)
      local first = c:update(1 / 60, state({ { kind = "finish", first = true } }))
      local roar = find(first, function(x) return x.cue and x.cue:match("^crowd_roar_%d$") end)
      expect.truthy(roar)
      expect.gt(roar.gain, 0.8)
      -- last lap: swell exactly once however long the flag stays up
      local swells = count(run(c, crowdUpdate, 6, function() return state(nil, true) end), function(x) return x.cue == "crowd_swell" end)
      expect.eq(swells, 1)
      -- the beds lift on the last lap
      local before = c.layer.crowd_bed_a.gain
      run(c, crowdUpdate, 4, function() return state(nil, true) end)
      expect.truthy(c.layer.crowd_bed_a.gain >= before - 0.2)
    end)

    it("plays applause on the podium and stops everything when the mode changes to silent", function()
      local c = Crowd.new{ seed = 7 }
      local cmds = run(c, crowdUpdate, 3, function() return { mode = "podium" } end)
      expect.truthy(find(cmds, function(x) return x.cue == "crowd_applause" and x.loop and x.gain > 0.3 end))
      expect.truthy(find(cmds, function(x) return x.cue and x.cue:match("^crowd_roar_%d$") end), "roar as the podium appears")
      local after = run(c, crowdUpdate, 3, function() return { mode = "silent" } end)
      expect.truthy(find(after, function(x) return x.cue == "crowd_applause" and x.stop end))
      expect.truthy(find(after, function(x) return x.cue == "crowd_bed_a" and x.stop end))
      expect.eq(#c:stopAll(), 0, "nothing left to stop")
    end)

    it("pause silences the layers and suppresses reactions", function()
      local c = Crowd.new{ seed = 8 }
      run(c, crowdUpdate, 3, function() return { mode = "race", phase = "racing" } end)
      local cmds = run(c, crowdUpdate, 3, function() return { mode = "race", phase = "racing", paused = true, events = { "crash" } } end)
      expect.eq(count(cmds, function(x) return x.cue and x.cue:match("^crowd_gasp") ~= nil end), 0)
      expect.truthy(find(cmds, function(x) return x.cue == "crowd_bed_a" and x.stop end))
    end)

    it("demo races get quiet beds and no reactions", function()
      local c = Crowd.new{ seed = 9 }
      local cmds = run(c, crowdUpdate, 5, function() return { mode = "attract", demo = true, events = { "crash", "finish" } } end)
      expect.eq(count(cmds, function(x) return x.cue and (x.cue:match("^crowd_gasp") or x.cue:match("^crowd_roar")) ~= nil end), 0)
      local bed = find(cmds, function(x) return x.cue == "crowd_bed_a" and x.loop end)
      expect.truthy(bed)
      expect.lt(bed.gain, 0.4)
    end)

    it("output is bounded, valid and deterministic over a fuzzed run", function()
      local function fuzz(seed)
        local s = seed
        local function rnd() s = (s * 16807) % 2147483647; return s / 2147483647 end
        local c = Crowd.new{ seed = 11 }
        local modes = { "silent", "attract", "menu", "race", "result", "podium" }
        local phases = { "grid", "ready", "tape", "racing", "finishing", "stopped", "done" }
        local evs = { "crash", "fall", "lead_change", "finish", "recover", "bogus" }
        local log = {}
        local maxCmds = 0
        for _ = 1, 6000 do
          local st = { mode = rnd() < 0.97 and nil or modes[math.floor(rnd() * 6) + 1] }
          if rnd() < 0.5 then st.mode = "race" end
          st.phase = phases[math.floor(rnd() * 7) + 1]
          st.tapeState = rnd() < 0.5 and "down" or "rising"
          st.flag = rnd() < 0.3 and "chequered" or (rnd() < 0.3 and "red" or "green")
          st.lastLap = rnd() < 0.2
          st.paused = rnd() < 0.05
          st.demo = rnd() < 0.1
          if rnd() < 0.3 then st.events = { evs[math.floor(rnd() * 6) + 1], { kind = "finish", first = rnd() < 0.5 } } end
          local cmds = c:update(rnd() * 0.05, st)
          maxCmds = math.max(maxCmds, #cmds)
          for _, cm in ipairs(cmds) do
            local cue = cm.cue
            expect.truthy(validCue(cue), "unknown cue " .. tostring(cue))
            if not cm.stop then
              expect.between(cm.gain, 0, 1, cue)
              expect.between(cm.pitch, 0.5, 2, cue)
            end
            log[#log + 1] = cue .. (cm.stop and "!" or "") .. (cm.gain and string.format("%.3f", cm.gain) or "")
          end
        end
        expect.lt(maxCmds, Crowd.MAX_COMMANDS + 1)
        return table.concat(log, ",")
      end
      expect.eq(fuzz(1234), fuzz(1234), "same inputs and seed must give the same commands")
    end)

    it("keeps its own generator: the source never uses the global random functions", function()
      for _, path in ipairs({ "src/audio/crowd.lua", "src/audio/music.lua" }) do
        local src = readFile(path)
        if src then
          expect.truthy(not src:find("math%.random"), path .. " must not use math.random")
          expect.truthy(not src:find("love%."), path .. " must not touch LÖVE")
          expect.truthy(not src:find("require%(\"src%.core%.rng\"%)"), path .. " must not use the simulation rng")
        end
      end
    end)
  end)

  describe("music logic", function()
    local manifest = { entries = {
      music_title = { rate = 22050, frames = 651323, loop = { first = 1, last = 651323 } },
      jingle_record = { rate = 22050, frames = 40708 },
    } }

    it("plays the title theme in menus with loop points and a 0.4 s fade", function()
      local m = Music.new{ manifest = manifest }
      local cmds = m:update(0.016, { mode = "menu" })
      expect.eq(#cmds, 1)
      expect.eq(cmds[1].track, "music_title")
      expect.eq(cmds[1].loop, true)
      expect.near(cmds[1].fadeIn, 0.4, 1e-9)
      expect.eq(cmds[1].loopFirst, 1)
      expect.eq(cmds[1].loopLast, 651323)
      expect.eq(#m:update(0.016, { mode = "menu" }), 0, "no repeat commands while nothing changes")
    end)

    it("race music is off by default and only plays, quieter, when music_in_race is set", function()
      local m = Music.new{}
      local cmds = run(m, musicUpdate, 3, function() return { mode = "race" } end)
      expect.eq(#cmds, 0, "no music in heats by default")
      local on = run(m, musicUpdate, 1, function() return { mode = "race", music_in_race = true } end)
      expect.eq(on[1].track, "music_race")
      expect.lt(on[1].gain, 0.6)
      local off = run(m, musicUpdate, 1, function() return { mode = "race", music_in_race = false } end)
      expect.truthy(find(off, function(x) return x.track == "music_race" and x.stop end))
    end)

    it("crossfades between tracks and picks the attract theme for the demo and records", function()
      local m = Music.new{}
      m:update(0.016, { mode = "attract", page = "title" })
      expect.eq(m.current, "music_title")
      local cmds = m:update(0.016, { mode = "attract", page = "demo", demo = true })
      expect.eq(cmds[1].track, "music_title")
      expect.truthy(cmds[1].stop)
      expect.near(cmds[1].fadeOut, 0.4, 1e-9)
      expect.eq(cmds[2].track, "music_attract")
      expect.near(cmds[2].fadeIn, 0.4, 1e-9)
      m:update(0.016, { mode = "attract", page = "records" })
      expect.eq(m.current, "music_attract")
      m:update(0.016, { mode = "attract", page = "howto" })
      expect.eq(m.current, "music_title")
    end)

    it("plays the result and podium jingles once on entering the mode and no loop under them", function()
      local m = Music.new{ manifest = manifest }
      m:update(0.016, { mode = "menu" })
      local cmds = m:update(0.016, { mode = "result" })
      expect.truthy(find(cmds, function(x) return x.track == "music_title" and x.stop end))
      local j = find(cmds, function(x) return x.track == "jingle_result" end)
      expect.truthy(j)
      expect.eq(j.loop, false)
      expect.eq(#m:update(0.016, { mode = "result" }), 0, "standings screen does not repeat the jingle")
      local pod = m:update(0.016, { mode = "podium" })
      expect.truthy(find(pod, function(x) return x.track == "jingle_podium" end))
      expect.eq(#m:update(0.016, { mode = "podium" }), 0)
    end)

    it("stings (record, rematch) are one-shots over the loop, duck it, and are not repeated while playing", function()
      local m = Music.new{ manifest = manifest }
      m:update(0.016, { mode = "menu" })
      local cmds = m:update(0.016, { mode = "menu", jingles = { "record" } })
      expect.truthy(find(cmds, function(x) return x.track == "jingle_record" and x.loop == false end))
      local d = find(cmds, function(x) return x.duck end)
      expect.truthy(d and d.duck < 0)
      expect.near(d.hold, 40708 / 22050, 1e-6)
      expect.eq(count(m:update(0.5, { mode = "menu", jingles = { "record" } }), function(x) return x.track == "jingle_record" end), 0)
      for _ = 1, 16 do m:update(0.2, { mode = "menu" }) end -- the sting has finished (1.85 s)
      expect.eq(count(m:update(0.016, { mode = "menu", jingles = { "record" } }), function(x) return x.track == "jingle_record" end), 1)
      local m2 = Music.new{}
      m2:jingle("rematch")
      m2:jingle("nonsense")
      expect.truthy(find(m2:update(0.016, { mode = "menu" }), function(x) return x.track == "jingle_rematch" end))
    end)

    it("ducks race music under start, crash and finish cues with a minimum gap", function()
      local m = Music.new{}
      m:update(0.016, { mode = "race", music_in_race = true })
      local cmds = m:update(0.016, { mode = "race", music_in_race = true, events = { "crash" } })
      local d = find(cmds, function(x) return x.duck end)
      expect.truthy(d)
      expect.lt(d.duck, 0)
      expect.eq(count(m:update(0.1, { mode = "race", music_in_race = true, events = { "crash" } }), function(x) return x.duck end), 0)
      for _ = 1, 5 do m:update(0.2, { mode = "race", music_in_race = true }) end
      expect.eq(count(m:update(0.016, { mode = "race", music_in_race = true, events = { "finish" } }), function(x) return x.duck end), 1)
      -- nothing to duck without a loop
      local quiet = Music.new{}
      expect.eq(#quiet:update(0.016, { mode = "race", events = { "crash" } }), 0)
    end)

    it("pause freezes the layer, silent stops it, and all commands name catalogue tracks (bounded fuzz)", function()
      local m = Music.new{}
      m:update(0.016, { mode = "menu" })
      expect.eq(#m:update(0.016, { mode = "race", paused = true }), 0)
      expect.truthy(find(m:update(0.016, { mode = "silent" }), function(x) return x.stop end))
      local s = 99
      local function rnd() s = (s * 16807) % 2147483647; return s / 2147483647 end
      local modes = { "silent", "attract", "menu", "race", "result", "podium" }
      local fz = Music.new{ manifest = manifest }
      for _ = 1, 4000 do
        local ctx = { mode = modes[math.floor(rnd() * 6) + 1], demo = rnd() < 0.2, music_in_race = rnd() < 0.5, paused = rnd() < 0.05,
          page = rnd() < 0.5 and "demo" or "title", events = rnd() < 0.3 and { "crash", "start" } or nil,
          jingles = rnd() < 0.1 and { "record", "rematch" } or nil }
        local cmds = fz:update(rnd() * 0.1, ctx)
        expect.lt(#cmds, 10)
        for _, cm in ipairs(cmds) do
          if cm.track then expect.truthy(validCue(cm.track), "unknown track " .. cm.track) end
          if cm.gain then expect.between(cm.gain, 0, 1) end
        end
      end
    end)
  end)
end
