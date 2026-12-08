-- Race rules defaults (G1). Profiles (config/profiles/*.lua) override single values in
-- their `rules` table; src/sim/rules.lua merges them. Times in seconds, distances in
-- metres, speeds in m/s. Nothing here changes handling; see config/handling.lua for that.
return {
  laps = 4,
  scoring = { 3, 2, 1, 0 },      -- points by finishing position

  start = {
    grid_time = 1.2,             -- riders roll to their gates, nobody is judged yet
    ready_time = 1.4,            -- READY: revving legal, moving is not
    delay_min = 1.0,             -- seeded random delay before the tape rises
    delay_max = 2.6,
    tape_rise = 0.45,            -- the tape takes this long to clear
    tape_clear = 0.55,           -- gap between the leading tyre edge and the tape
    false_move = 0.12,           -- creeping further than this before release = false start
    green_time = 1.5,            -- green light stays on this long
    slide_lockout = 0.6,         -- B cannot slide until this long after the clutch was released
    auto_launch = false,         -- A alone (no B) launches automatically (Arcade)
    auto_release = nil,          -- B still held this long after release frees the clutch (Arcade)
  },

  race = {
    timeout = 180,               -- racing seconds per start before the heat is classified
    finish_grace = 15,           -- after the winner, others have this long to finish
    max_restarts = 2,            -- false starts and stoppages share this budget
    stop_before_laps = 3,        -- no stoppage once the leader has ridden this many laps
    stop_pause = 2.5,            -- red flag duration before the restart
    cut_grass_m = 6,             -- infield grass distance that counts as cutting
  },

  crash = {
    fall_destab = 5.5,           -- destabilising closing speed that makes a bike fall
    serious_ratio = 1.5,         -- serious = fall_destab * ratio
    fence_speed = 11,            -- fence impact speed that makes a bike fall
    spin_beta = 1.3,             -- body slip angle (rad) held for spin_time = spin-out
    spin_time = 0.3,
    decel = 16,                  -- ground friction on a fallen bike (m/s^2)
    solid_time = 1.6,            -- fallen bike is an obstacle for this long
    recover_time = 3.0,          -- until the rider rides again (if the spot is clear)
    ghost_min = 0.8,             -- recovered bike passes through others at least this long
    ghost_max = 3.0,             -- ...and at most this long
    grace = 1.5,                 -- after recovering a bike cannot fall again
    chain_max = 3,               -- falls one incident may cause (the root counts)
    chain_window = 2.5,          -- a fall this soon after another is part of the same incident
    stop_heat = false,           -- serious falls stop the heat (Simulation)
    double_fall_window = 2.0,    -- two falls this close together count as serious
    fallen_mass = 3,             -- a lying bike pushes back like this many bikes
  },

  ai = {
    corner = 0.93,               -- corner speed as a share of the grip limit sqrt(mu g R)
    pace = {                     -- per-personality corner-speed offsets (balance from competitive heats)
      technician = 0, aggressive = 0, inside = 0, outside = 0,
    },
  },

  referee = {
    fault_min_closing = 3.0,     -- contacts slower than this are never judged
    fault_share = 0.75,          -- one rider must supply this share of the closing motion
    fault_lat_min = 1.0,         -- lateral approach (m/s) needed to blame a rider
    fault_first = "warning",     -- first clear fault: "warning" or "penalty"
    fault_penalty = 3,           -- seconds
    dangerous_closing = 7.5,     -- clear fault + serious fall + this closing speed
    dangerous_exclude = false,   -- ... excludes the rider from the heat
    false_start_repeat = "penalty", -- "penalty" | "exclusion"
    false_start_penalty = 3,
    tape_contact = "penalty",    -- "penalty" | "exclusion"
    tape_penalty = 3,
    cutting = "penalty",         -- "penalty" | "exclusion"
    cutting_penalty = 3,
    wrong_way = "reposition",    -- "reposition" | "exclusion"
    wrong_way_time = 3.0,
    warnings_to_penalty = 2,     -- second warning becomes a time penalty
  },
}
