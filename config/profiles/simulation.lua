-- Simulation profile: fewer assists, sharper traction loss, full surface effect.
return {
  id = "simulation",
  name = "SIMULATION",
  slide_mode = "hybrid",
  handling = {
    steer_assist = 0.6,
    stability = 0.3,
    surface_influence = 1.0,
    friction_circle = 0.9,
    slide_ratio = 0.72,
    steer_rate = 5,
    yaw_damping = 4,
  },
  rules = {
    ai = { corner = 0.88, pace = { outside = -0.006, inside = 0.006 } },
    start = { auto_launch = false },
    crash = { fall_destab = 4.2, fence_speed = 9.5, spin_beta = 1.05, decel = 12,
              solid_time = 3.0, recover_time = 5.0, stop_heat = true },
    referee = { false_start_repeat = "exclusion", tape_contact = "exclusion", cutting = "exclusion",
                wrong_way = "exclusion", fault_first = "warning", fault_penalty = 5,
                dangerous_exclude = true },
  },
}
