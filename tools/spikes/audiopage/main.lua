-- luacheck: globals love, ignore 212
-- S0 audio / persistence spike for the G3 milestone. Self-contained LÖVE game (no repo code).
-- A scripted timeline exercises what the G3 audio design needs (static looping sources up to 32 playing,
-- per-frame setPitch/setVolume/setPosition, clone, seek/tell, isPlaying, pause/resume, play right after load,
-- suspended context before a gesture) and prints "[spike] ..." lines that tools/web/audio-spike.js aligns with an
-- AudioContext tap. It also runs the persistence probe (love.filesystem write / read back).
-- Any key counts as the "gesture" (logged). The timeline is the same on every platform.
local A = love.audio
local TL = love.timer

local T = 0
local frames, hbN, hbSum, hbMax, over25, over50 = 0, 0, 0, 0, 0, 0
local audSum, audMax, audN = 0, 0, 0
local base = {}
local pool = {}          -- {src, loop}
local gesture = false
local phaseName = "boot"
local pi, pt = 0, 0
local phases
local P = {}             -- per phase scratch
local nextHb = 2
local DANGER -- set from --danger=... in love.load
local QUIT -- --quit: leave the program when the timeline ends (desktop capture runs)

local function log(fmt, ...)
  print(("[spike] T=%.2f "):format(T) .. fmt:format(...))
end

local function safe(name, f, ...)
  local ok, a = pcall(f, ...)
  if not ok then log("API_ERROR %s: %s", name, tostring(a)); return false end
  return true
end

local function playingCount()
  local n = 0
  for _, p in ipairs(pool) do if p.src:isPlaying() then n = n + 1 end end
  return n
end

local cloneMs, cloneN = 0, 0
local function addClone(loopName)
  local c0 = TL.getTime()
  local src = base[loopName]:clone()
  cloneMs = cloneMs + (TL.getTime() - c0) * 1000; cloneN = cloneN + 1
  src:setLooping(true)
  local p = { src = src, loop = loopName }
  pool[#pool + 1] = p
  return p
end

local function stopAll()
  for _, p in ipairs(pool) do p.src:stop() end
end

-- ---------------------------------------------------------------- persistence probe
local function persistProbe()
  local name = "persist.txt"
  local info = love.filesystem.getInfo(name)
  log("PERSIST save_dir=%s identity=%s existed=%s", love.filesystem.getSaveDirectory(),
    love.filesystem.getIdentity(), tostring(info ~= nil))
  if info then
    local data, err = love.filesystem.read(name)
    log("PERSIST read ok=%s bytes=%s err=%s head=%s", tostring(data ~= nil), data and #data or "nil", tostring(err),
      data and (data:sub(1, 30):gsub("\n", "|")) or "nil")
  end
  local payload = ("speedway-persist-%d\n"):format(os.time()) .. ("x"):rep(2048)
  local t0 = TL.getTime()
  local ok, err = love.filesystem.write(name, payload)
  local ms = (TL.getTime() - t0) * 1000
  log("PERSIST write ok=%s bytes=%d ms=%.3f err=%s", tostring(ok), #payload, ms, tostring(err))
  t0 = TL.getTime()
  for i = 1, 100 do love.filesystem.write("persist_many.txt", ("r"):rep(1024) .. i) end
  log("PERSIST write100x1KB ms_total=%.3f", (TL.getTime() - t0) * 1000)
  local rb = love.filesystem.read(name)
  log("PERSIST immediate_readback ok=%s", tostring(rb == payload))
end

-- ---------------------------------------------------------------- phases
-- each: { name, duration (s), enter(), update(dt, tp) }
local function modulate(n, t)
  -- per-frame setPitch / setVolume / setPosition on the first n pool sources
  for i = 1, math.min(n, #pool) do
    local p = pool[i]
    p.src:setPitch(1.0 + 0.2 * math.sin(t * 2.0 + i))
    p.src:setVolume(0.35 + 0.25 * math.sin(t * 1.3 + i * 0.7))
    p.src:setPosition(math.sin(t * 0.8 + i), 0, -1)
  end
end

local function once(tp, key, f)
  P.l = P.l or {}
  local sec = math.floor(tp)
  if P.l[key] ~= sec then P.l[key] = sec; f() end
end

local function logTell(tag)
  local p = pool[1]
  if p then
    log("TELL %s src1 tell=%.4f isPlaying=%s", tag, p.src:tell(), tostring(p.src:isPlaying()))
  end
end


-- seek/tell probe. Four variants per round: seek-before-play and play-then-seek, each on a clone of the PLAYING source
-- and on a fresh clone of the never-played base source.
local function seekGroup(tag)
  local modes = { "before/clone-of-playing", "before/clone-of-base", "after/clone-of-playing", "after/clone-of-base",
    "before/clone-of-playing", "before/clone-of-base", "after/clone-of-playing", "after/clone-of-base" }
  return {
    { tag .. "_probe", 8, function()
        P.a = base.loop1:clone(); P.a:setLooping(true); P.a:play()
        P.n = 0; P.samples = {}; P.nextTest = 0.5
        log("%s duration=%.4f active=%d", tag, P.a:getDuration(), A.getActiveSourceCount())
      end,
      function(dt, tp)
        P.samples[#P.samples + 1] = P.a:tell()
        if tp >= P.nextTest and P.n < #modes then
          P.n = P.n + 1; P.nextTest = tp + 0.8
          local mode = modes[P.n]
          local before = P.a:tell()
          local b = (mode:find("clone%-of%-playing") and P.a or base.loop1):clone(); b:setLooping(true)
          if mode:find("^before") then b:seek(before); b:play() else b:play(); b:seek(before) end
          log("SEEK %s %s asked=%.4f immediately a=%.4f b=%.4f", tag, mode, before, P.a:tell(), b:tell())
          P.pending = { b = b, mode = mode, due = tp + 0.1 }
        end
        if P.pending and tp >= P.pending.due then
          local ta, tb = P.a:tell(), P.pending.b:tell()
          local d = (ta - tb + 0.4) % 0.8 - 0.4
          log("SEEK %s %s +100ms a=%.4f b=%.4f phase_diff_ms=%.1f", tag, P.pending.mode, ta, tb, d * 1000)
          P.pending.b:stop(); P.pending = nil
        end
      end },
    { tag .. "_stats", 1, function()
        local distinct, last, minstep, maxjump = 0, nil, 1, 0
        for _, v in ipairs(P.samples or {}) do
          if last and v ~= last then
            distinct = distinct + 1
            local d = math.abs(v - last)
            if d < 0.4 then if d < minstep then minstep = d end; if d > maxjump then maxjump = d end end
          end
          last = v
        end
        log("TELL granularity: %d frames, %d value changes, min step %.4f s, max step %.4f s",
          #(P.samples or {}), distinct, minstep, maxjump)
        P.a:stop()
      end, function() end },
  }
end

phases = {
  { "load_play", 8, function()
      log("first source isPlaying right after play (called in love.load)=%s", tostring(pool[1].src:isPlaying()))
    end,
    function(dt, tp)
      modulate(1, T)
      once(tp, "t", function() logTell("before_gesture") end)
    end },
  { "gesture_mark", 5, function() log("GESTURE_MARK harness gesture now") end,
    function(dt, tp)
      modulate(1, T)
      once(tp, "t", function() logTell("around_gesture") end)
    end },
  { "four_loops", 6, function()
      for i = 2, 4 do local p = addClone("loop" .. i); p.src:play() end
    end,
    function(dt, tp)
      modulate(4, T)
      once(tp, "t", function() log("playing=%d of %d", playingCount(), #pool); logTell("four_loops") end)
    end },
  { "ramp24", 9, function() P.next = 0 end,
    function(dt, tp)
      if tp >= P.next and #pool < 24 then
        local p = addClone("loop" .. ((#pool % 4) + 1)); p.src:play()
        P.next = tp + 0.4
      end
      modulate(8, T)
      once(tp, "t", function() log("n_sources=%d isPlaying=%d active=%d", #pool, playingCount(), A.getActiveSourceCount()) end)
    end },
  { "ramp32", 9, function() P.next = 0 end,
    function(dt, tp)
      if tp >= P.next and #pool < 32 then
        local p = addClone("loop" .. ((#pool % 4) + 1)); p.src:play()
        P.next = tp + 0.4
      end
      modulate(8, T)
      once(tp, "t", function() log("n_sources=%d isPlaying=%d active=%d", #pool, playingCount(), A.getActiveSourceCount()) end)
    end },
  { "ramp64", 12, function() P.next = 0; P.fail = 0; log("clone cost so far: %d clones, avg %.3f ms", cloneN, cloneMs / math.max(1, cloneN)) end,
    function(dt, tp)
      if tp >= P.next and #pool < 72 then
        local p = addClone("loop" .. ((#pool % 4) + 1)); p.src:setVolume(0.04)
        local ok = p.src:play()
        if not ok then P.fail = P.fail + 1 end
        P.next = tp + 0.15
      end
      once(tp, "t", function()
        log("n_sources=%d isPlaying=%d active=%d play()_returned_false=%d", #pool, playingCount(), A.getActiveSourceCount(), P.fail)
      end)
    end },
  { "stop_all", 2, function()
      stopAll(); log("stopped all; isPlaying=%d active=%d", playingCount(), A.getActiveSourceCount())
    end, function() end },
  { "sine_steady", 4, function()
      P.s = base.sine:clone(); P.s:setLooping(true); P.s:setVolume(1); P.s:setPitch(1); P.s:play()
      pool[#pool + 1] = { src = P.s, loop = "sine" }
    end, function() end },
  { "sine_pitch", 4, function() end,
    function(dt, tp) P.s:setPitch(1.0 + 0.15 * math.sin(tp * 3)) end },
  { "sine_volume", 4, function() end,
    function(dt, tp) P.s:setPitch(1); P.s:setVolume(0.5 + 0.5 * math.sin(tp * 4)) end },
  { "sine_stop", 1, function() P.s:stop() end, function() end },

  { "pan_left", 2, function()
      P.p = base.loop2:clone(); P.p:setLooping(true); P.p:setVolume(1); P.p:setPitch(1)
      log("setPosition on mono source ok=%s", tostring(safe("setPosition", P.p.setPosition, P.p, -1, 0, -1)))
      P.p:play()
    end, function() end },
  { "pan_center", 2, function() P.p:setPosition(0, 0, -1) end, function() end },
  { "pan_right", 2, function() P.p:setPosition(1, 0, -1) end, function() end },
  { "pan_hard_right", 2, function() P.p:setPosition(0.05, 0, 0) end, function() end }, -- z = 0: any x is +-90 degrees
  { "pan_wide_left", 2, function() P.p:setPosition(-1, 0, -0.3) end, function() end },
  { "pan_sweep", 3, function() end,
    function(dt, tp) P.p:setPosition(-2 + 4 * (tp / 3), 0, -1) end },
  { "pan_stop", 1, function() P.p:stop() end, function() end },

  { "xfade", 14, function()
      P.a = base.sine:clone(); P.a:setLooping(true); P.a:setVolume(1); P.a:play()
      P.round = 0; P.state = "idle"; P.next = 1
    end,
    function(dt, tp)
      -- six same-phase crossfades a -> b (1 s each); the amplitude of the sum stays constant when b is in phase.
      -- rounds 1-3 seek before play(), rounds 4-6 play() then seek.
      if P.state == "idle" and tp >= P.next and P.round < 6 then
        P.round = P.round + 1
        P.b = P.a:clone(); P.b:setLooping(true); P.b:setVolume(0)
        local ph = P.a:tell()
        if P.round <= 3 then P.b:seek(ph); P.b:play() else P.b:play(); P.b:seek(ph) end
        P.xs = tp; P.state = "fade"
        log("PHASE_MARK xfade_start round=%d order=%s a=%.4f b=%.4f", P.round, P.round <= 3 and "seek-then-play" or "play-then-seek", ph, P.b:tell())
      elseif P.state == "fade" then
        local x = math.min(1, (tp - P.xs) / 1.0)
        P.a:setVolume(1 - x); P.b:setVolume(x)
        if x >= 1 then
          P.a:stop(); P.a = P.b; P.b = nil; P.state = "idle"; P.next = tp + 0.5
          log("PHASE_MARK xfade_end round=%d", P.round)
        end
      end
    end },
  { "xfade_stop", 1, function() if P.a then P.a:stop() end; if P.b then P.b:stop() end end, function() end },

  { "pause_resume", 6, function()
      P.a = base.loop1:clone(); P.a:setLooping(true); P.a:play()
      P.c = base.loop3:clone(); P.c:setLooping(true); P.c:play()
      P.step = 0
    end,
    function(dt, tp)
      local function st() return ("a(playing=%s tell=%.3f) c(playing=%s tell=%.3f)"):format(
        tostring(P.a:isPlaying()), P.a:tell(), tostring(P.c:isPlaying()), P.c:tell()) end
      if P.step == 0 and tp > 1 then P.step = 1; log("PAUSE before %s", st()); P.a:pause()
      elseif P.step == 1 and tp > 1.3 then P.step = 2; log("PAUSE after Source:pause %s", st())
      elseif P.step == 2 and tp > 2.5 then P.step = 3; log("PAUSE 1.2 s later %s", st()); P.a:play()
      elseif P.step == 3 and tp > 2.8 then P.step = 4; log("RESUME after Source:play %s", st()); A.pause()
      elseif P.step == 4 and tp > 3.2 then P.step = 5; log("love.audio.pause() %s", st()); A.play(P.a, P.c)
      elseif P.step == 5 and tp > 3.6 then P.step = 6; log("love.audio.play(a, c) %s", st())
      end
    end },
  { "pause_stop", 1, function() P.a:stop(); P.c:stop() end, function() end },

  { "oneshots_music", 9, function()
      base.music:setLooping(true); base.music:setVolume(0.6); base.music:play()
      P.shots = {}
      for i = 1, 8 do P.shots[i] = base.shot:clone() end
      P.i = 0; P.next = 0; P.watch = {}
      log("music isPlaying=%s duration=%.2f", tostring(base.music:isPlaying()), base.music:getDuration())
    end,
    function(dt, tp)
      if tp >= P.next and tp < 6 then
        P.i = P.i % 8 + 1; P.shots[P.i]:stop(); P.shots[P.i]:play()
        P.watch[#P.watch + 1] = { src = P.shots[P.i], t = tp, i = P.i }
        P.next = tp + 0.25
      end
      for _, w in ipairs(P.watch) do
        local age = tp - w.t
        if not w.mid and age > 0.15 then
          w.mid = true
          if w.i == 1 or w.i == 5 then log("ONESHOT i=%d isPlaying at +0.15 s = %s (expected true)", w.i, tostring(w.src:isPlaying())) end
        end
        if not w.done and age > 0.6 then
          w.done = true
          if w.i == 1 or w.i == 5 then log("ONESHOT i=%d isPlaying at +0.6 s = %s (expected false)", w.i, tostring(w.src:isPlaying())) end
        end
      end
    end },
  { "ogg_music", 5, function()
      P.ogg = base.ogg
      if P.ogg then
        P.ogg:setLooping(true); P.ogg:setVolume(0.6); P.ogg:play()
        log("OGG playing=%s duration=%.2f", tostring(P.ogg:isPlaying()), P.ogg:getDuration())
      else
        log("OGG not loaded")
      end
    end,
    function(dt, tp)
      if P.ogg and tp > 4 and P.ogg:isPlaying() then P.ogg:stop(); log("OGG stopped") end
    end },
  { "bulk_pause", 4, function()
      for i = 1, 3 do local p = addClone("loop" .. i); p.src:setVolume(0.3); p.src:play() end
      P.step = 0
    end,
    function(dt, tp)
      if P.step == 0 and tp > 1 then
        P.step = 1
        log("BULK before love.audio.pause(): playing=%d active=%d", playingCount(), A.getActiveSourceCount())
        local ok, r = pcall(A.pause)
        log("BULK love.audio.pause() ok=%s returned=%s", tostring(ok), type(r) == "table" and ("table#" .. #r) or tostring(r))
      elseif P.step == 1 and tp > 2 then
        P.step = 2
        log("BULK after love.audio.pause(): playing=%d active=%d tell(last)=%.3f", playingCount(), A.getActiveSourceCount(), pool[#pool].src:tell())
      end
    end },
  { "bulk_individual", 3, function()
      P.step = 0
      -- recover: stop the individually owned sources one by one
      for _, p in ipairs(pool) do p.src:stop() end
      log("BULK Source:stop() on each: playing=%d active=%d", playingCount(), A.getActiveSourceCount())
    end, function() end },
  { "danger", 6, function()
      if not DANGER then log("DANGER skipped (run with --danger=playlist|playtable|pauselist|stoplist|pauseall|stopall)"); return end
      local a1, c1 = base.loop1:clone(), base.loop3:clone()
      a1:setLooping(true); c1:setLooping(true)
      P.pair = { a1, c1 }
      if DANGER == "playlist" or DANGER == "playtable" then
        log("DANGER %s: love.audio.play on two STOPPED sources", DANGER)
        if DANGER == "playlist" then A.play(a1, c1) else A.play({ a1, c1 }) end
      else
        a1:play(); c1:play()
        log("DANGER %s: two sources playing, calling it now", DANGER)
        if DANGER == "pauselist" then A.pause(a1, c1)
        elseif DANGER == "stoplist" then A.stop(a1, c1)
        elseif DANGER == "stopall" then A.stop()
        elseif DANGER == "pauseall" then A.pause() end
      end
      log("DANGER %s returned: a isPlaying=%s c isPlaying=%s", DANGER, tostring(a1:isPlaying()), tostring(c1:isPlaying()))
    end,
    function(dt, tp)
      once(tp, "t", function()
        if P.pair then
          log("DANGER alive: a isPlaying=%s tell=%.3f c isPlaying=%s tell=%.3f active=%d", tostring(P.pair[1]:isPlaying()),
            P.pair[1]:tell(), tostring(P.pair[2]:isPlaying()), P.pair[2]:tell(), A.getActiveSourceCount())
        end
      end)
    end },
  { "end", 1e9, function()
      local t0 = TL.getTime()
      base.music:stop()
      local t1 = TL.getTime()
      stopAll()
      local t2 = TL.getTime()
      log("END timing: music:stop() %.1f ms, Source:stop() on %d already-stopped pool sources %.1f ms", (t1 - t0) * 1000, #pool, (t2 - t1) * 1000)
      log("SUMMARY frames=%d active=%d", frames, A.getActiveSourceCount())
      log("DONE")
    end, function(_, tp) if QUIT and tp > 1.5 then love.event.quit() end end },
}

do -- insert the seek groups (early: right after four_loops; late: after the pan tests)
  local function indexOf(name) for i, ph in ipairs(phases) do if ph[1] == name then return i end end end
  local late = seekGroup("seekL")
  local i = indexOf("xfade")
  for k = #late, 1, -1 do table.insert(phases, i, late[k]) end
  local early = seekGroup("seekE")
  i = indexOf("ramp24")
  for k = #early, 1, -1 do table.insert(phases, i, early[k]) end
end

local function prefix(name) return name:match("^(%w+)_") or name end
local function enter(i)
  local prev = phases[pi]
  pi = i; pt = 0
  phaseName = phases[i][1]
  -- scratch state P survives between phases that share a name prefix (sine_*, pan_*, ramp*, ...)
  if not (prev and prefix(prev[1]) == prefix(phaseName)) then P = {} else P.l = nil end
  log("PHASE %s start", phaseName)
  phases[i][3]()
end

function love.load(arg)
  local skip = {}
  for _, a in ipairs(arg or {}) do
    if a == "--quit" then QUIT = true end
    local k, v = a:match("^%-%-(%w+)=(.*)$")
    if k == "danger" then DANGER = v end
    if k == "skip" then for n in v:gmatch("[^,]+") do skip[n] = true end end
  end
  local keep = {}
  for _, ph in ipairs(phases) do
    if DANGER then
      if ph[1] == "load_play" then ph[2] = 4 end
      if ph[1] == "gesture_mark" then ph[2] = 3 end
      if ph[1] == "load_play" or ph[1] == "gesture_mark" or ph[1] == "danger" or ph[1] == "end" then keep[#keep + 1] = ph end
    elseif not skip[ph[1]] then
      keep[#keep + 1] = ph
    end
  end
  phases = keep
  persistProbe()
  log("args: %s danger=%s", table.concat(arg or {}, " "), tostring(DANGER))
  local t0 = TL.getTime()
  local names = { "loop1", "loop2", "loop3", "loop4", "sine", "shot" }
  for _, n in ipairs(names) do
    local ok, e = pcall(A.newSource, n .. ".wav", "static")
    if ok then base[n] = e else log("LOAD_FAIL %s %s", n, tostring(e)) end
  end
  log("LOAD static x%d ms=%.1f", #names, (TL.getTime() - t0) * 1000)
  t0 = TL.getTime()
  base.music = A.newSource("music.wav", "static")
  log("LOAD music static (30 s) ms=%.1f", (TL.getTime() - t0) * 1000)
  if love.filesystem.getInfo("music.ogg") then
    t0 = TL.getTime()
    local ok, e = pcall(A.newSource, "music.ogg", "static")
    log("LOAD music.ogg static (decode 30 s Vorbis) ok=%s ms=%.1f %s", tostring(ok), (TL.getTime() - t0) * 1000, ok and "" or tostring(e))
    if ok then base.ogg = e end
    t0 = TL.getTime()
    local ok2, e2 = pcall(A.newSource, "music.ogg", "stream")
    log("LOAD music.ogg stream ok=%s ms=%.1f %s", tostring(ok2), (TL.getTime() - t0) * 1000, ok2 and "" or tostring(e2))
    if ok2 then base.oggStream = e2 end
  else
    log("no music.ogg in the game folder")
  end
  A.setDistanceModel("none")
  log("love %s", table.concat({ love.getVersion() }, "."))
  local p = addClone("loop1") -- play right after load
  p.src:play()
  enter(1)
end

function love.keypressed(key)
  gesture = true
  log("KEYPRESSED %s", key)
end

function love.mousepressed() gesture = true; log("MOUSEPRESSED") end
function love.focus(f) log("FOCUS %s", tostring(f)) end
function love.visible(v) log("VISIBLE %s", tostring(v)) end

function love.update(dt)
  T = T + dt
  frames = frames + 1
  hbN = hbN + 1; hbSum = hbSum + dt
  if dt > hbMax then hbMax = dt end
  if dt > 0.025 then over25 = over25 + 1 end
  if dt > 0.050 then over50 = over50 + 1 end
  pt = pt + dt
  local t0 = TL.getTime()
  if pt >= phases[pi][2] and phases[pi + 1] then enter(pi + 1) end
  local ok, err = pcall(phases[pi][4], dt, pt)
  if not ok then log("UPDATE_ERROR %s: %s", phaseName, tostring(err)) end
  local ms = (TL.getTime() - t0) * 1000
  audSum = audSum + ms; audN = audN + 1
  if ms > audMax then audMax = ms end
  if T >= nextHb then
    nextHb = nextHb + 2
    log("hb phase=%s fps=%d avgdt=%.1fms maxdt=%.1fms n>25ms=%d n>50ms=%d audio_update_ms avg=%.3f max=%.3f pool=%d playing=%d active=%d",
      phaseName, TL.getFPS(), hbSum / math.max(1, hbN) * 1000, hbMax * 1000, over25, over50,
      audSum / math.max(1, audN), audMax, #pool, playingCount(), A.getActiveSourceCount())
    hbN, hbSum, hbMax, over25, over50, audSum, audMax, audN = 0, 0, 0, 0, 0, 0, 0, 0
  end
end

function love.draw()
  love.graphics.print(("audio spike  T=%.1f  phase=%s  pool=%d  gesture=%s  fps=%d"):format(
    T, phaseName, #pool, tostring(gesture), TL.getFPS()), 10, 10)
end
