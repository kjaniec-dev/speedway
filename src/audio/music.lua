-- Music selection logic (plan 5.3): pure Lua 5.1, no LÖVE, no randomness at all. Decides which loop or jingle should be
-- playing and emits playback / ducking commands for the mixer; it never touches a sound itself.
--
--   local music = Music.new{ manifest = <assets/audio/manifest table or nil>, crossfade = 0.4 }
--   local cmds = music:update(dt, ctx)           -- once per rendered frame
--   music:jingle("record")                       -- or ctx.jingles = { "record" }: one-shot stings from the machine
--   cues
--
-- ctx (all optional):
--   mode             "silent" | "attract" | "menu" | "race" | "result" | "podium"   (Audio ctx.mode)
--   page             attract page "title" | "demo" | "records" | "howto" (decides title or attract theme in mode
--   "attract")
--   demo             true during the demo race (always the attract theme, never race music)
--   music_in_race    true only when the owner switched race music on (default off: no music in heats)
--   paused           true while paused: nothing changes
--   events           this frame's happenings; "start", "crash", "fall", "finish", "chequered" request a duck
--   jingles          list of "result" | "podium" | "record" | "rematch" to play now
--
-- Selection: menu -> music_title; attract -> music_attract in the demo and on the records page, music_title on the
-- title and how-to pages; race -> music_race only with music_in_race; result and podium play their jingle once on
-- entering the mode (and no loop); silent -> nothing.
--
-- commands, in order, a new list per call:
--   { track = "music_title", gain = 1, loop = true, fadeIn = 0.4, loopFirst = 1, loopLast = n, rate = 22050 }   start
--   a loop
--   { track = "music_title", stop = true, fadeOut = 0.4 }                                                        stop
--   a loop
--   { track = "jingle_result", gain = 1, loop = false }                                                          one-
--   shot
--   { duck = -6, hold = 1.5, release = 0.6 }                                                                     duck
--   the music bus
local Music = {}
Music.__index = Music

Music.CROSSFADE = 0.4
Music.RACE_GAIN = 0.4 -- race music sits about 8 dB under the menu level (plan: -12 dBFS menus, -20 in heats)
Music.DUCK_DB, Music.DUCK_HOLD, Music.DUCK_RELEASE, Music.DUCK_GAP = -6, 1.5, 0.6, 0.8
Music.JINGLES = {
  result = "jingle_result", podium = "jingle_podium", record = "jingle_record", rematch = "jingle_rematch",
}
Music.JINGLE_SECONDS = { result = 3.7, podium = 9.2, record = 1.9, rematch = 3.7 } -- used when no manifest is given
local DUCK_EVENTS = { start = true, crash = true, fall = true, finish = true, chequered = true }

function Music.new(opts)
  opts = opts or {}
  local self = setmetatable({}, Music)
  self.manifest = opts.manifest
  self.crossfade = opts.crossfade or Music.CROSSFADE
  self.t = 0
  self.current = nil     -- loop track id that should be playing
  self.prevMode = nil
  self.duckCool = 0
  self.jingleEnd = {}    -- jingle name -> self.t when it ends (also the duplicate guard)
  self.pending = {}
  self.started = 0       -- counters for tests and stats
  return self
end

local function entry(self, track)
  local m = self.manifest
  return m and m.entries and m.entries[track]
end

function Music:jingleSeconds(name)
  local e = entry(self, Music.JINGLES[name])
  if e and e.frames and e.rate then return e.frames / e.rate end
  return Music.JINGLE_SECONDS[name] or 3
end

-- queue a jingle for the next update
function Music:jingle(name)
  if Music.JINGLES[name] then self.pending[#self.pending + 1] = name end
end

local function wantedLoop(ctx)
  local mode = ctx.mode or "silent"
  if mode == "menu" then return "music_title", 1 end
  if mode == "attract" then
    if ctx.demo or ctx.page == "demo" or ctx.page == "records" then return "music_attract", 1 end
    return "music_title", 1
  end
  if mode == "race" then
    if ctx.demo then return "music_attract", 1 end
    if ctx.music_in_race then return "music_race", Music.RACE_GAIN end
  end
  return nil
end

local function startLoop(self, out, track, gain)
  local cmd = { track = track, gain = gain, loop = true, fadeIn = self.crossfade }
  local e = entry(self, track)
  if e then
    cmd.rate = e.rate
    if e.loop then cmd.loopFirst, cmd.loopLast = e.loop.first, e.loop.last end
  end
  out[#out + 1] = cmd
  self.started = self.started + 1
end

-- Stop the current loop and forget it (state changes, abandon). Returns the stop commands.
function Music:stopAll()
  local out = {}
  if self.current then out[1] = { track = self.current, stop = true, fadeOut = 0.1 } end
  self.current, self.gain = nil, nil
  self.pending = {}
  return out
end

function Music:update(dt, ctx)
  ctx = ctx or {}
  dt = math.min(math.max(dt or 0, 0), 0.25)
  self.t = self.t + dt
  if self.duckCool > 0 then self.duckCool = math.max(0, self.duckCool - dt) end
  local out = {}
  if ctx.paused then return out end

  local mode = ctx.mode or "silent"

  -- loop selection with crossfade
  local want, gain = wantedLoop(ctx)
  if want ~= self.current or (want and gain ~= self.gain) then
    if want == self.current then
      -- same track, new level (race music toggled level): restart is not needed, just re-level
      out[#out + 1] = { track = want, gain = gain, loop = true, fadeIn = self.crossfade }
    else
      if self.current then out[#out + 1] = { track = self.current, stop = true, fadeOut = self.crossfade } end
      if want then startLoop(self, out, want, gain) end
    end
    self.current, self.gain = want, gain
  end

  -- jingles: mode transitions plus explicit requests
  if mode ~= self.prevMode then
    if mode == "result" then self:jingle("result") end
    if mode == "podium" then self:jingle("podium") end
    self.prevMode = mode
  end
  if ctx.jingles then
    for i = 1, #ctx.jingles do self:jingle(ctx.jingles[i]) end
  end
  local pend = self.pending
  if #pend > 0 then
    self.pending = {}
    for i = 1, #pend do
      local name = pend[i]
      if (self.jingleEnd[name] or -1) <= self.t and mode ~= "silent" then
        local len = self:jingleSeconds(name)
        self.jingleEnd[name] = self.t + len
        out[#out + 1] = { track = Music.JINGLES[name], gain = 1, loop = false }
        -- a sting laid over a running loop ducks it for its length
        if self.current and (name == "record" or name == "rematch") then
          out[#out + 1] = { duck = -8, hold = len, release = 0.4 }
        end
      end
    end
  end

  -- ducking under start / crash / finish cues while a loop is playing
  if self.current and ctx.events and self.duckCool <= 0 then
    for i = 1, math.min(#ctx.events, 8) do
      local e = ctx.events[i]
      local kind = type(e) == "table" and (e.kind or e.type or e[1]) or e
      if DUCK_EVENTS[kind] then
        out[#out + 1] = { duck = Music.DUCK_DB, hold = Music.DUCK_HOLD, release = Music.DUCK_RELEASE }
        self.duckCool = Music.DUCK_GAP
        break
      end
    end
  end
  return out
end

return Music
