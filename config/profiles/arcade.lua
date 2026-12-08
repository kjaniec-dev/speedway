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
  rules = {},
}
