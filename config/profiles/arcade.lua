-- Arcade profile (default): accessible, forgiving, assisted sliding.
return {
  id = "arcade",
  name = "ARCADE",
  slide_mode = "hybrid",
  handling = {
    steer_assist = 1.0,
    stability = 1.0,
    surface_influence = 0.6,
    friction_circle = 0.7,
    slide_ratio = 0.85,
    yaw_damping = 8,
  },
  rules = {
    ai = { corner = 0.95, pace = { outside = 0.008 } },
    start = { auto_launch = true, auto_release = 0.5 },
    crash = { fall_destab = 6.0, fence_speed = 12, spin_beta = 1.3, decel = 18,
              solid_time = 1.6, recover_time = 3.0, stop_heat = false },
    referee = { false_start_repeat = "penalty", tape_contact = "penalty", cutting = "penalty",
                wrong_way = "reposition", fault_first = "warning", fault_penalty = 3,
                dangerous_exclude = false },
  },
}
