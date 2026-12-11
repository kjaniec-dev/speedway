# G2 Visuals: plan and G2-A prototype (visual direction approval)

Branch `g2-visuals`, from verified `main` (c0f45b7). **This is the first of the two owner acceptance points:
the visual direction.** Nothing past the prototype has been produced; the full asset library waits for this approval.

Gameplay is untouched: no change under `src/sim`, `src/ai`, `src/comp`, `src/input`, `config/`, `tracks/`, `tests/`
(except one new test file and its registration). Rendering only reads the simulation.

## 1. What to look at

All captures are real in-engine frames (LÖVE under Xvfb), not mock-ups. `docs/g2/`:

| File | Shows |
|---|---|
| `before-after-640x512.png` | G1 (left) vs G2-A (right), same simulated moment (Simulation, seed 2, tick 1110) |
| `style-frame-640x512.png` | the style frame: four riders sliding through the bend, gravel and dust, new HUD |
| `grid-640x512.png`, `grid-512x384.png` | start: gantry lights, tape gone, riders hunched in the start pose, gates |
| `slide-512x384.png` | the same slide at the second logical resolution (shown at 2x) |
| `crash-640x512.png` | a pile-up: fallen bikes, flung gravel, dust |
| `floodlit-640x512.png` | the floodlit variant (`--look=night`), a lighting evaluation only |
| `rider-sheet.png` | the four helmet colours in five poses (straight, hard corner, slide, start crouch, down) at four headings, 3x |

Run it yourself (macOS, from the repository root):

```
love . --dev --humans=0 --profile=simulation --seed=2     # AI demo, watch the slides (F8 swaps 640x512 / 512x384)
love . --humans=1                                          # play a Mini Cup as the arcade build would
love . --humans=1 --look=night                             # floodlit look
love . --res=512x384                                       # second logical resolution
make check                                                 # lint + tests + simulations + smoke
```

## 2. Art approach: evaluation and recommendation

| Option | Verdict |
|---|---|
| Hand-drawn rotated pixel sprites | Rotating hand-drawn pixel art at runtime breaks the pixel grid; drawing 48 headings x poses by hand is not realistic for one person's time. Rejected. |
| Blender offline render | Best quality ceiling and the owner's brief suggests it, but Blender is not available in this environment, so nothing could be rendered or verified here. Kept as an *optional later swap*: the atlas format (below) does not care where frames come from. |
| Layered vector shapes (G1) | The "programmer art" look. Rejected. |
| **Pre-rendered procedural model (recommended, built)** | A small pure-Lua baker (`tools/art/`, no dependencies) builds an articulated, original speedway bike + rider from signed-distance primitives, voxelises it, and renders every pose at 48 headings with cel-shaded 6-tone palette ramps, mode-filtered supersampling (palette-exact pixels) and a 1 px selective outline. A matching ground shadow is baked from the same voxels. This is the classic late-90s pre-rendered sprite look and it is fully reproducible. |

Runtime cost is tiny: three sprite draws per rider (shadow, front wheel/fork/bars, body+rider) from one atlas. No runtime
3D, no shader. Frames are pre-baked per helmet colour (red, blue, white, yellow), per pose, per heading.

How the sprites follow the simulation (not canned animation): heading selects the frame (48 steps of 7.5 degrees); the
simulated `lean` selects the riding pose (hysteresis prevents flicker); the simulated `steerAngle` selects the front wheel
(visible opposite lock); speed and falls select start crouch and down. Rear-wheel slides show as heading vs travel
direction plus dust/gravel driven by `alphaR`, wheelspin, `sliding`, falls, contacts and fence impacts.

Rider scale: sprites are baked at 17 px/m (640x512) and 13 px/m (512x384). The layout uses 7.75 and 6.2 px/m, so riders
are drawn about **2.2x / 2.1x** their physical size (G1 used 1.8x). Collision geometry and gate positions are
unchanged; sprite offsets and effects (dust, marks) are anchored to the drawn wheels. **Decision for you**: is this size right?

Stadium: `stadiums/classic.lua` is a pure-data art spec (palette, fictional sponsors, stands, crowd, floodlights, tower,
looks); `src/render/stadium.lua` is generic. A second stadium in G4 is a second spec. The track boundary (kerb, air fence,
surface edges) is drawn straight from the simulation's `Track` geometry.

## 3. In the prototype / not yet

In: four distinguishable riders; 9 poses (straight, entry, corner, deep corner, slide, recover, counter-steer, start crouch,
down); steer levels; baked shadows; Classic stadium (textured raked dirt with grooves and a polished line, kerb blocks, air
fence, ad boards with fictional sponsors, two tiered grandstands with roofs and a crowd, floodlight towers, referee tower,
start machine and chequered line); pooled dust/gravel/clod/spark particles, tyre marks, wear layer that persists across
heats, restrained crash shake; floodlit variant; new HUD (position cards, gantry, flags, banners); both resolutions.

Not yet (G2-B): a proper fallen rider *separate* from the bike (the current "down" pose is the bike on its side with the
rider tucked), remount animation, clutch-launch pose, separate wheelie/front-lift, animated flags/crowd/pit crew, entrance
tunnels, pits with parked bikes, the new heat-result / standings / final screens (still G1 plain text), restyled referee
decisions for every code, fit-scaling mode for odd window sizes, a second typeface for big numerals, performance
measurements and the browser run. G2-A did not add shaders; the only blend-mode tricks are multiply/add (floodlit look).

## 4. HUD and race presentation (proposal)

Top bar: heat and race clock on the left, four position cards ordered by race position (helmet chip with position, name,
lap n/4, cumulative points, time penalty), profile chip on the right. Infield: start gantry with real lamps and status text,
referee banner in the middle of the infield (large, outlined, colour per decision), chequered and yellow flags that wave.
The old infield leaderboard is gone, its job moved to the cards. Tags above riders are small helmet-colour plates with a
pointer. The controls hint stays in the bottom bar. Developer telemetry is separate and hidden in `--clean`.
Type is the existing original 5x7 pixel font with an outlined variant; no third-party fonts yet.

## 5. Production plan (G2-B) after approval

1. Rider art pass from your feedback (proportions, colours, helmet design, kit) and the complete animation set, including
   a separate fallen rider, remount, launch.
2. Stadium completion: pits with parked bikes and crew, entrance tunnels, referee tower detail, flags and crowd motion,
   sponsor boards at the bends, tidy corners at 512x384.
3. Lighting pass: daytime default with sun shadows; floodlit variant with light pools, restrained glow, quality fallback.
4. Race presentation: results, standings, final screens in the same language; false start / tape / warning / exclusion /
   restart visuals; last-lap and chequered sequence.
5. Scaling: integer scaling plus an aspect-correct "fit" mode with sharp filtering for non-integer windows/fullscreen.
6. Performance (frame time at both resolutions, bounded particles), browser smoke test for the new assets/blend modes,
   asset provenance and regeneration notes, final validation checklist (G2-C).

## 6. Verified so far (G2-A)

Two different levels of evidence existed at the G2-A review; they are kept apart here on purpose.

| Commit | What was run | Result |
|---|---|---|
| `e43d3d4` G2-A prototype | **Full `make check`**, as recorded in the original G2-A report (luacheck, tests on LuaJIT and Lua 5.1, headless simulations, smoke self-test, quick real-app smoke set) | 0 lint warnings; 188 tests pass on LuaJIT 2.1 and on Lua 5.1 (179 G1 + 9 new asset/stadium tests); all heats and competitions finish; smoke OK |
| `fd49bdc` G2-A final lighting tweak | **Only targeted tests** at the time (asset/stadium tests and a capture), as the G2-A review pointed out; the full check was **not** re-run on this commit then | n/a |
| `fd49bdc` (re-verified during G2-B) | **Full `make check`** on a clean checkout of exactly that commit (`git worktree add --detach`, Linux aarch64 sandbox, 7 min 24 s) | luacheck 0 warnings in 79 files; 188/188 on LuaJIT and 188/188 on Lua 5.1; 12 AI heats per profile all finished (Arcade 57.1 s average, Simulation 63.2 s: the 12-heat sample, see `docs/G2-ACCEPTANCE.md` section 2), 3x2 competitions per profile finished; smoke self-test OK and all 6 quick-set smoke runs reported `[smoke] OK` |

The Draft PR (#2) was opened for G2 after the review, so CI now validates every push to `g2-visuals`; before that,
pushes to this branch ran no CI (the workflow triggers on pull requests and on pushes to `main` only).
Browser, native macOS and performance were not part of the G2-A evidence (see `docs/g2b/` for G2-B measurements).

## 7. Known limitations of the prototype

- Riders are dark overall (black leathers/frame, coloured jacket and helmet); readability of the *rider* vs the *bike* at
  1:1 is acceptable but the jacket/helmet separation is the first thing I would tune with your feedback.
- The "down" pose is a stand-in. Crash frames read as a pile-up, not yet as a rider lying beside a bike.
- Heading is quantised to 7.5 degrees; a slow slide shows a one-step jump now and then (can add 64 headings if you dislike it).
- The floodlit variant is a lighting evaluation and is still restrained (no bloom pass, only glow sprites); it will be refined in G2-B.
- Not run: browser, native macOS, gamepads, performance measurement. Everything here was captured and tested in a headless
  Linux sandbox (software GL).

## 8. Provenance and regeneration

Everything is original and generated: sprites by `tools/art/` (model, palette, renderer, packer), stadium art procedurally
from `stadiums/classic.lua`, fonts the project's own 5x7 pixel font. No third-party images, fonts or code were added.
Sponsors on boards are fictional. Regenerate the atlases (about 15 s, deterministic): `luajit tools/art/bake.lua`
(`m`/`s` for one size). Preview poses without baking: `luajit tools/art/preview.lua out.png red 4 17 "0,90,180" "1,4,7"`.
The baked PNG atlases and their metadata are checked in (`assets/sprites/`), `tests/test_assets.lua` pins their format.
