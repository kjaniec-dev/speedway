-- Pose table shared by the baker, the preview tool and (through the generated atlas metadata)
-- the game. `lean` is the visual lean angle in radians (+ = into a left turn). The renderer maps
-- the simulation's `bike.lean` (about -0.4 .. 0.72 in AI heats) onto the nearest riding pose.
-- Index order is part of the atlas format: only append.
return {
  { name = "straight", lean = 0.00, legOut = 0.0, crouch = 0.25, shift = 0.00 },
  { name = "entry", lean = 0.22, legOut = 0.5, crouch = 0.15, shift = 0.04 },
  { name = "corner", lean = 0.46, legOut = 1.0, crouch = 0.10, shift = 0.08 },
  { name = "slide", lean = 0.72, legOut = 1.0, crouch = 0.10, shift = 0.12 },
  { name = "recover", lean = -0.18, legOut = 0.0, crouch = 0.20, shift = -0.03 },
  { name = "counter", lean = -0.42, legOut = 0.0, crouch = 0.15, shift = -0.07 },
  { name = "start", lean = 0.00, legOut = 0.0, crouch = 1.00, shift = 0.00 },
  { name = "corner2", lean = 0.60, legOut = 1.0, crouch = 0.10, shift = 0.10 },
  { name = "down", lean = 1.48, legOut = 0.6, crouch = 0.4, shift = 0.25, down = true },
}
