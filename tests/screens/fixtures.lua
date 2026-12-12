-- Fake and real machine states for every arcade screen (shared by tests/screens and tools/shots_arcade). Not a
-- test module. The machine is the REAL src/arcade/machine.lua driven with navigation events wherever that is
-- easy; the few things the machine only produces after long timers (overlays, records lists, the finished
-- session) are set up here directly on the plain view-model fields.
local Machine = require("src.arcade.machine")
local Config = require("config.arcade")
local Session = require("src.app.session")

local F = {}

local function step(m, dt, events, ctx)
  return Machine.update(m, dt, events or {}, ctx or {})
end

local function press(m, slot, key, ctx)
  step(m, 0.05, { { slot = slot, key = key } }, ctx)
  step(m, 0.05, {}, ctx)
end

-- Real machine, booted into the attract title.
function F.attract()
  local m = Machine.new({ config = Config, baseSeed = 7 })
  step(m, 1.0)
  return m
end

-- Machine in JOIN with the given stations joined (first one = host).
function F.join(slots)
  local m = F.attract()
  for _, s in ipairs(slots) do press(m, s, "a") end
  return m
end

function F.mode(slots, sel)
  local m = F.join(slots or { 1 })
  press(m, m.host, "a") -- A on the host leaves JOIN
  while sel and m.menu.modeSel ~= sel do press(m, m.host, "down") end
  return m
end

function F.options(slots, rows)
  local m = F.mode(slots, 2)
  press(m, m.host, "a")
  for _ = 1, (rows or 0) do press(m, m.host, "up") end
  return m
end

function F.audio(slots)
  local m = F.options(slots, 1) -- one up from START is AUDIO
  press(m, m.host, "a")
  return m
end

-- Records as the integrator hands them over: env.records.top(kind, profile) -> list of { ms, colour, players, time }.
local COLOURS = { "red", "blue", "white", "yellow" }
local T0 = 1796000000 -- an end-of-2026 date

local function table5(n, base, step_, profileShift)
  local list = {}
  for i = 1, n do
    list[i] = { ms = base + (i - 1) * step_ + profileShift, colour = COLOURS[(i * 3 + profileShift) % 4 + 1],
      players = (i * 2) % 4 + 1, time = T0 - i * 86400 * 3 }
  end
  return list
end

function F.records(full)
  local data = {
    lap = { arcade = table5(full and 5 or 3, 15380, 410, 0), simulation = table5(full and 5 or 2, 16720, 530, 20) },
    heat = { arcade = table5(full and 5 or 3, 62350, 1220, 0), simulation = table5(full and 5 or 0, 68410, 1670, 20) },
  }
  return { top = function(kind, profile) return data[kind] and data[kind][profile] or {} end }
end

function F.emptyRecords()
  return { top = function() return {} end }
end

-- A real all-AI-plus-humans session driven to its final (cached: about 1.5 s).
local cache = {}
function F.finalSession(humans, heats)
  local key = table.concat(humans, ",") .. ":" .. tostring(heats)
  if cache[key] then return cache[key] end
  local s = Session.new({ profile = "arcade", heats = heats or 3, seed = 7, humans = humans })
  while s.state ~= "final" do
    if s.state == "heat" then Session.step(s, nil) else Session.advance(s) end
  end
  cache[key] = s
  return s
end

-- Machine in the podium (real transitions: options -> START -> race -> final).
function F.podium(slots)
  local m = F.options(slots, 0)
  press(m, m.host, "a") -- START
  step(m, 0.1, {}, { race = { state = "heat", phase = "racing", humansActive = {} } })
  step(m, 0.1, {}, { race = { state = "final", phase = "done", humansActive = {} } })
  return m
end

function F.rematch(slots)
  local m = F.podium(slots)
  step(m, 1.4, {}, { race = { state = "final", phase = "done", humansActive = {} } })
  press(m, m.host, "a")
  return m
end

-- The standard environment of a frame.
function F.env(extra)
  local env = { time = 0, anim = 0, records = F.records(true), settings = {}, session = nil, art = nil }
  for k, v in pairs(extra or {}) do env[k] = v end
  return env
end

-- The list of screens: { name, build = function() -> m, env, bg = nil | "race" }.
-- `t` fields are applied by the caller (page time and animation clock).
function F.scenes()
  local list = {}
  local function add(name, build, o)
    o = o or {}
    -- the real machine leaves a fresh wipe at t = 0 after every state change: scenes show the settled screen
    -- unless they set a transition themselves (the transition_* scenes)
    local function wrapped()
      local m, env = build()
      if not name:find("^transition_") then m.transition = nil end
      if name ~= "notice" then m.notice = nil end
      return m, env
    end
    list[#list + 1] = { name = name, build = wrapped, o = o }
  end
  add("boot", function()
    local m = Machine.new({ config = Config, baseSeed = 7 })
    m.t = 0.5
    return m, F.env()
  end)
  add("title", function()
    local m = F.attract()
    m.page, m.pageIndex, m.pageT = "title", 1, 5.0
    return m, F.env({ time = 5.0, anim = 5.0 })
  end, { frames = { 0.12, 0.4, 0.8, 1.5, 3.2, 5.2 } })
  add("records", function()
    local m = F.attract()
    m.page, m.pageIndex, m.pageT = "records", 3, 3.0
    return m, F.env({ time = 3.0, anim = 3.0 })
  end)
  add("records_empty", function()
    local m = F.attract()
    m.page, m.pageIndex, m.pageT = "records", 3, 3.0
    return m, F.env({ time = 3.0, anim = 3.0, records = F.emptyRecords() })
  end)
  add("records_partial", function()
    local m = F.attract()
    m.page, m.pageIndex, m.pageT = "records", 3, 3.0
    return m, F.env({ time = 3.0, anim = 3.0, records = F.records(false) })
  end)
  add("howto", function()
    local m = F.attract()
    m.page, m.pageIndex, m.pageT = "howto", 4, 3.0
    return m, F.env({ time = 3.0, anim = 3.0 })
  end)
  add("demo", function()
    local m = F.attract()
    m.page, m.pageIndex, m.pageT = "demo", 2, 6.0
    m.demo = { on = true, seed = 3, look = "day", profile = "arcade", t = 6, racingT = 5 }
    return m, F.env({ time = 6.3, anim = 6.3 })
  end, { bg = "race" })
  add("join_one", function()
    local m = F.join({ 1 })
    m.seats[1].joinT = 0.6
    m.t = 3
    return m, F.env({ time = 1.5, anim = 1.5 })
  end)
  add("join_three", function()
    local m = F.join({ 1, 2, 4 })
    m.seats[1].joinT, m.seats[2].joinT, m.seats[4].joinT = 2.5, 1.6, 0.18
    m.t = 3
    return m, F.env({ time = 3.0, anim = 3.0 })
  end)
  add("join_empty", function()
    local m = F.join({ 1 })
    m.seats[1].joined = false
    m.host = nil
    m.t = 2
    return m, F.env({ time = 1.0, anim = 1.0 })
  end)
  add("mode", function()
    local m = F.mode({ 1, 2 }, 2)
    m.t = 1.5
    return m, F.env({ time = 1.5, anim = 1.5 })
  end)
  add("mode_custom", function()
    local m = F.mode({ 1 }, 5)
    m.t = 1.5
    return m, F.env({ time = 1.5, anim = 1.5 })
  end)
  add("options", function()
    local m = F.options({ 1, 2 }, 0)
    m.t = 1.5
    return m, F.env({ time = 1.5, anim = 1.5 })
  end)
  add("options_custom", function()
    local m = F.mode({ 1 }, 5)
    press(m, m.host, "a")
    press(m, m.host, "up"); press(m, m.host, "up"); press(m, m.host, "up")
    m.t = 1.5
    return m, F.env({ time = 1.5, anim = 1.5 })
  end)
  add("audio", function()
    local m = F.audio({ 1 })
    press(m, m.host, "down"); press(m, m.host, "down")
    press(m, m.host, "left"); press(m, m.host, "left")
    m.t = 1.5
    return m, F.env({ time = 1.5, anim = 1.5 })
  end)
  add("podium", function()
    local m = F.podium({ 1, 2 })
    m.t, m.podium.t, m.podium.canContinue = 3.0, 3.0, true
    local s = F.finalSession({ 1, 2 }, 3)
    return m, F.env({ time = 3.0, anim = 3.0, session = s,
      podiumRecords = { { kind = "heat", rank = 1, ms = 61820, colour = "red" }, { kind = "lap", rank = 3, ms = 15910, colour = "red" } } })
  end)
  add("podium_early", function()
    local m = F.podium({ 1 })
    m.t, m.podium.t = 0.5, 0.5
    local s = F.finalSession({ 1 }, 3)
    return m, F.env({ time = 0.5, anim = 0.5, session = s })
  end)
  add("rematch", function()
    local m = F.rematch({ 1, 2 })
    m.t = 2.0
    local s = F.finalSession({ 1, 2 }, 3)
    return m, F.env({ time = 6.0, anim = 6.0, session = s })
  end)
  add("rematch_confirm", function()
    local m = F.rematch({ 1, 2, 3 })
    m.t = 2.0
    m.menu.rematchConfirm = { [2] = 3.4, [3] = 3.4 }
    local s = F.finalSession({ 1, 2, 3 }, 3)
    return m, F.env({ time = 6.0, anim = 6.0, session = s })
  end)
  -- overlays
  add("overlay_still_there", function()
    local m = F.mode({ 1, 2 }, 2)
    m.t = 20
    m.overlay = { kind = "still_there", remaining = 7.4 }
    return m, F.env({ time = 20, anim = 20 })
  end)
  add("overlay_controller_lost", function()
    local m = F.attract()
    m.state, m.race = "race", { state = "heat", humansActive = {}, t = 12 }
    m.seats[1].joined, m.seats[2].joined, m.host = true, true, 1
    m.overlay = { kind = "controller_lost", slots = { 2 }, remaining = 22.3, canHandOver = true }
    return m, F.env({ time = 12, anim = 12 })
  end, { bg = "race" })
  add("overlay_controller_lost_solo", function()
    local m = F.attract()
    m.state, m.race = "race", { state = "heat", humansActive = {}, t = 12 }
    m.seats[1].joined, m.host = true, 1
    m.overlay = { kind = "controller_lost", slots = { 1 }, remaining = 22.3, canHandOver = false }
    return m, F.env({ time = 12, anim = 12 })
  end, { bg = "race" })
  add("overlay_focus", function()
    local m = F.attract()
    m.state, m.race = "race", { state = "heat", humansActive = {}, t = 12 }
    m.seats[1].joined, m.host = true, 1
    m.overlay = { kind = "focus", remaining = 48.2 }
    return m, F.env({ time = 12, anim = 12 })
  end, { bg = "race" })
  add("overlay_seat_idle", function()
    local m = F.attract()
    m.state, m.race = "race", { state = "heat", humansActive = {}, t = 12 }
    m.seats[1].joined, m.seats[3].joined, m.host = true, true, 1
    m.seats[3].idleWarn = 6.4
    m.overlay = { kind = "seat_idle", slot = 3, remaining = 6.4 }
    return m, F.env({ time = 12, anim = 12 })
  end, { bg = "race" })
  add("overlay_records_unsaved", function()
    local m = F.attract()
    m.page, m.pageIndex, m.pageT = "records", 3, 3.0
    m.overlay = { kind = "records_unsaved" }
    return m, F.env({ time = 3, anim = 3 })
  end)
  add("notice", function()
    local m = F.join({ 1, 2 })
    m.notice = { text = "SEAT 2 JOINED", t = 0.5 }
    return m, F.env({ time = 2, anim = 2 })
  end)
  add("transition_wipe", function()
    local m = F.join({ 1 })
    m.transition = { kind = "wipe", t = 0.45, toState = "join", dur = 0.35 }
    return m, F.env({ time = 2, anim = 2 })
  end)
  add("transition_fade", function()
    local m = F.attract()
    m.page, m.pageIndex, m.pageT = "title", 1, 0.2
    m.transition = { kind = "fade", t = 0.4, toState = "attract", dur = 0.4 }
    return m, F.env({ time = 2, anim = 2 })
  end)
  return list
end

return F
