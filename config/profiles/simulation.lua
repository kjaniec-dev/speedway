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
  rules = {},
}
