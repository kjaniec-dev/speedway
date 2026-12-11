# G2-B: stadium and lighting

Track G2-B/stadium. Everything here is original, procedural and rendered at load time into canvases; nothing
under `src/sim`, `src/ai`, `src/comp`, `src/input`, `config/` or `tracks/` was touched (rendering only *reads*
the track geometry from `src/sim/track`).

## What was built

"Classic Speedway" is now a distinctive **SPEEDWAY '96** venue instead of a mirrored top/bottom pair.

| Area | Content |
|---|---|
| Top: **main stand** | two tiers with a concourse level and glazed executive boxes, full-width roof with skylights, striped fascia lettered *SPEEDWAY '96 / RACE DAY*, bunting, **commentary / press box** on the roof (desk, commentators, PRESS sign, TV camera deck, loudspeaker horns, antenna with a blinking beacon) |
| Bottom: **open terrace** | standing steps with crush barriers and pen dividers, one **covered corner** (WEST TERRACE, corrugated roof), a **footbridge**, hanging club banners, trees on the bank behind, the **riders' tunnel** (dark ramp under a hazard-striped gate in the boards) |
| Top left: **pits** | four striped team tents over workbenches, a parked bike in front of each with its crew (two mechanics animated), team truck and van, generator, fuel drums, cable run with hazard ramps, tool chests, tyre stacks, hazard barrier and gate (with a matching gate in the catch fence) |
| Top right: **scoreboard** | timing screen on two legs (header, four timing rows, blinking LIVE lamp), flag pole, hedge |
| Bottom left: **yard** | track maintenance: tractor with harrow, water bowser, shed, fuel drums, tool cart, tyre stacks, cable drum |
| Bottom right: **entrance** | arch gate (ENTRANCE), turnstile booths, queue barriers with a queue of visitors, kiosk, ambulance with beacons, flag poles |
| Infield | diagonal mowing plus an edge ring, **SPEEDWAY '96** wordmark with chequered ribbons, "96" roundel, flower beds, low sponsor boards, improved **referee tower** (stilts, stair, glazed cabin, loudspeakers, pennant), timing screen. The middle stays calm for the start gantry and referee banners |
| Corners / bends | four floodlight towers (lattice mast, service platform, 3-row banks on the main-stand side, 2-row on the terrace side, placed asymmetrically), tyre barriers (black/white) beyond the apron, trees, service road ring, catch fence with posts |
| Advertising | 12 fictional sponsors in a deterministic shuffled sequence with varied widths, plain / stripe / split styles |
| Surface | harrow rakes, wheel-track ruts that wander and fade, a darker watered line, a loose light cushion along the fence, patches and scuffs, grit and stones, fence AO, kerb AO, **cast shadow of the main stand** on the top straight (day), shorter shadows of tents/scoreboard (day) |
| Animation (cheap) | see below |

### Animation

`src/render/stadium/anim.lua` is a tiny sprite atlas: every animated item is a screen rectangle with 6 pre-drawn
frames. At run time an item costs one quad draw (LÖVE batches them, nothing is allocated). 24 items by day at
640x512 (15 at 512x384), 44 at night (camera flashes). Contents: active spectators (arms up, cheering, jumping,
clapping, flag waving, with random phases and four slightly different rates per chunk so the crowd does not
beat), a **stand wave** (a band of raised arms sweeping along each stand, then a rest; items carry an `idle` frame
count), flags, pit mechanics, blinking beacons and lamps, the referee pennant. Animated people under roofs, boxes,
banners, the bridge and the tunnel are filtered out (otherwise they would show through).
Animation time is `Game.animTime` (real time, or simulated ticks in `--seq` captures). It never touches the sim.

## Lighting (`src/render/lighting.lua`)

Floodlit (`--look=night`): canvases only, blend modes alpha / add / premultiplied multiply, **no shader**.

* `light` (multiply): cool ambient, a soft-edged **lit track band** (the surface and apron rendered at quarter
  resolution and scaled with linear filtering, so riders are readable in every bend), one **elongated pool per
  tower** that saturates where pools overlap, a stand wash (brightest at the front rows), emissive objects excluded
  from the darkening.
* `glow` (additive): warm pool highlight (overlaps add up, so they get brighter than single pools), light cones,
  lamp halo + core + star flare, lit windows / boards / screens / tent interiors / the scoreboard, camera flashes
  and beacons (animated, `layer = "glow"`), and a faint cool fill over the track that acts as a rim light on the
  dark rider sprites.
* Daylight: a very gentle depth gradient (multiply) on top of the painted shadows.
* Measured track brightness at night vs day at five points of the oval: 0.70 to 0.95 of day in the dim spots, the
  bends next to the towers are brighter than by day. Riders are readable everywhere (`night-darkest.png`).

**Shadows.** `art.shadow` is the sprite-shadow setting of the current look and `art.shadowAt(sx, sy)` fills the same
reused table for a rider at a screen position (no allocation): by day `{ shadowAlpha = 0.42, extraShadows = {} }`, at
night `shadowAlpha = 0.30` plus one extra shadow per tower pointing away from it and fainter with distance:
`extraShadows[i] = { dx, dy, alpha }` (also `.dx .dy .alpha` names). `Game:shadowCtx(bike, alpha)` passes it as the
`ctx` of `Bikes.draw` (currently the shadow alpha is honoured; the extra shadows wait for the rider-art worker).

## Files

```
stadiums/classic.lua                 art spec (data only)
src/render/stadium.lua               orchestrator, art table
src/render/stadium/plan.lua          pure floor plan (screen rectangles) + clearance check (tested)
src/render/stadium/spec.lua          pure spec resolve/validate (tested)
src/render/stadium/rng.lua           pure deterministic generator (tested)
src/render/stadium/crowd.lua         spectators: generation, poses (generation tested)
src/render/stadium/stands.lua        main stand, terrace, boards
src/render/stadium/areas.lua         concourse, pits, scoreboard corner, yard, plaza, tyres, trees
src/render/stadium/surface.lua       apron, dirt, kerb, AO, fence, catch fence, gates, start line
src/render/stadium/infield.lua       grass, logo, boards, referee tower, timing screen
src/render/stadium/towers.lua        floodlight towers
src/render/stadium/props.lua         tree, tyres, vehicles, bike, mechanic, flags, lamp post
src/render/stadium/anim.lua          animation atlas
src/render/stadium/gfx.lua           helpers (colour, noise, meshes)
src/render/lighting.lua              day/night lighting + shadow settings
tests/test_stadium.lua               19 tests (see below)
```

`src/game.lua` (only these places): `Game.animTime`, `drawAnimated` after the stadium, `shadowCtx` for `Bikes.draw`,
`drawLighting` delegates to `art.drawLighting(time)`, a dev print of the build time in `rebuildCanvases`.

### The `art` table (`Stadium.build(tr, L, { look = "day"|"night" })`)

```
base canvas, light/glow canvases (night only), dirt {r,g,b}, lamps {{x,y,signX,signY,baseX,baseY,...}},
plan, anim, buildMs,
shadow, shadowAt(sx, sy),
drawAnimated(time)      -- after the base canvas, before marks/dust/riders
drawLighting(time)      -- last (after the tape): multiply/add and the animated glow items
```

Draw order is unchanged: stadium base, animated layer, marks, dust, bikes, air particles, tape, lighting.

## Spec format and adding a stadium

`stadiums/<track id>.lua` returns plain data; `Stadium.build` resolves it with `stadium/spec.lua` (hex colours are
validated, nothing is mutated). Keys: `id`, `seed`; `palette` (all hex; required keys are listed in `spec.lua`,
`grass` is a list of three greens); `sponsors { text, bg, fg, style = nil|"stripe"|"split" }` (fictional brands only);
`layout` (horizontal fractions of the screen width of the pits/stand/plaza of the top band and yard/stand/plaza of the
bottom band); `stands.top` (`kind = "main"`, `roofDepth`, `seats`, `boxes {from,to}`, `press {at,w}`, `banner`) and
`stands.bottom` (`kind = "terrace"`, `roofs {{from,to}}`, `seats`, `bridge`, `tunnel`, fractions of the stand width);
`crowd` (shirts, skin, hair, density, `clubs` colour pairs); `logo` (word, year, colours, flower bed colours);
`pits` (tent and crew colours); `tower`, `timing` (world metres, infield); `look.night` (`ambient`, `pool`,
`poolStrength`, `trackFloor`, `standLight`, `reach`, `fill`, `shadow {alpha, spread}`).
A second venue (G4) is a second spec; larger changes (another stand type) are a new function in `stands.lua`.
The plan (`plan.lua`) places everything from the track bounds via `Layout.fit`, so new tracks only need a spec.

## Tests (`tests/test_stadium.lua`, registered in `tests/run.lua`)

Spec resolves and rejects bad colours, sponsors unique, no simulation keys; seeded generator deterministic and in
range; **floor plan at both resolutions: no structure rectangle touches the track surface, kerb, fence or apron**
(sampled against `Track.project`), bands keep clear of the HUD bars, segments ordered inside the screen, the infield
middle stays free for the gantry and banners, towers in the corner strips, plan deterministic; crowd generation
reproducible, aisles free, animated share between 5 and 45 per cent, pose patterns complete; lighting shadow table
(day: no extras; night: one per tower, reused table, finite, away from the tower).

## Evidence (`docs/g2b/stadium/`, real in-engine frames, seed 2, tick 1110)

| File | Shows |
|---|---|
| `before.png`, `before-night.png` | the starting commit (G2-A), 640x512 |
| `day-640.png`, `night-640.png` | new venue, day and floodlit, 640x512 |
| `day-512.png`, `night-512.png` | the same at 512x384 (details simplify, nothing overlaps the track) |
| `night-darkest.png` | riders in the dimmest part of the floodlit track (bottom straight) |
| `crowd-anim.png` | six consecutive frames (0.14 s apart) of the main stand: arms, jumps, flags, wave |
| `pits-detail.png`, `stand-detail.png`, `night-detail.png` | 6x / 3x crops |

Regenerate: `sh tools/capture.sh shot OUT.png --res=640x512 --ffwd=1110 --humans=0 --profile=simulation --seed=2`
(add `--look=night`, `--res=512x384`).

## Performance (Linux aarch64, Xvfb, software GL: a pessimistic machine)

| | 640x512 | 512x384 |
|---|---|---|
| stadium build, day | about 215 ms | about 205 ms |
| stadium build, night | about 225 ms | about 220 ms |
| animated items | 24 day / 44 night | 15 / 27 |

Per frame: one base canvas draw, one atlas quad per animated item (batched, no allocation), the lighting pass = 2
full-screen draws + the glow items by night, 1 full-screen draw by day. Per rider `shadowAt` costs 4 distance
computations and writes into a reused table. Memory: base 1.3 MB, light + glow 2.6 MB at night, anim atlas
1024 x ~400.

## Known limits

* The extra floodlight shadows only appear once `Bikes.draw` honours `ctx.extraShadows` (the rider-art worker).
* Stadium art is not tied to the weather or time of day; day and night are two builds.
* At 512x384 the stands are only 31 px deep: the main stand keeps one lower and one upper row, the press box and the
  pits shrink, the terrace loses its banner text and the entrance arch text.
* The animated crowd is subtle at 1x (people are 2x2 heads); the wave and the flags are the visible part.
* Not run here: browser (love.js) build and native macOS. The new code uses only canvases, alpha / add / premultiplied
  multiply blending, NPOT canvases (not repeating textures), power-of-two repeat textures for noise; no shader.
* `src/practice.lua` builds the stadium without the animated layer (it only draws `art.base`).
* Everything is built per resolution at load; a window resize rebuilds it (about 0.2 s).
