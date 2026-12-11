# G2-B review package

Branch `g2-visuals`, PR #2 (squash-merged 2026-12-11, `b6edd78`; G3 not started). Native macOS acceptance was given by the owner on
2026-12-11 for runtime HEAD `e80416a` (A1 to A4 PASS): see [../G2-ACCEPTANCE.md](../G2-ACCEPTANCE.md), which also holds the final
limitations and the deterministic comparison with G1. The checklist at the end of this page is kept as the record of what was run.

## What changed since G2-A

| Area | Summary | Details |
|---|---|---|
| Riders and bikes | 64 bike headings, light jacket / coloured helmet / dark leathers / selective outlines, extended left leg in slides, team-colour tank and mudguard, 11 riding poses (start, launch, lift, remount added), 4 separate wreck sprites, 9 separate fallen-rider figures | [ASSETS.md](ASSETS.md) |
| Fallen rider and wreck | The rider leaves the bike, tumbles, slides, lies, kneels, stands and runs back (render only, own RNG, kept on the surface); the bike lies as its own sprite. `src/render/fallen.lua`, `tests/test_fallen.lua` | ASSETS.md |
| Stadium | New layout (covered main stand, press box, terrace, pits with parked bikes, maintenance yard, entrance plaza, scoreboard, referee tower, infield "SPEEDWAY '96"), animated crowd, natural surface | [STADIUM.md](STADIUM.md) |
| Lighting | Day depth gradient, floodlit night with pools per tower, shadows per tower on the sprites, riders readable everywhere | STADIUM.md |
| HUD and screens | Position cards, big race clock, lap board, YOU / P1..P4 badge, tag declutter, banner for every referee decision, GO / FINAL LAP / chequered / pause banners, animated heat result, standings, final results with podium | [HUD.md](HUD.md) |
| Effects | Soft dithered dust puffs, gravel pairs that land and stay on the surface, bounded pool (900) | effects.lua |
| Scaling | Sharp-bilinear presentation shader; whole-number or fit scale (F9, `--scale=fit`), unit-tested maths | README |
| Tools | `tools/capture.sh` (shot, seq, gif), `tools/perf.lua`, `tools/web/browser-smoke.js`, `tools/art/headings_eval.lua` | |

G1 gameplay, physics, AI, rules and input are untouched (the frozen contracts, deterministic baselines and the AI heat /
competition simulations are bit-for-bit identical to G1: `src/sim`, `src/ai`, `src/app`, `src/comp`, `src/core`, `src/input`,
`config/` and `tracks/` are byte-identical to main). The 12-heat gate in `make check` reports Arcade 57.1 s and Simulation
63.2 s; the same code reports 63.5 / 63.6 s over 100 / 40 heats, so these are sample sizes, not a change
(see [../G2-ACCEPTANCE.md](../G2-ACCEPTANCE.md) section 2).

## Screenshots (in-engine, Xvfb software GL; `docs/g2b/final/`)

| | 640x512 | 512x384 |
|---|---|---|
| Day | `race-day-640x512.png` | `race-day-512x384.png` |
| Night | `race-night-640x512.png` | `race-night-512x384.png` |
| Before (G1) and after | `before-after-640x512.png` | `before-after-512x384.png` |

Also `start-640x512.png`, `crash-640x512.png`; stadium detail shots in `docs/g2b/stadium/`; HUD states, every referee
banner and the result / standings / final screens at both resolutions in `docs/g2b/hud/`.

## Animation (GIFs, cropped and enlarged 3x)

| Clip | File |
|---|---|
| Start (gate release, clutch launch) | `anim-start.gif` |
| Slide through a bend | `anim-slide.gif` |
| Overtake at night (blue passes white on the top straight) | `anim-overtake-night.gif` |
| Crash: separate wreck and fallen rider | `anim-crash.gif` |
| Result screen reveal | `docs/g2b/hud/` |

## Performance (`love . --dev --clean --perf=300 --ffwd=1000 --humans=0 --profile=arcade --seed=3`)

Linux aarch64 sandbox, Xvfb with **software** GL, so GPU cost is unrepresentative; CPU numbers are an upper bound on a
slow machine. 300 frames, each advances two 120 Hz ticks. Final merged HEAD:

| Resolution, look | Update avg / p95 ms | Draw submit avg ms | Frame avg / p95 ms | Draw calls | Texture MB | Build (stadium + effects) |
|---|---|---|---|---|---|---|
| 640x512 day | 5.30 / 10.69 | 3.60 | 12.37 / 17.12 | 179 | 32.9 | 247 ms |
| 640x512 night | 4.67 / 9.68 | 4.06 | 12.11 / 17.12 | 181 | 34.1 | 271 ms |
| 512x384 day | 5.96 / 13.82 | 3.90 | 12.95 / 22.15 | 183 | 19.9 | 290 ms |
| 512x384 night | 5.05 / 11.03 | 3.82 | 11.73 / 18.32 | 185 | 20.7 | 283 ms |

Lua memory 2.2 MB at start, 5 MB peak, 3.1 MB at the end; particles pool is capped at 900 (about 350 in flight in this scene).
Sprite atlas load 72 to 134 ms. An earlier quiet-machine run of the production build measured update 2.75 ms, frame 7.4 ms;
the sandbox was noisier for the final runs, so the same-session comparison is what counts: the pre-merge commit
`19f0d7c` measured 12.3 to 14.6 ms per frame and the merged HEAD 12.5 to 13.7 ms (the merges added no measurable cost).
Simulation alone: 12 heats take 2.3 s on LuaJIT and 9.3 s on Lua 5.1 (about 4x), the browser has no JIT.

Browser: see [../browser.md](../browser.md) (G2-B re-check).

## Validation

| Check | Result |
|---|---|
| Full `make check` on the merged HEAD `a14adff` | pass: luacheck 0 warnings in 107 files; 256 / 256 tests on LuaJIT and on Lua 5.1; 12 AI heats per profile all finished; competitions finished; smoke self-test and the quick real-app smoke set OK |
| CI on PR #2 at `a14adff` | lint, luajit, lua51 and smoke 1 to 6: pass |
| G2-A evidence wording | corrected in `docs/G2-PLAN.md` section 6 (full check at `fd49bdc` run later; tests only at the time of the tweak) |

The final commit of this branch is the one CI must be green on; the commit that adds these documents is re-checked
before the PR is handed over.

## Known limitations (honest list)

- Software-GL measurements only. **No numerical native (macOS) performance result is claimed**: the owner judged smoothness by eye.
- Browser feasibility is verified (boots, plays, shaders compile), but **a stable 60 FPS on real browser hardware is not established**
  (software GL, 34 to 60 FPS depending on sandbox load).
- **Physical controller acceptance is open** (keyboard and the scripted/router tests only); no real audio in the browser.
- Four riders stacked on the grid are still a busy cluster; tags fall back to markers there.
- At 512x384 the stands are shallow (about 31 px), so boards and entrance text are dropped.
- Crowd animation is subtle at 1x (people are a few pixels); the wave and flags are the visible part.
- Practice mode (`--practice`): visual parity with the race view (animated stadium layer, lighting) remains an open polish item.
- Classic-specific HUD layout: the infield zones assume the Classic oval; adapting `zones()` for other tracks belongs to G4.
- All human badges are gold; they are told apart by the text `P1`..`P4`.

## Native macOS acceptance checklist (owner)

Run `love .` from the repository on your Mac (LÖVE 11.5). Mark each line pass / fail.

1. Launch at default settings: window opens at 640x512 logical, sharp pixels, no blur. Press F9: sharp at fit scale too.
2. `love . --res=512x384`: same checks; stands, HUD and tags readable.
3. Resize the window and go fullscreen (F11): picture stays centred and sharp, scanlines only at whole-number scales.
4. `love . --look=night`: floodlit look; every rider readable all around the track; shadows from the towers visible.
5. Heat start with one human (`--humans=1`): gate, countdown, GO!, clutch launch pose; top HUD cards and the YOU badge are clear.
6. Ride a lap: riders turn smoothly through headings, slide pose shows the extended left leg, dust and gravel look soft and never hide a rider.
7. Cause or watch a crash (`--humans=0` and wait, or ride into the fence): the fallen rider and the bike are separate, the rider gets up and runs back; the CRASH banner appears.
8. Check referee banners (warning, false start, exclusion, restart) are complete and readable.
9. Finish a heat: heat result, standings and final screens animate; input latching still prevents skipping by a held A button.
10. Frame rate feels steady at 60 on your machine; note the machine and macOS version.
11. Optional: two or more humans (`--humans=4`): `P1`..`P4` badges and tags are distinguishable.

Result: recorded in [../G2-ACCEPTANCE.md](../G2-ACCEPTANCE.md).
