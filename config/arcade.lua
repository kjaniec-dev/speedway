-- Arcade machine policy (G3): every timer and threshold of the attract / join / menu / race-wrapper
-- state machine (src/arcade/machine.lua) lives here, in seconds. docs/g3/ARCADE.md has the table.
--
-- `Config.scale(cfg, k)` returns a copy with every duration listed in Config.DURATIONS multiplied by k
-- (fast smoke tests; the integrator only calls it when the build allows dev tools). Counts, volumes and flags
-- are never scaled. The nav repeat cadence is an input feel, not a policy, so it is not scaled either.
local Config = {
  boot = { min = 0.8, max = 3.0 },             -- logo time; never waits for input

  attract = {
    pages = { "title", "demo", "records", "howto" },
    title = 10, demo = 30, records = 8, howto = 6, -- page lengths; the demo counts racing seconds
    demo_cap = 45,                              -- demo page is cut after this long however the demo behaves
    crossfade = 0.4,
  },

  join = { window = 4, max = 8 },               -- no new join for `window`, or `max` in JOIN: on to MODE

  menu = {
    idle = 40,                                  -- JOIN (when entered by B), MODE, OPTIONS: no input of a joined seat
    warn = 10,                                  -- STILL THERE? countdown during the last `warn` seconds
  },

  result = { min = 0.9, auto = 20 },            -- heat result: anti-skip time, auto-continue
  standings = { min = 0.9, auto = 15 },
  podium = { min = 1.2, auto = 8 },
  rematch = { idle = 20, confirm = 5 },         -- unanswered rematch menu; other seats confirm within `confirm`

  heat = {
    idle_warn = 20,                             -- continuous neutral controls while the heat is racing
    idle_handover = 30,                         -- the seat is handed to the AI (and loses record eligibility)
  },
  focus = { abandon = 60 },                     -- window without focus: abandon after this long
  lost = { handover = 30, b_hold = 3 },         -- controller lost: auto handover; other seat holds B this long

  nav = { repeat_delay = 0.40, repeat_rate = 0.12, stuck = 20 },

  ui = { notice = 2.5, transition = 0.35 },     -- notice display time, wipe / fade length

  -- Assumptions about the simulation used only to COMPUTE the worst-case time to ATTRACT (Idle.bound). Measured in
  -- G3 with the shipped rules: a 4-lap heat has about 55 to 62 s of racing; the heat timeout is 180 s with at most
  -- 2 restarts. tests/arcade checks the bound against runs.
  bounds = { min_racing = 30, max_heat = 600, max_heats = 15 },

  attract_volume = 0.5,                         -- audio level of attract mode (operator switchable to 0)
  operator_quit = false,                        -- Escape / operator quit is honoured only when true
  max_sources = 32,                             -- audio voice cap (24 on the web build)
}

-- Duration fields (paths into the table) that `scale` multiplies.
Config.DURATIONS = {
  "boot.min", "boot.max",
  "attract.title", "attract.demo", "attract.records", "attract.howto", "attract.demo_cap", "attract.crossfade",
  "join.window", "join.max",
  "menu.idle", "menu.warn",
  "result.min", "result.auto", "standings.min", "standings.auto", "podium.min", "podium.auto",
  "rematch.idle", "rematch.confirm",
  "heat.idle_warn", "heat.idle_handover",
  "focus.abandon", "lost.handover", "lost.b_hold",
  "nav.stuck",
  "ui.notice", "ui.transition",
  "bounds.min_racing", "bounds.max_heat",
}

local function copy(v)
  if type(v) ~= "table" then return v end
  local out = {}
  for k, x in pairs(v) do out[k] = copy(x) end
  return out
end
Config.copy = copy

function Config.scale(cfg, k)
  local out = copy(cfg)
  for _, path in ipairs(Config.DURATIONS) do
    local group, key = path:match("^([%w_]+)%.([%w_]+)$")
    local g = out[group]
    if g and type(g[key]) == "number" then g[key] = g[key] * k end
  end
  return out
end

-- Sanity checks on a configuration (used by tests and by the machine on construction).
function Config.validate(cfg)
  assert(cfg.heat.idle_warn < cfg.heat.idle_handover, "heat idle warn must precede the handover")
  assert(cfg.menu.warn < cfg.menu.idle, "menu warn must be shorter than the idle time")
  assert(cfg.boot.min <= cfg.boot.max, "boot min <= max")
  assert(cfg.join.window > 0 and cfg.join.max >= cfg.join.window, "join window")
  assert(cfg.rematch.idle > 0 and cfg.rematch.confirm > 0, "rematch timers")
  return cfg
end

return Config
