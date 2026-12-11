-- Pose tables shared by the baker, the preview tool and (through the generated atlas metadata)
-- the game. Names are part of the atlas format: the renderer selects frames by name.
--
-- RIDING: bike + rider baked together. `lean` is the visual lean angle in radians (+ = into a left
-- turn); the renderer maps the simulated `bike.lean` onto the nearest riding pose.
-- `pitch` lifts the front wheel (launch / front-lift); `legOut` stretches the left leg to the ground.
local Poses = {
  riding = {
    { name = "straight", lean = 0.00, legOut = 0.0, crouch = 0.25, shift = 0.00 },
    { name = "entry", lean = 0.22, legOut = 0.5, crouch = 0.15, shift = 0.04 },
    { name = "corner", lean = 0.46, legOut = 1.0, crouch = 0.10, shift = 0.08 },
    { name = "slide", lean = 0.72, legOut = 1.0, crouch = 0.10, shift = 0.12 },
    { name = "recover", lean = -0.18, legOut = 0.0, crouch = 0.20, shift = -0.03 },
    { name = "counter", lean = -0.42, legOut = 0.0, crouch = 0.15, shift = -0.07 },
    { name = "start", lean = 0.00, legOut = 0.0, crouch = 1.00, shift = 0.00 },
    { name = "corner2", lean = 0.60, legOut = 1.0, crouch = 0.10, shift = 0.10 },
    -- clutch launch: rider flat on the tank, front wheel rising
    { name = "launch", lean = 0.00, legOut = 0.0, crouch = 1.00, shift = 0.00, pitch = 0.20 },
    -- front-lift under hard acceleration out of a bend
    { name = "lift", lean = 0.00, legOut = 0.0, crouch = 0.70, shift = 0.00, pitch = 0.34 },
    -- just back on the bike after a fall: sitting up, left foot still paddling
    { name = "remount", lean = 0.05, legOut = 0.55, crouch = 0.0, shift = 0.02 },
  },
  -- WRECKS: the bike alone, lying on the ground. lean is the roll about the bike's own axis, oy/oz
  -- re-centre the lying machine on the simulated position; steer is baked (bent forks).
  wrecks = {
    { name = "wreck_l", lean = 1.43, oy = -0.42, oz = 0.0, steer = 0.30 },
    { name = "wreck_r", lean = -1.43, oy = 0.42, oz = 0.0, steer = -0.30 },
    { name = "wreck_flip", lean = 2.85, oy = -0.10, oz = 0.88, steer = 0.45 },
    { name = "wreck_skid", lean = 1.28, oy = -0.34, oz = 0.0, steer = -0.50 },
  },
  -- FIGURES: the fallen / getting-up rider alone (see model.lua FIGURES)
  figures = { "slide_front", "slide_back", "curl", "tumble_a", "tumble_b", "sprawl", "kneel", "stand", "run" },
}
return Poses
