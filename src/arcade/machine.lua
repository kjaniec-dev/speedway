-- The arcade state machine (G3, plan section 3): BOOT, ATTRACT[title|demo|records|howto], JOIN, MODE, OPTIONS (with
-- the AUDIO sub-page), RACE (a wrapper around the existing Session), PODIUM, REMATCH, plus the overlays STILL THERE?,
-- controller lost, focus lost, seat idle and RECORDS NOT SAVED. Pure Lua 5.1, no LÖVE, deterministic: everything is
-- driven by dt, the navigation events of src/arcade/nav.lua and the context table; it never reads a clock. Seeds come
-- from the base seed and a session counter (Setup.seedFor).
--
--   local m = Machine.new{ config = <config/arcade.lua>, setup = <persisted setup | nil>, baseSeed = n,
--                          audio = <persisted volumes | nil> }
--   local cmds = Machine.update(m, dt, navEvents, ctx)
--
-- Commands are plain data for the integrator (docs/g3/ARCADE.md has the full list); the view model is the plain fields
-- of `m` (read only for the screens). docs/g3/CONTRACTS.md section 5 is the interface.
local Config = require("config.arcade")
local Setup = require("src.arcade.setup")
local Idle = require("src.arcade.idle")

local Machine = {}

Machine.STATES = { "boot", "attract", "join", "mode", "options", "race", "podium", "rematch" }
Machine.STATE_SET = {}
for _, s in ipairs(Machine.STATES) do Machine.STATE_SET[s] = true end

local MENU_STATE = { join = true, mode = true, options = true, rematch = true }
-- states in which a lost pad releases its seat
local SEAT_STATE = { join = true, mode = true, options = true, rematch = true, podium = true }

local AUDIO_ROWS = {
  { id = "master", label = "MASTER" }, { id = "engines", label = "ENGINES" }, { id = "effects", label = "EFFECTS" },
  { id = "crowd", label = "CROWD" }, { id = "music", label = "MUSIC" },
  { id = "muted", label = "MUTE" }, { id = "music_in_race", label = "MUSIC IN RACE" }, { id = "back", label = "BACK" },
}
Machine.AUDIO_ROWS = AUDIO_ROWS
local VOLUME_KEYS = { master = true, engines = true, effects = true, crowd = true, music = true }
local REMATCH_ROWS = 3 -- RACE AGAIN, CHANGE SETUP, LEAVE

local function copy(v) return Config.copy(v) end

-- Helpers --------------------

local function emit(cmds, c) cmds[#cmds + 1] = c end
local function cue(cmds, name) cmds[#cmds + 1] = { cmd = "cue", name = name } end

local function normaliseAudio(a)
  local out = { master = 10, engines = 9, effects = 9, crowd = 7, music = 7, muted = false, music_in_race = false }
  if type(a) == "table" then
    for k in pairs(VOLUME_KEYS) do
      local v = tonumber(a[k])
      if v then out[k] = math.max(0, math.min(10, math.floor(v + 0.5))) end
    end
    out.muted = a.muted == true
    out.music_in_race = a.music_in_race == true
  end
  return out
end

local function newSessionInfo()
  return { live = false, demo = false, counter = 0, seed = nil, handedOver = {}, ineligible = false, abandoned = false,
    noRecords = false, devUsed = false }
end

local function refreshHost(m)
  m.host = nil
  for slot = 1, 4 do
    if m.seats[slot].joined then m.host = slot break end
  end
end

local function joinedList(m)
  local out = {}
  for slot = 1, 4 do if m.seats[slot].joined then out[#out + 1] = slot end end
  return out
end

local function anyJoined(m) return m.host ~= nil end

local function setNotice(m, text)
  m.notice = { text = text, t = 0 }
end

-- Menu view-model rows ---------------------------------------------------------------------------------------------

local function buildModeRows(m)
  local rows = {}
  for i, c in ipairs(Setup.COMPETITIONS) do
    local heats = c.heats or m.setup.heats
    local secs = heats * Setup.SECONDS_PER_HEAT
    rows[i] = { id = c.id, label = c.label, heats = c.heats, seconds = secs, text = Setup.estimateText(secs) }
  end
  m.menu.modeRows = rows
end

local function buildOptRows(m)
  local s = m.setup
  local rows = {
    { id = "profile", label = "PROFILE", value = s.profile, text = s.profile:upper() },
    { id = "ai", label = "AI", value = s.difficulty, text = s.difficulty:upper() },
    { id = "tiebreak", label = "TIE-BREAK", value = s.tieBreak, text = s.tieBreak and "ON" or "OFF" },
    { id = "time", label = "TIME", value = s.look, text = s.look == "night" and "NIGHT" or "DAY" },
  }
  if s.competition == "custom" then
    rows[#rows + 1] = { id = "heats", label = "HEATS", value = s.heats, text = tostring(s.heats) }
  end
  rows[#rows + 1] = { id = "audio", label = "AUDIO", text = "" }
  rows[#rows + 1] = { id = "start", label = "START", text = "" }
  m.menu.optRows = rows
  if m.menu.optSel > #rows then m.menu.optSel = #rows end
  if m.menu.optSel < 1 then m.menu.optSel = 1 end
end

local function buildAudioRows(m)
  local rows = {}
  for i, r in ipairs(AUDIO_ROWS) do
    local v = m.audio[r.id]
    local text = ""
    if VOLUME_KEYS[r.id] then text = tostring(v)
    elseif r.id ~= "back" then text = v and "ON" or "OFF" end
    rows[i] = { id = r.id, label = r.label, value = v, text = text }
  end
  m.menu.audioRows = rows
end

-- Constructor --------------------

function Machine.new(opts)
  opts = opts or {}
  local cfg = Config.validate(opts.config or Config)
  local m = {
    cfg = cfg,
    state = "boot", t = 0,
    page = nil, pageT = 0, pageIndex = 0,
    seats = {}, host = nil,
    setup = Setup.validate(opts.setup),
    audio = normaliseAudio(opts.audio),
    menu = { modeSel = 2, optSel = 1, optRows = {}, modeRows = {}, audioSel = 1, audioOpen = false, audioRows = {},
      rematchSel = 1, rematchConfirm = nil },
    overlay = nil, notice = nil, transition = nil,
    demo = { on = false, seed = nil, look = nil, profile = nil, t = 0, racingT = 0 },
    race = { state = "heat", humansActive = {}, t = 0 },
    podium = { t = 0, canContinue = false },
    session = newSessionInfo(),
    paused = false,
    stateChanged = 0, changed = false,
    baseSeed = tonumber(opts.baseSeed) or 1, counter = 0,
    x = { -- private bookkeeping
      pending = true, demoCount = 0, lookEmitted = nil, dirty = false,
      idleT = 0, joinWin = 0, joinAuto = true,
      focusT = 0, focusWait = false, lostT = 0, lostBT = {}, lostBArmed = {}, wasLost = false, lostSlots = {},
      seatIdle = {}, quitSent = false, prevCountdown = nil, confirmT = 0,
    },
  }
  for slot = 1, 4 do
    m.seats[slot] = { joined = false, joinT = 0, idleWarn = false, lostIgnore = false }
  end
  m.menu.modeSel = Setup.competitionIndex(m.setup.competition) or 2
  buildModeRows(m)
  buildOptRows(m)
  buildAudioRows(m)
  return m
end

-- Seats, sessions, state changes -------------------------------------------------------------------------------------

local function joinSeat(m, slot, ctx, cmds)
  local s = m.seats[slot]
  s.joined, s.joinT, s.idleWarn = true, 0, false
  s.lostIgnore = ctx.lostSet[slot] == true
  refreshHost(m)
  m.x.joinWin = 0
  cue(cmds, "ui_join")
  setNotice(m, "SEAT " .. slot .. " JOINED")
end

local function leaveSeat(m, slot, cmds, text, cueName)
  local s = m.seats[slot]
  s.joined, s.joinT, s.idleWarn = false, 0, false
  if m.menu.rematchConfirm then m.menu.rematchConfirm[slot] = nil end
  refreshHost(m)
  cue(cmds, cueName or "ui_leave")
  setNotice(m, text or ("SEAT " .. slot .. " LEFT"))
end

local function flushSettings(m, cmds)
  if m.x.dirty then
    m.x.dirty = false
    emit(cmds, { cmd = "persist", what = "settings" })
  end
end

local function ensureLook(m, cmds, look)
  if m.x.lookEmitted ~= look then
    m.x.lookEmitted = look
    emit(cmds, { cmd = "look", look = look })
  end
end

local function markChanged(m)
  m.changed = true
  m.stateChanged = m.stateChanged + 1
end

local function gotoState(m, cmds, new, kind)
  flushSettings(m, cmds)
  m.state, m.t = new, 0
  markChanged(m)
  m.x.idleT, m.x.joinWin, m.x.prevCountdown = 0, 0, nil
  m.transition = { kind = kind or "wipe", t = 0, toState = new, dur = m.cfg.ui.transition }
  for slot = 1, 4 do m.seats[slot].idleWarn = false end
end

-- Ends the live session (if any) without results screens. `abandoned` marks the session as one that creates no
-- records.
local function closeSession(m, cmds, reason, abandoned)
  local ses = m.session
  if ses.live then
    if abandoned then ses.abandoned = true end
    ses.noRecords = ses.noRecords or ses.demo or ses.abandoned
    emit(cmds, { cmd = "endSession", reason = reason, noRecords = ses.noRecords, ineligible = ses.ineligible })
    ses.live = false
  end
  m.demo.on = false
  m.race = { state = "heat", humansActive = {}, t = 0 }
  m.x.focusWait = false
  m.x.lostT, m.x.lostBT, m.x.lostBArmed, m.x.wasLost, m.x.lostSlots = 0, {}, {}, false, {}
  m.menu.rematchConfirm = nil
  m.paused = false
end

local function enterAttract(m, cmds, reason, abandoned, kind)
  closeSession(m, cmds, reason, abandoned)
  for slot = 1, 4 do
    local s = m.seats[slot]
    s.joined, s.joinT, s.idleWarn, s.lostIgnore = false, 0, false, false
  end
  m.host = nil
  m.menu.audioOpen = false
  gotoState(m, cmds, "attract", kind or "fade")
  m.page, m.pageIndex, m.pageT = m.cfg.attract.pages[1], 1, 0
  emit(cmds, { cmd = "mode", mode = "attract" })
end

local function startSession(m, cmds, reason)
  local seats = joinedList(m)
  local setup = Setup.validate(m.setup)
  m.counter = m.counter + 1
  local seed = Setup.seedFor(m.baseSeed, m.counter)
  ensureLook(m, cmds, setup.look)
  flushSettings(m, cmds)
  m.session = newSessionInfo()
  m.session.live, m.session.counter, m.session.seed = true, m.counter, seed
  emit(cmds, { cmd = "newSession", setup = setup, seats = seats, seed = seed, demo = false, look = setup.look,
    profile = setup.profile, reason = reason })
  emit(cmds, { cmd = "requireRelease" })
  cue(cmds, "ui_start")
  cue(cmds, "heat_start")
  emit(cmds, { cmd = "mode", mode = "race" })
  m.race = { state = "heat", humansActive = {}, t = 0 }
  m.x.seatIdle = {}
  for _, slot in ipairs(seats) do
    m.x.seatIdle[slot] = Idle.new(m.cfg.heat.idle_handover, m.cfg.heat.idle_warn)
  end
  m.x.focusWait, m.x.lostT, m.x.lostBT, m.x.lostBArmed, m.x.wasLost, m.x.lostSlots = false, 0, {}, {}, false, {}
  m.menu.rematchConfirm = nil
  gotoState(m, cmds, "race", "wipe")
end

local function startDemo(m, cmds)
  m.x.demoCount = m.x.demoCount + 1
  local n = m.x.demoCount
  m.counter = m.counter + 1
  local seed = Setup.seedFor(m.baseSeed, m.counter)
  local look = (n % 2 == 1) and "day" or "night"
  local profile = (math.floor((n - 1) / 2) % 2 == 0) and "arcade" or "simulation"
  local setup = Setup.validate({ competition = "quick", profile = profile, difficulty = "medium", look = look })
  ensureLook(m, cmds, look)
  m.session = newSessionInfo()
  m.session.live, m.session.demo, m.session.noRecords, m.session.counter, m.session.seed =
    true, true, true, m.counter, seed
  emit(cmds, { cmd = "newSession", setup = setup, seats = {}, seed = seed, demo = true, look = look, profile = profile,
    reason = "demo" })
  m.demo = { on = true, seed = seed, look = look, profile = profile, t = 0, racingT = 0 }
  m.race = { state = "heat", humansActive = {}, t = 0 }
end

local function setPage(m, cmds, idx)
  if m.page == "demo" and m.demo.on then
    closeSession(m, cmds, "demoDone")
  end
  local pages = m.cfg.attract.pages
  m.pageIndex = (idx - 1) % #pages + 1
  m.page, m.pageT = pages[m.pageIndex], 0
  m.transition = { kind = "fade", t = 0, toState = "attract", dur = m.cfg.attract.crossfade }
  if m.page == "demo" then startDemo(m, cmds) end
end

-- A human seat gives way to the AI (idle, controller lost): never comes back during this session.
local function handOver(m, slot, reason, cmds)
  local s = m.seats[slot]
  if not s.joined then return end
  emit(cmds, { cmd = "handOver", slot = slot, reason = reason })
  s.joined, s.idleWarn = false, false
  m.session.handedOver[slot] = true
  m.session.ineligible = true
  m.x.seatIdle[slot] = nil
  refreshHost(m)
  cue(cmds, "ui_leave")
  setNotice(m, "SEAT " .. slot .. " TO AI")
end

local function abandon(m, cmds, reason)
  enterAttract(m, cmds, reason, true, "fade")
end

-- Per-frame context ---------------------------------------------------------------------------------------------------

local function normaliseCtx(ctx)
  ctx = ctx or {}
  local c = {
    active = ctx.active or {}, focused = ctx.focused ~= false, padsLost = ctx.padsLost or {},
    race = ctx.race, demoFinished = ctx.demoFinished == true, records = ctx.records,
    assetsReady = ctx.assetsReady ~= false, held = ctx.held or {}, operatorQuit = ctx.operatorQuit == true,
    devUsed = ctx.devUsed == true, handOverLost = ctx.handOverLost == true,
  }
  c.lostSet = {}
  for _, slot in ipairs(c.padsLost) do c.lostSet[slot] = true end
  return c
end

local function lostActive(m, slot, ctx)
  local s = m.seats[slot]
  return s.joined and ctx.lostSet[slot] == true and not s.lostIgnore
end

-- Menu behaviour --------------------

local function wrap(i, n, dir) return (i - 1 + dir) % n + 1 end

local function menuMove(m, cmds, field, n, dir)
  m.menu[field] = wrap(m.menu[field], n, dir)
  cue(cmds, "ui_move")
end

local function changeSetup(m, cmds, field, dir)
  m.setup = Setup.cycle(m.setup, field, dir)
  m.x.dirty = true
  buildOptRows(m)
  buildModeRows(m)
  cue(cmds, "ui_move")
end

local function changeAudio(m, cmds, row, dir)
  local id = row.id
  if VOLUME_KEYS[id] then
    local v = m.audio[id] + dir
    if v < 0 then v = 0 end
    if v > 10 then v = 10 end
    if v == m.audio[id] then return end
    m.audio[id] = v
  elseif id == "muted" or id == "music_in_race" then
    m.audio[id] = not m.audio[id]
  else
    return
  end
  m.x.dirty = true
  buildAudioRows(m)
  emit(cmds, { cmd = "setVolumes", volumes = copy(m.audio) })
  cue(cmds, "ui_move")
end

-- A on a free station while a menu is open: late join. B on a joined non-host station: that seat leaves.
local function lateJoinLeave(m, ev, ctx, cmds)
  local s = m.seats[ev.slot]
  if ev.key == "a" and not s.joined then
    joinSeat(m, ev.slot, ctx, cmds)
    return true
  end
  if ev.key == "b" and s.joined and ev.slot ~= m.host then
    leaveSeat(m, ev.slot, cmds)
    return true
  end
  return false
end

local function joinEvent(m, ev, ctx, cmds)
  local s = m.seats[ev.slot]
  if ev.key == "a" then
    if not s.joined then
      joinSeat(m, ev.slot, ctx, cmds)
    elseif ev.slot == m.host then
      cue(cmds, "ui_confirm")
      gotoState(m, cmds, "mode")
      m.menu.modeSel = Setup.competitionIndex(m.setup.competition) or 2
      buildModeRows(m)
    end
  elseif ev.key == "b" and s.joined then
    leaveSeat(m, ev.slot, cmds)
    if not anyJoined(m) then enterAttract(m, cmds, "leave", false, "fade") end
  end
end

local function modeEvent(m, ev, ctx, cmds)
  if lateJoinLeave(m, ev, ctx, cmds) then return end
  if ev.slot ~= m.host then return end
  if ev.key == "up" or ev.key == "down" then
    menuMove(m, cmds, "modeSel", #Setup.COMPETITIONS, ev.key == "up" and -1 or 1)
  elseif ev.key == "a" then
    m.setup = Setup.validate(m.setup)
    m.setup.competition = Setup.COMPETITIONS[m.menu.modeSel].id
    m.x.dirty = true
    m.menu.audioOpen = false
    buildOptRows(m)
    m.menu.optSel = #m.menu.optRows -- START is preselected
    cue(cmds, "ui_confirm")
    gotoState(m, cmds, "options")
  elseif ev.key == "b" then
    cue(cmds, "ui_back")
    gotoState(m, cmds, "join")
    m.x.joinAuto = false
  end
end

local function audioEvent(m, ev, cmds)
  local rows = m.menu.audioRows
  local row = rows[m.menu.audioSel]
  if ev.key == "up" or ev.key == "down" then
    menuMove(m, cmds, "audioSel", #rows, ev.key == "up" and -1 or 1)
  elseif ev.key == "left" or ev.key == "right" then
    changeAudio(m, cmds, row, ev.key == "left" and -1 or 1)
  elseif ev.key == "a" then
    if row.id == "back" then
      m.menu.audioOpen = false
      flushSettings(m, cmds)
      cue(cmds, "ui_back")
    elseif row.id == "muted" or row.id == "music_in_race" then
      changeAudio(m, cmds, row, 1)
    end
  elseif ev.key == "b" then
    m.menu.audioOpen = false
    flushSettings(m, cmds)
    cue(cmds, "ui_back")
  end
end

local function optionsEvent(m, ev, ctx, cmds)
  if lateJoinLeave(m, ev, ctx, cmds) then return end
  if ev.slot ~= m.host then return end
  if m.menu.audioOpen then
    audioEvent(m, ev, cmds)
    return
  end
  local rows = m.menu.optRows
  local row = rows[m.menu.optSel]
  if ev.key == "up" or ev.key == "down" then
    menuMove(m, cmds, "optSel", #rows, ev.key == "up" and -1 or 1)
  elseif ev.key == "left" or ev.key == "right" then
    local dir = ev.key == "left" and -1 or 1
    if row.id == "profile" or row.id == "ai" or row.id == "tiebreak" or row.id == "time" or row.id == "heats" then
      changeSetup(m, cmds, row.id, dir)
    end
  elseif ev.key == "a" then
    if row.id == "start" then
      startSession(m, cmds, "start")
    elseif row.id == "audio" then
      m.menu.audioOpen, m.menu.audioSel = true, 1
      buildAudioRows(m)
      cue(cmds, "ui_confirm")
    else
      changeSetup(m, cmds, row.id, 1)
    end
  elseif ev.key == "b" then
    cue(cmds, "ui_back")
    gotoState(m, cmds, "mode")
    m.menu.modeSel = Setup.competitionIndex(m.setup.competition) or 2
    buildModeRows(m)
  end
end

local function rematchEvent(m, ev, _ctx, cmds)
  local conf = m.menu.rematchConfirm
  if conf then
    -- the host already chose RACE AGAIN: the other seats confirm with A, the host can still cancel with B
    if ev.key == "a" and conf[ev.slot] then
      conf[ev.slot] = nil
      cue(cmds, "ui_confirm")
    elseif ev.key == "b" and ev.slot == m.host then
      m.menu.rematchConfirm = nil
      cue(cmds, "ui_back")
    end
    return
  end
  if ev.slot ~= m.host then return end
  if ev.key == "up" or ev.key == "down" then
    menuMove(m, cmds, "rematchSel", REMATCH_ROWS, ev.key == "up" and -1 or 1)
  elseif ev.key == "b" then
    cue(cmds, "ui_back")
    closeSession(m, cmds, "leave")
    gotoState(m, cmds, "mode")
    m.menu.modeSel = Setup.competitionIndex(m.setup.competition) or 2
    buildModeRows(m)
  elseif ev.key == "a" then
    local sel = m.menu.rematchSel
    if sel == 1 then
      cue(cmds, "ui_confirm")
      local others = {}
      for _, slot in ipairs(joinedList(m)) do
        if slot ~= m.host then others[slot] = m.cfg.rematch.confirm end
      end
      if next(others) then
        m.menu.rematchConfirm = others
        m.x.confirmT = 0
      else
        startSession(m, cmds, "rematch")
      end
    elseif sel == 2 then
      cue(cmds, "ui_confirm")
      closeSession(m, cmds, "leave")
      gotoState(m, cmds, "mode")
      m.menu.modeSel = Setup.competitionIndex(m.setup.competition) or 2
      buildModeRows(m)
    else
      cue(cmds, "ui_back")
      enterAttract(m, cmds, "leave", false, "fade")
    end
  end
end

-- Race wrapper --------------------

local function humanSeats(m)
  local out = {}
  for slot = 1, 4 do if m.seats[slot].joined then out[#out + 1] = slot end end
  return out
end

local function requestAdvance(m, cmds)
  emit(cmds, { cmd = "advance" })
  m.race.awaiting, m.race.awaitT = true, 0
  markChanged(m)
end

local function raceEvent(m, ev, ctx, cmds)
  local rs = m.race.state
  if rs == "heat" then
    -- only the focus recovery listens (a fresh press of a human seat once the window is back)
    if m.x.focusWait and ctx.focused and m.seats[ev.slot].joined then
      m.x.focusWait, m.x.focusT = false, 0
      local phase = ctx.race and ctx.race.phase
      if phase == "grid" or phase == "ready" or phase == "tape" then emit(cmds, { cmd = "requireRelease" }) end
    end
    return
  end
  if (rs == "result" or rs == "standings") and ev.key == "a" and m.seats[ev.slot].joined then
    local min = rs == "result" and m.cfg.result.min or m.cfg.standings.min
    if m.race.t >= min and not m.race.awaiting then requestAdvance(m, cmds) end
  end
end

-- Observe the screen the Session is on (heat / result / standings / final) and mirror it in the view model.
local function observeRace(m, ctx, cmds)
  local r = ctx.race
  if not r or not r.state or r.state == m.race.state then return end
  m.race.state, m.race.t, m.race.awaiting, m.race.awaitT = r.state, 0, nil, 0
  if r.state ~= "final" then markChanged(m) end -- the podium is entered by gotoState, which counts itself
  if r.state == "final" then
    m.podium = { t = 0, canContinue = false }
    cue(cmds, "podium")
    emit(cmds, { cmd = "mode", mode = "podium" })
    gotoState(m, cmds, "podium", "wipe")
  elseif r.state == "result" then
    cue(cmds, "result")
    emit(cmds, { cmd = "mode", mode = "result" })
  elseif r.state == "standings" then
    cue(cmds, "standings")
    emit(cmds, { cmd = "mode", mode = "result" })
  elseif r.state == "heat" then
    cue(cmds, "heat_start")
    emit(cmds, { cmd = "mode", mode = "race" })
  end
end

local function prestart(phase) return phase == "grid" or phase == "ready" or phase == "tape" end

local function lostSeatsNow(m, ctx)
  local out = {}
  for slot = 1, 4 do
    if lostActive(m, slot, ctx) then out[#out + 1] = slot end
  end
  return out
end

-- The heat: controller lost, seat idle policy. dtEff is 0 while the window has no focus.
local function heatTick(m, dt, ctx, cmds)
  local r = ctx.race or {}
  local cfg = m.cfg
  local lost = lostSeatsNow(m, ctx)
  m.x.lostSlots = lost
  local pausedByFocus = (not ctx.focused) or m.x.focusWait
  if #lost > 0 then
    m.x.wasLost = true
    if not pausedByFocus then
      m.x.lostT = m.x.lostT + dt
      -- another seat holds B for lost.b_hold seconds (a fresh hold: B must have been released since the pause began)
      for slot = 1, 4 do
        local s = m.seats[slot]
        if s.joined and not lostActive(m, slot, ctx) then
          local held = ctx.held[slot] and ctx.held[slot].b
          if not held then
            m.x.lostBArmed[slot], m.x.lostBT[slot] = true, 0
          elseif m.x.lostBArmed[slot] then
            m.x.lostBT[slot] = (m.x.lostBT[slot] or 0) + dt
          end
        end
      end
      local byB = false
      for _, t in pairs(m.x.lostBT) do if t >= cfg.lost.b_hold then byB = true end end
      if byB or ctx.handOverLost or m.x.lostT >= cfg.lost.handover then
        for _, slot in ipairs(lost) do
          handOver(m, slot, "lost", cmds)
        end
        m.x.lostT, m.x.lostBT, m.x.lostBArmed, m.x.lostSlots, m.x.wasLost = 0, {}, {}, {}, false
        if not anyJoined(m) then
          abandon(m, cmds, "abandon")
          return
        end
        if prestart(r.phase) then emit(cmds, { cmd = "requireRelease" }) end
      end
    end
  else
    if m.x.wasLost then
      -- replugged: resume by itself (no keyboard, no press needed)
      m.x.wasLost, m.x.lostT, m.x.lostBT, m.x.lostBArmed = false, 0, {}, {}
      if prestart(r.phase) then emit(cmds, { cmd = "requireRelease" }) end
    end
  end
  m.paused = pausedByFocus or (#m.x.lostSlots > 0 and m.x.wasLost)
  if m.paused then return end
  -- seat idle: continuous neutral controls while racing (a held throttle is activity)
  local humansActive = r.humansActive or ctx.active
  m.race.humansActive = {}
  for slot = 1, 4 do
    local s = m.seats[slot]
    local idle = m.x.seatIdle[slot]
    if s.joined and idle then
      local active = humansActive[slot] == true
      m.race.humansActive[slot] = active
      idle:tick(dt, active, r.phase == "racing")
      if idle:expired() then
        handOver(m, slot, "idle", cmds)
      elseif idle:warning() then
        s.idleWarn = idle:remaining()
      else
        s.idleWarn = false
      end
    end
  end
  if not anyJoined(m) then abandon(m, cmds, "abandon") end
end

local function raceTick(m, dt, dtEff, ctx, cmds)
  m.race.t = m.race.t + dtEff
  local rs = m.race.state
  if rs ~= "heat" then m.paused = false end
  if m.race.awaiting then
    m.race.awaitT = (m.race.awaitT or 0) + dtEff
    if m.race.awaitT > 1.5 then m.race.awaiting = nil end -- the integrator never answered: allow another try
  end
  if rs == "heat" then
    heatTick(m, dt, ctx, cmds)
  elseif (rs == "result" or rs == "standings") and not m.race.awaiting then
    local auto = rs == "result" and m.cfg.result.auto or m.cfg.standings.auto
    if m.race.t >= auto then requestAdvance(m, cmds) end
  end
end

-- Menu idle (STILL THERE?) --------------------

local function idleLimit(m)
  if m.state == "rematch" then return m.cfg.rematch.idle end
  return m.cfg.menu.idle
end

local function menuIdleTick(m, dtEff, active, cmds)
  if active then m.x.idleT = 0 else m.x.idleT = m.x.idleT + dtEff end
  local limit = idleLimit(m)
  if m.x.idleT >= limit then
    enterAttract(m, cmds, "idle", false, "fade")
    return
  end
  local remaining = limit - m.x.idleT
  local warn = math.min(m.cfg.menu.warn, limit / 2)
  if remaining <= warn then
    local whole = math.ceil(remaining)
    if m.x.prevCountdown == nil then cue(cmds, "ui_warn") end
    if m.x.prevCountdown ~= whole then
      if m.x.prevCountdown ~= nil then cue(cmds, "ui_tick") end
      m.x.prevCountdown = whole
    end
  else
    m.x.prevCountdown = nil
  end
end

-- Update --------------------

local function attractEvent(m, ev, ctx, cmds)
  -- only a fresh A interrupts (direction and B never do: drift, vibration)
  if ev.key ~= "a" then return end
  closeSession(m, cmds, "leave")
  m.menu.audioOpen = false
  gotoState(m, cmds, "join", "wipe")
  m.x.joinAuto = true
  joinSeat(m, ev.slot, ctx, cmds)
  emit(cmds, { cmd = "mode", mode = "menu" })
end

local function podiumEvent(m, ev, _ctx, cmds)
  if ev.key == "a" and m.seats[ev.slot].joined and m.podium.canContinue then
    m.menu.rematchSel, m.menu.rematchConfirm = 1, nil
    cue(cmds, "rematch")
    gotoState(m, cmds, "rematch")
  end
end

local function dispatchEvent(m, ev, ctx, cmds)
  local st = m.state
  if st == "attract" then attractEvent(m, ev, ctx, cmds)
  elseif st == "join" then joinEvent(m, ev, ctx, cmds)
  elseif st == "mode" then modeEvent(m, ev, ctx, cmds)
  elseif st == "options" then optionsEvent(m, ev, ctx, cmds)
  elseif st == "race" then raceEvent(m, ev, ctx, cmds)
  elseif st == "podium" then podiumEvent(m, ev, ctx, cmds)
  elseif st == "rematch" then rematchEvent(m, ev, ctx, cmds)
  end -- boot: every event is illegal and ignored
end

local KEYSET = { up = true, down = true, left = true, right = true, a = true, b = true }

local function orderedEvents(events)
  local by = { {}, {}, {}, {} }
  for _, ev in ipairs(events or {}) do
    if type(ev) == "table" and by[ev.slot] and KEYSET[ev.key] then
      local list = by[ev.slot]
      list[#list + 1] = ev
    end
  end
  local out = {}
  for slot = 1, 4 do
    for _, ev in ipairs(by[slot]) do out[#out + 1] = ev end
  end
  return out
end

local function tickState(m, dt, dtEff, ctx, cmds, activity)
  local st = m.state
  m.t = m.t + dtEff
  if st == "boot" then
    if (m.t >= m.cfg.boot.min and ctx.assetsReady) or m.t >= m.cfg.boot.max then
      enterAttract(m, cmds, "boot", false, "fade")
    end
  elseif st == "attract" then
    m.pageT = m.pageT + dtEff
    local a = m.cfg.attract
    local page = m.page
    if page == "demo" then
      m.demo.t = m.demo.t + dtEff
      if ctx.race and ctx.race.phase == "racing" then m.demo.racingT = m.demo.racingT + dtEff end
      if m.demo.racingT >= a.demo or ctx.demoFinished or m.demo.t >= a.demo_cap then
        setPage(m, cmds, m.pageIndex + 1)
      end
    elseif m.pageT >= a[page] then
      setPage(m, cmds, m.pageIndex + 1)
    end
  elseif st == "join" then
    m.x.joinWin = m.x.joinWin + dtEff
    if m.x.joinAuto and anyJoined(m) and (m.x.joinWin >= m.cfg.join.window or m.t >= m.cfg.join.max) then
      cue(cmds, "ui_confirm")
      gotoState(m, cmds, "mode")
      m.menu.modeSel = Setup.competitionIndex(m.setup.competition) or 2
      buildModeRows(m)
      return
    end
    menuIdleTick(m, dtEff, activity, cmds)
  elseif st == "mode" or st == "options" then
    menuIdleTick(m, dtEff, activity, cmds)
  elseif st == "race" then
    raceTick(m, dt, dtEff, ctx, cmds)
  elseif st == "podium" then
    m.podium.t = m.podium.t + dtEff
    m.podium.canContinue = m.podium.t >= m.cfg.podium.min
    if m.podium.t >= m.cfg.podium.auto then
      m.menu.rematchSel, m.menu.rematchConfirm = 1, nil
      cue(cmds, "rematch")
      gotoState(m, cmds, "rematch")
    end
  elseif st == "rematch" then
    local conf = m.menu.rematchConfirm
    if conf then
      m.x.confirmT = m.x.confirmT + dtEff
      local left = m.cfg.rematch.confirm - m.x.confirmT
      for slot in pairs(conf) do conf[slot] = left end
      if left <= 0 then
        for slot in pairs(conf) do leaveSeat(m, slot, cmds, "SEAT " .. slot .. " TO AI", "ui_leave") end
        m.menu.rematchConfirm = nil
        startSession(m, cmds, "rematch")
      elseif not next(conf) then
        m.menu.rematchConfirm = nil
        startSession(m, cmds, "rematch")
      end
    else
      menuIdleTick(m, dtEff, activity, cmds)
    end
  end
end

local function computeOverlay(m, ctx)
  local cfg = m.cfg
  local st = m.state
  if (not ctx.focused) or m.x.focusWait then
    return { kind = "focus", remaining = math.max(0, cfg.focus.abandon - m.x.focusT) }
  end
  if st == "race" and m.race.state == "heat" and #m.x.lostSlots > 0 and m.x.wasLost then
    local canHand = false
    for slot = 1, 4 do
      if m.seats[slot].joined and not lostActive(m, slot, ctx) then canHand = true end
    end
    local slots = {}
    for i, s in ipairs(m.x.lostSlots) do slots[i] = s end
    return { kind = "controller_lost", slots = slots, remaining = math.max(0, cfg.lost.handover - m.x.lostT),
      canHandOver = canHand }
  end
  if st == "race" and m.race.state == "heat" then
    local best
    for slot = 1, 4 do
      local w = m.seats[slot].idleWarn
      if m.seats[slot].joined and w and (not best or w < best.remaining) then
        best = { kind = "seat_idle", slot = slot, remaining = w }
      end
    end
    if best then return best end
  end
  if MENU_STATE[st] and not m.menu.rematchConfirm then
    local remaining = idleLimit(m) - m.x.idleT
    if remaining <= math.min(cfg.menu.warn, idleLimit(m) / 2) then
      return { kind = "still_there", remaining = math.max(0, remaining) }
    end
  end
  local rec = ctx.records
  local onRecords = st == "podium" or st == "rematch" or (st == "attract" and m.page == "records")
  if rec and rec.saved == false and onRecords then
    return { kind = "records_unsaved" }
  end
  return nil
end

function Machine.update(m, dt, events, ctx)
  dt = tonumber(dt) or 0
  if dt < 0 then dt = 0 end
  ctx = normaliseCtx(ctx)
  local cmds = {}
  m.changed = false
  local cfg = m.cfg
  local x = m.x

  if x.pending then
    x.pending = false
    ensureLook(m, cmds, m.setup.look)
    emit(cmds, { cmd = "mode", mode = "silent" })
  end

  -- operator quit: only when the configuration allows it, never from gameplay
  if ctx.operatorQuit and cfg.operator_quit and not x.quitSent then
    x.quitSent = true
    emit(cmds, { cmd = "quit" })
  end

  local dtEff = ctx.focused and dt or 0
  if ctx.devUsed and m.session.live then m.session.devUsed = true end

  -- UI clocks run on real time
  if m.notice then
    m.notice.t = m.notice.t + dt
    if m.notice.t >= cfg.ui.notice then m.notice = nil end
  end
  if m.transition then
    m.transition.t = m.transition.t + dt / (m.transition.dur or cfg.ui.transition)
    if m.transition.t >= 1 then m.transition = nil end
  end
  for slot = 1, 4 do
    local s = m.seats[slot]
    if s.joined then s.joinT = s.joinT + dt end
    if not ctx.lostSet[slot] then s.lostIgnore = false end
  end

  -- focus: timers freeze; a heat with humans waits for a fresh press after the window is back; 60 s then abandon
  if not ctx.focused then
    if m.state == "race" and m.race.state == "heat" and anyJoined(m) then x.focusWait = true end
    x.focusT = x.focusT + dt
    if x.focusT >= cfg.focus.abandon and m.state ~= "attract" and m.state ~= "boot" then
      abandon(m, cmds, "abandon")
    end
  elseif x.focusWait then
    x.focusT = x.focusT + dt
    if x.focusT >= cfg.focus.abandon then abandon(m, cmds, "abandon") end
  else
    x.focusT = 0
  end

  -- a lost pad in a menu releases the seat
  if not m.changed and SEAT_STATE[m.state] then
    for slot = 1, 4 do
      if lostActive(m, slot, ctx) then
        leaveSeat(m, slot, cmds, "SEAT " .. slot .. " CONTROLLER LOST", "ui_error")
      end
    end
    if not anyJoined(m) then
      enterAttract(m, cmds, "leave", false, "fade")
    elseif m.menu.rematchConfirm and m.host then
      m.menu.rematchConfirm[m.host] = nil -- a new host needs no confirmation
    end
  end

  -- what the race wrapper sees of the session (result, standings, final)
  if not m.changed and m.state == "race" then observeRace(m, ctx, cmds) end

  -- input
  local activity = false
  for slot = 1, 4 do
    if m.seats[slot].joined and ctx.active[slot] then activity = true end
  end
  local evs = orderedEvents(events)
  for _, ev in ipairs(evs) do
    if m.seats[ev.slot].joined then activity = true end
  end
  if not m.changed then
    for _, ev in ipairs(evs) do
      if m.changed then break end -- one state change per frame: the rest is dropped, never queued
      dispatchEvent(m, ev, ctx, cmds)
    end
  end

  if not m.changed then tickState(m, dt, dtEff, ctx, cmds, activity) end

  -- view-model fields that depend on the final state of the frame
  if m.state ~= "race" then m.paused = (m.state == "attract" and m.demo.on and not ctx.focused) end
  if m.state ~= "race" then m.x.lostSlots = {} end
  m.overlay = computeOverlay(m, ctx)
  return cmds
end

-- Convenience for tests and the integrator: the computed worst-case seconds from "input stops" to ATTRACT.
function Machine.bound(m)
  return Idle.bound(m.cfg)
end

Machine.humanSeats = humanSeats

return Machine
