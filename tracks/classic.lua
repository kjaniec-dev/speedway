-- Classic Speedway: the G0 reference stadium.
--
-- Track definition format (all distances in metres, y axis up, racing counterclockwise):
--   kerb            inner kerb as a convex polygon, corners in racing order.
--                   r = fillet radius of that corner, w = track width at that bend.
--                   Two 90-degree corners with r = half the edge between them form a
--                   semicircular bend; unequal values give asymmetric layouts.
--   straight_width  track width on straights (edge_widths[i] overrides edge i,
--                   edge i runs from corner i to corner i+1).
--   width_blend     distance over which the width blends between straight and bend.
--   infield_grass   grass strip between the kerb and the inner barrier.
--   start           start/finish line: edge index and position along it (0..1);
--                   stagger = how far (m) each gate is set back from the next one
--                   (angled tape: gate 1 furthest back), compensating the longer outer path.
--   surface         cross-section profile vs u (0 = kerb, 1 = fence):
--                   grip multiplier and loose dirt amount; grass behaviour.
--   visual          colours used by the placeholder renderer.
return {
  id = "classic",
  name = "Classic Speedway",
  kerb = {
    { x =  30, y = -12, r = 12, w = 8.5 },
    { x =  30, y =  12, r = 12, w = 8.5 },
    { x = -30, y =  12, r = 12, w = 8.5 },
    { x = -30, y = -12, r = 12, w = 8.5 },
  },
  straight_width = 7,
  width_blend = 12,
  infield_grass = 2.0,
  start = { edge = 4, at = 0.62, stagger = 0.75 },
  surface = {
    -- inside: hard and slick but shortest; outside: loose "cushion" that gives drive
    grip = { { 0.0, 0.90 }, { 0.25, 0.99 }, { 0.6, 1.04 }, { 1.0, 1.07 } },
    loose = { { 0.0, 0.0 }, { 0.5, 0.12 }, { 0.85, 0.5 }, { 1.0, 0.9 } },
    grass = { grip = 0.5, drag = 0.3 },
  },
  visual = {
    dirt_inside = { 0.42, 0.27, 0.17 },
    dirt_outside = { 0.62, 0.44, 0.29 },
    grass = { 0.18, 0.42, 0.18 },
    grass_dark = { 0.14, 0.34, 0.15 },
    outfield = { 0.20, 0.22, 0.24 },
    fence = { 0.92, 0.92, 0.88 },
    fence_accent = { 0.80, 0.16, 0.14 },
  },
}
