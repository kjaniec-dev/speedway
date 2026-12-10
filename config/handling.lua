-- Motorcycle handling parameters (shared by every rider, human or AI).
-- Profiles (config/profiles/*.lua) override a subset of these values.
-- Units: metres, seconds, kilograms, newtons, radians.
-- Each entry: { key, default, step (for the dev tuning panel), description }
return {
  -- chassis
  { "mass",              145,   5,     "bike + rider mass" },
  { "cg_front",          0.78,  0.02,  "CG to front axle" },
  { "cg_rear",           0.62,  0.02,  "CG to rear axle" },
  { "cg_height",         0.60,  0.05,  "CG height (weight transfer)" },
  { "weight_transfer",   0.2,   0.05,  "longitudinal load transfer scale" },
  { "yaw_inertia",       34,    2,     "yaw moment of inertia" },
  { "radius",            0.45,  0.05,  "collision radius" },

  -- engine (no brakes: off-throttle = engine braking + drag)
  { "engine_force",      1500,  50,    "max drive force at low speed" },
  { "engine_power",      16000, 500,   "drive power (sets top speed)" },
  { "engine_brake",      6,     1,     "engine braking per m/s, throttle off" },
  { "drag",              3.0,   0.1,   "aero drag coefficient" },
  { "rolling",           0.02,  0.005, "rolling resistance (x m g)" },
  { "loose_drag",        0.05,  0.01,  "extra rolling drag in loose dirt" },
  { "throttle_rise",     9,     0.5,   "throttle open rate /s" },
  { "throttle_fall",     12,    0.5,   "throttle close rate /s" },

  -- steering (digital input is ramped inside the sim, same for humans and AI)
  { "steer_rate",        6,     0.5,   "steer intent ramp /s" },
  { "steer_return",      9,     0.5,   "steer release/reverse rate /s" },
  { "steer_max",         0.50,  0.02,  "steer angle at standstill" },
  { "steer_speed_ref",   5,     0.5,   "speed halving the steer angle" },
  { "steer_lock",        0.9,   0.05,  "absolute front wheel lock" },
  { "steer_assist",      1.0,   0.05,  "0 = raw wheel angle, 1 = yaw-rate assisted" },
  { "castor",            0.7,   0.05,  "front wheel self-alignment (direct steering)" },
  { "turn_radius_min",   3.0,   0.25,  "tightest turn radius (low speed)" },
  { "turn_accel",        10.5,  0.25,  "lateral accel the steering asks for at speed" },
  { "yaw_gain",          1.0,   0.05,  "front angle per rad/s of yaw-rate error" },
  { "steer_rel_max",     0.35,  0.05,  "max front angle vs its own velocity" },

  -- tyres / traction
  { "mu",                1.0,   0.02,  "base tyre friction" },
  { "front_grip",        1.0,   0.02,  "front friction multiplier" },
  { "rear_grip",         0.95,  0.02,  "rear friction multiplier" },
  { "peak_slip",         0.12,  0.01,  "slip angle of peak grip" },
  { "slide_slip",        0.5,   0.02,  "slip angle where grip bottoms out" },
  { "slide_ratio",       0.8,   0.02,  "sliding grip / peak grip" },
  { "friction_circle",   0.85,  0.05,  "how much drive eats rear side grip" },
  { "slip_speed_min",    1.5,   0.1,   "low-speed slip regularization" },
  { "surface_influence", 1.0,   0.05,  "how strongly surface grip varies" },

  -- button B: weight shift / slide
  { "slide_grip",        0.82,  0.02,  "rear grip while B held" },
  { "slide_torque",      60,    10,    "extra yaw torque from B + steer" },
  { "slide_turn",        1.25,  0.05,  "yaw-rate request multiplier with B" },
  { "assisted_circle",   0.35,  0.05,  "drive/side coupling without B (assisted mode)" },

  -- stability assist
  { "stability",         0.8,   0.05,  "stability assist 0..1" },
  { "stability_angle",   0.75,  0.05,  "body slip angle where assist starts" },
  { "stability_torque",  900,   50,    "assist torque per rad over limit" },
  { "yaw_damping",       6,     1,     "general yaw damping" },
  { "slide_threshold",   0.15,  0.01,  "body slip angle counted as sliding" },

  -- boundaries
  { "fence_restitution", 0.25,  0.05,  "fence bounce" },
  { "fence_friction",    0.35,  0.05,  "fence scrub" },
  { "fence_yaw_keep",    0.4,   0.05,  "yaw rate kept after fence hit" },

  -- standing start (G1): clutch + revs while holding B, launch factor on release
  { "rev_rise",          1.3,   0.1,   "engine revs gained per s while A held on the clutch" },
  { "rev_fall",          1.8,   0.1,   "engine revs lost per s when A is released on the clutch" },
  { "launch_lo",         0.62,  0.02,  "revs where the launch sweet spot begins" },
  { "launch_hi",         0.95,  0.02,  "revs where the launch sweet spot ends" },
  { "launch_cold",       0.82,  0.02,  "launch factor with no revs (A pressed after release)" },
  { "launch_limiter",    0.9,   0.02,  "launch factor sitting on the rev limiter (wheelspin)" },
  { "launch_auto",       0.93,  0.02,  "launch factor of the Arcade automatic launch (A only)" },
  { "launch_time",       1.4,   0.1,   "seconds the launch factor fades out over" },

  -- rider-rider contact (capsule from rear to front axle)
  { "contact_radius",    0.32,  0.02,  "capsule radius of a bike" },
  { "contact_restitution", 0.2, 0.05,  "bounce of rider-rider contact" },
  { "contact_friction",  0.25,  0.05,  "tangential friction of rider-rider contact" },
  { "contact_yaw",       0.5,   0.05,  "share of the contact torque applied to the bikes" },
  { "contact_wobble",    0.35,  0.05,  "rear grip lost at full wobble (after contact)" },
}
