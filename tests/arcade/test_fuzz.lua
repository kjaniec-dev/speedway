-- Fuzz: random input sessions (joins, leaves, menus, races, focus loss, pad removal, held and stuck controls) never
-- leave the state set, keep the invariants of the view model and the command stream, and ALWAYS reach ATTRACT within
-- the bound computed from the configuration (Idle.bound) once input stops. The generator is a local LCG: the test is
-- deterministic and never touches math.random.
local Rig = require("tests.arcade.rig")
local Config = require("config.arcade")
local Machine = require("src.arcade.machine")
local Idle = require("src.arcade.idle")

local CMDS = { newSession = true, endSession = true, advance = true, handOver = true, requireRelease = true,
  persist = true, cue = true, mode = true, look = true, quit = true, setVolumes = true }
local OVERLAYS = { still_there = true, controller_lost = true, focus = true, seat_idle = true, records_unsaved = true }
local PAGES = { title = true, demo = true, records = true, howto = true }
local CTLS = { "a", "a", "a", "a", "b", "up", "down", "left", "right", "a", "b", "left", "right" }

local function lcg(seed)
  local s = seed % 2147483647
  if s <= 0 then s = s + 2147483646 end
  return function(n)
    s = (s * 48271) % 2147483647
    return s % n
  end
end

local function checkInvariants(r, prevChanged, seen)
  local m = r.m
  assert(Machine.STATE_SET[m.state], "state outside the set: " .. tostring(m.state))
  seen.states[m.state] = true
  assert(m.stateChanged - prevChanged <= 1, "more than one state change in one frame")
  local joined, lowest = 0, nil
  for slot = 1, 4 do
    if m.seats[slot].joined then
      joined = joined + 1
      lowest = lowest or slot
    end
  end
  assert(m.host == lowest, "host is not the lowest joined slot")
  if m.state == "attract" or m.state == "boot" then assert(joined == 0, "seats joined in " .. m.state) end
  if m.state == "join" or m.state == "mode" or m.state == "options" or m.state == "rematch" or m.state == "podium"
    or m.state == "race" then
    assert(joined >= 1, "no seat in " .. m.state)
  end
  if m.state == "attract" then
    assert(PAGES[m.page], "bad page " .. tostring(m.page))
    seen.pages[m.page] = true
  end
  assert((r.sess ~= nil) == m.session.live, "session bookkeeping differs between machine and integrator (" ..
    m.state .. ")")
  if m.state == "race" then assert(not m.session.demo and r.sess ~= nil, "race without a session") end
  if m.state == "attract" and m.page ~= "demo" then assert(not m.session.live, "session alive outside the demo") end
  if m.session.live and m.session.demo then assert(m.session.noRecords, "demo with records") end
  if m.overlay then
    assert(OVERLAYS[m.overlay.kind], "bad overlay " .. tostring(m.overlay.kind))
    seen.overlays[m.overlay.kind] = true
  end
  assert(m.menu.modeSel >= 1 and m.menu.modeSel <= 5)
  assert(m.menu.optSel >= 1 and m.menu.optSel <= #m.menu.optRows)
  assert(m.menu.audioSel >= 1 and m.menu.audioSel <= 8)
  assert(m.menu.rematchSel >= 1 and m.menu.rematchSel <= 3)
  if m.state ~= "race" and not (m.state == "attract" and m.demo.on) then assert(not m.paused, "paused outside a race") end
  for slot = 1, 4 do
    local w = m.seats[slot].idleWarn
    assert(w == false or (type(w) == "number" and w >= 0), "bad idleWarn")
    if m.menu.rematchConfirm then assert(not m.menu.rematchConfirm[slot] or m.seats[slot].joined) end
  end
  if m.transition then assert(m.transition.t >= 0 and m.transition.t <= 1) end
end

local function checkCommands(r, cmds, seen)
  for _, c in ipairs(cmds) do
    assert(CMDS[c.cmd], "unknown command " .. tostring(c.cmd))
    seen.cmds[c.cmd] = true
    if c.cmd == "newSession" then
      assert(c.setup and c.seed and c.look and c.profile and c.reason, "incomplete newSession")
      if c.demo then assert(#c.seats == 0 and c.reason == "demo") else assert(#c.seats >= 1) end
      for _, slot in ipairs(c.seats) do assert(r.m.seats[slot].joined, "newSession for a seat that is not joined") end
    elseif c.cmd == "endSession" then
      if c.reason == "abandon" or c.reason == "demoDone" then assert(c.noRecords == true, "abandon without noRecords") end
      assert(c.reason == "abandon" or c.reason == "leave" or c.reason == "idle" or c.reason == "demoDone")
    elseif c.cmd == "handOver" then
      assert(c.slot >= 1 and c.slot <= 4 and (c.reason == "idle" or c.reason == "lost"))
    elseif c.cmd == "advance" then
      assert(r.m.state == "race", "advance outside a race")
    end
  end
end

-- one fuzz session; returns the seconds it took to reach ATTRACT after input stopped
local function fuzzSession(seed, seen)
  local rnd = lcg(seed)
  local k = 0.1
  local cfg = Config.scale(Config, k)
  -- a third of the sessions are "cooperative" (short quick races, lots of A from two seats) so that podium and rematch
  -- are reached; the others are pure noise
  local coop = rnd(3) == 0
  local heatRacing = cfg.bounds.min_racing + rnd(math.floor(cfg.bounds.max_heat - cfg.bounds.min_racing - 6))
  if coop then heatRacing = cfg.bounds.min_racing + rnd(3) end
  local r = Rig.new({ cfg = cfg, heatRacing = heatRacing, baseSeed = seed,
    setup = coop and { competition = "quick" } or nil })
  r.assetsReady = rnd(2) == 0
  local pads = {}
  if rnd(2) == 0 then r:plug(1) pads[1] = true end
  if rnd(2) == 0 then r:plug(2) pads[2] = true end
  local dt = 0.05
  local hold = {}
  local quiet = 0
  local frames = 40 + rnd(coop and 2500 or 900)
  local function frame()
    local before = r.m.stateChanged
    local cmds = r:frame(dt)
    checkCommands(r, cmds, seen)
    checkInvariants(r, before, seen)
  end
  for i = 1, frames + 1500 do
    if i > frames and r.m.state ~= "attract" and r.m.state ~= "boot" then break end
    if i % 200 == 0 then quiet = rnd(3) == 0 and (50 + rnd(300)) or 0 end
    if quiet > 0 then quiet = quiet - 1 end
    for slot = 1, 4 do
      local hd = hold[slot]
      if hd then
        hd.left = hd.left - 1
        if hd.left <= 0 then
          r:release(slot, hd.ctl)
          hold[slot] = nil
        end
      elseif quiet == 0 and rnd(coop and 5 or 14) == 0 then
        local ctl = CTLS[rnd(#CTLS) + 1]
        if coop and slot <= 2 and rnd(3) > 0 then ctl = "a" end
        r:press(slot, ctl)
        hold[slot] = { ctl = ctl, left = (rnd(40) == 0) and 900 or (1 + rnd(8)) }
      end
    end
    if rnd(400) == 0 then r.focused = not r.focused end
    if rnd(300) == 0 and pads[1 + rnd(2)] then
      local slot = 1 + rnd(2)
      if pads[slot] then
        local pad = r.pads[slot]
        if pad.connected then r:unplug(slot) else r:replug(slot) end
      end
    end
    frame()
  end
  -- input stops: everything released; focus and the pads stay as they are (a pad that is gone stays gone)
  r:releaseAll()
  local startState = r.m.state
  local bound = Idle.bound(cfg)
  local t0 = r.time
  local reached = r.m.state == "attract"
  local dt2 = 0.1
  local n = math.ceil((bound + 5) / dt2)
  for _ = 1, n do
    if reached then break end
    local before = r.m.stateChanged
    local cmds = r:frame(dt2)
    checkCommands(r, cmds, seen)
    checkInvariants(r, before, seen)
    reached = r.m.state == "attract"
  end
  assert(reached, ("seed %d: still in %s (started %s) after %.1f s, bound %.1f"):format(seed, r.m.state, startState,
    r.time - t0, bound))
  local took = r.time - t0
  assert(took <= bound + 1e-6, ("seed %d: took %.1f s > bound %.1f"):format(seed, took, bound))
  return took, bound, startState
end

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("arcade machine: fuzz and termination", function()
    it("random-input sessions keep every invariant and always reach ATTRACT within the computed bound", function()
      local seen = { states = {}, pages = {}, overlays = {}, cmds = {} }
      local worst, worstBound = 0, 1
      local nontrivial = 0
      for seed = 1, 60 do
        local took, bound, startState = fuzzSession(seed * 7919, seen)
        if took > worst then worst, worstBound = took, bound end
        if startState ~= "attract" and took > 0 then nontrivial = nontrivial + 1 end
        expect.truthy(took <= bound)
      end
      for _, st in ipairs(Machine.STATES) do expect.truthy(seen.states[st], "the fuzz never visited " .. st) end
      for page in pairs(PAGES) do expect.truthy(seen.pages[page], "the fuzz never showed page " .. page) end
      for _, kind in ipairs({ "still_there", "focus", "controller_lost", "seat_idle" }) do
        expect.truthy(seen.overlays[kind], "the fuzz never raised the overlay " .. kind)
      end
      for _, c in ipairs({ "newSession", "endSession", "advance", "handOver", "requireRelease", "persist", "cue", "mode",
        "look" }) do
        expect.truthy(seen.cmds[c], "the fuzz never produced the command " .. c)
      end
      expect.truthy(nontrivial >= 30, "most sessions must stop in a non-attract state, got " .. nontrivial)
      expect.truthy(worst > 1, "the stop-to-attract time is measured, not trivially zero")
      expect.truthy(worst <= worstBound)
    end)

    it("the bound is computed from the configuration and grows with the policy times", function()
      local b1 = Idle.bound(Config)
      local slow = Config.copy(Config)
      slow.menu.idle = 1000
      expect.truthy(Idle.bound(slow) > b1)
      local fast = Config.scale(Config, 0.1)
      expect.near(Idle.bound(fast), b1 * 0.1, b1 * 0.002)
      local noScreens = Config.copy(Config)
      noScreens.result.auto = 1000
      expect.truthy(Idle.bound(noScreens) > b1)
    end)

    it("every state of the unscaled machine reaches ATTRACT by itself when left alone (worst cases)", function()
      local stages = {
        boot = function(r) return r end,
        join = function(r) r:run(1.0) r:tap(1, "a") r:tap(1, "a") r:tap(1, "b") return r end,
        mode = function(r) r:run(1.0) r:tap(1, "a") r:tap(1, "a") return r end,
        options = function(r) r:run(1.0) r:tap(1, "a") r:tap(1, "a") r:tap(1, "a") return r end,
        race = function(r) r:run(1.0) for _ = 1, 4 do r:tap(1, "a") end return r end,
      }
      local bound = Idle.bound(Config)
      for name, stage in pairs(stages) do
        local r = stage(Rig.new({ heatRacing = 60, setup = { competition = "quick" } }))
        if name == "boot" then r.assetsReady = false end
        local ok = r:runUntil(function(x) return x.m.state == "attract" and x.m.t > 0 and x.m.page == "title" end,
          bound, 0.25)
        expect.truthy(ok, name .. " did not reach ATTRACT within the bound")
      end
    end)
  end)
end
