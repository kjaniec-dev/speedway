-- Inactivity timers of the arcade machine (G3, plan 3.1) and the computed worst-case time to ATTRACT.
-- Pure Lua 5.1; everything is driven by dt, nothing reads a clock.
--
-- An `Idle` counts seconds without activity. Activity resets it; "no activity" accumulates only when the caller says
-- the clock is running (for a heat: only while the heat is racing). It reports `warn` from `warn` seconds on and
-- `expired` from `limit` seconds on.
local Idle = {}
Idle.__index = Idle

function Idle.new(limit, warn)
  return setmetatable({ t = 0, limit = limit, warn = warn }, Idle)
end

function Idle:reset()
  self.t = 0
end

-- active: any non-neutral control (or a fresh input) in this frame. running: the clock may advance.
function Idle:tick(dt, active, running)
  if active then
    self.t = 0
  elseif running ~= false then
    self.t = self.t + dt
  end
  return self.t
end

function Idle:warning()
  return self.t >= self.warn
end

function Idle:expired()
  return self.t >= self.limit
end

function Idle:remaining()
  local r = self.limit - self.t
  if r < 0 then r = 0 end
  return r
end

-- Worst-case seconds from the moment ALL input stops (in any state, window focused or not, any pads lost) until the
-- machine is in ATTRACT, computed from the configuration. Every state has a finite exit:
--   boot      -> attract after boot.max
--   join      -> mode after join.max (or at once when entered by B: then only the idle limit), mode/options -> idle
--   mode, options: menu.idle seconds without input
--   race      -> result/standings auto-continue; a heat with all humans neutral hands them to the AI after
--                heat.idle_handover racing seconds (a heat has at least bounds.min_racing of racing and at most
--                bounds.max_heat in total), then the race is abandoned at once; the final heat leads to podium
--   podium    -> rematch after podium.auto, rematch -> attract after rematch.idle
--   focus lost -> attract after focus.abandon; controller lost -> handover after lost.handover
function Idle.bound(cfg)
  local b = cfg.bounds
  local screens = cfg.result.auto + cfg.standings.auto
  local menus = math.max(cfg.join.max + cfg.menu.idle, cfg.menu.idle, cfg.podium.auto + cfg.rematch.idle,
    cfg.rematch.idle)
  -- heats until a seat has accumulated heat.idle_handover neutral racing seconds, each at least bounds.min_racing
  local heats = math.min(b.max_heats, math.ceil(cfg.heat.idle_handover / b.min_racing))
  local race = screens + heats * (b.max_heat + screens) + cfg.podium.auto + cfg.rematch.idle
  local overlays = cfg.focus.abandon + cfg.lost.handover
  return cfg.boot.max + math.max(menus, race) + overlays
end

return Idle
