# G2 Visuals: closeout and acceptance record

**G2 is CLOSED.** PR #2 was squash-merged into `main` on 2026-12-11 with the owner's explicit authorization, at the exact reviewed
head `66c0b96cbe44aead76b8a0ddd9a794844ce374b9` (merge commit `b6edd78d611ae1e65a389bc0bebf6b99c8d65b75`; its tree is identical to
the tree of `66c0b96`). See section 7. G3 not started.

## 1. Owner acceptance (native macOS)

Exact statement, 2026-12-11:

> "G2 A1–A4 PASS. Akceptuję natywnie grafikę i grywalność na Macu."

| Scenario | Accepted |
|---|---|
| A1 | normal gameplay, rider visuals, animations, effects, HUD and results |
| A2 | night racing, lighting, rider readability and perceived smoothness |
| A3 | 512x384 resolution, scaling and fullscreen presentation |
| A4 | AI observation, sliding, overtaking and crash presentation |

Accepted runtime HEAD: `e80416ac11f766346cc2a331d73a80880f19861f`. The closeout commit(s) after it change **documentation only**
(`git diff --stat e80416a..HEAD` touches `docs/` and nothing else), so no new native session is needed. If runtime code changes
later, a new native session is.

What the acceptance does **not** cover is in section 5.

## 2. Simulation evidence discrepancy (G1 63.6 s vs G2 REVIEW.md 63.2 s)

**Conclusion: no change in simulation behaviour between G1 and G2 (controlled comparison below). The G2 documents compared two
different sample sizes (12 heats vs the 40-heat default); see the clarification in section 7 about what this does and does not
explain. Nothing was retuned.**

### Method

Two clean `git worktree`s, same machine, same interpreter, same commands, no arguments changed:

- G1: `164e0d4` (PR #1 squash merge, the accepted G1).
- G2: `e80416a` (accepted runtime HEAD).
- Interpreters: official LuaJIT 2.1 (built from source; the distribution's OpenResty LuaJIT miscompiles the simulation on arm64 and is not used) and PUC Lua 5.1.
- Track `classic`, difficulty 0.5, seed 1 (heatsim) / seeds 1..N (compsim), mixed field (technician / aggressive / inside / outside).

### Code identity

`diff -rq` of G1 against G2 over `src/sim`, `src/ai`, `src/app`, `src/comp`, `src/core`, `src/input`, `config/`, `tracks/`: **no
differences**. G2 only adds and changes `src/render`, `src/game.lua`, `src/practice.lua`, `src/platform/screen.lua`, `src/dev`,
`main.lua`, `stadiums/`, assets, tests, tools and docs.

### Output identity (not just averages)

| Command (run in both trees, LuaJIT) | Result |
|---|---|
| `tools/heatsim.lua 12 all mixed` | full output identical (every per-slot, per-gate, lap-time and referee line) |
| `tools/heatsim.lua 100 all mixed` | identical |
| `tools/heatsim.lua 200 all mixed` | identical |
| `tools/compsim.lua 3 2 all` | identical |
| `tools/compsim.lua 30 4 all` | identical |
| `tools/simrun.lua 2` | identical |

Tick-level proof: a script (`trace` below) plays full 4-heat AI competitions through `Session`, folds `World.snapshot`
(every rider's position, velocity, heading, yaw rate, steering, throttle, laps, distance, fall state, revs, wobble, plus the
world tick and **the simulation RNG state**) and the AI actions of **every tick** into one hash, for both profiles and seeds 1 to 6
(about 29,000 to 39,000 ticks each, 12 competitions in all):

| | LuaJIT G1 | LuaJIT G2 | Lua 5.1 G1 | Lua 5.1 G2 |
|---|---|---|---|---|
| 12 per-competition hashes, tick counts, final points | A | A | B | B |

with **A = B** as well: G1 and G2 are bit-for-bit identical per tick, and LuaJIT and Lua 5.1 agree with each other.
Because the RNG state is in the hash, a rendering draw that consumed the simulation RNG would show up here. Script:
`docs/g2-determinism-trace.lua <repo-root> 6` (kept under `docs/`, not part of the game or its test suite; compare its output
between two worktrees).

### Where 63.6 s and 63.2 s come from

Both are real outputs of `tools/heatsim.lua <N> simulation mixed`; only N differs, and **they are identical in G1 and G2**:

| N (heats) | G1 `164e0d4` | G2 `e80416a` |
|---|---|---|
| 12 (the `make check` gate) | 63.2 s | 63.2 s |
| 20 | 63.2 s | 63.2 s |
| **40 (the tool's default)** | **63.6 s** | **63.6 s** |
| 100 | 63.5 s | 63.5 s |
| 200 | 63.5 s | 63.5 s |

Arcade: 57.1 s at 12 and 40 heats in both trees (57.2 s at 100, 57.1 s at 200). Full competitions (30 x 4 heats): Arcade 57.1 s,
Simulation 64.1 s in both trees; the `make compsim` default (20 x 4): Arcade 57.1 s, Simulation 64.4 s.

The figure "63.6 s" is not written in any repository document (the G1 acceptance record says 63.5 s, the 200-heat investigation).
It is reproduced here by the default 40-heat run (but see section 7: this does not conclusively explain the historical
observation). The error in the G2 documents was which quoted the 12-heat gate value (63.2 s) as if it were the
G1 figure ("as in G1 and G2-A"). The claim "unchanged" was right, the comparison basis was not stated. `docs/g2b/REVIEW.md` and
`docs/G2-PLAN.md` are corrected to say which sample each number comes from.

## 3. Full diff against main: audit

Scope: 156 files, +14,952 / -690 (93 under `docs/`, 31 in `src/render/`, 8 in `tools/art/`, 5 assets, 7 test files). Only
`src/game.lua`, `src/practice.lua`, `src/platform/screen.lua`, `src/dev/overlay.lua` and `src/render/*` among existing code
files changed. **No existing test file was edited**: the only change in `tests/` is five registrations in `tests/run.lua` and
five new test files (assets, fallen, screen, stadium, HUD), so no G1 test was weakened.

| Area | Finding |
|---|---|
| Simulation and rendering separation | Verified. Everything the simulation needs (`src/sim`, `ai`, `app`, `comp`, `core`) is byte-identical to main and has no `love.*` or `src.render` reference. The only `love.*` use outside render is `src/input/devices.lua` (G1, unchanged). Rendering reads the world; the dev-only exceptions are listed under "Dev hooks". |
| Gameplay and deterministic contract | Verified by section 2: bit-identical per tick on both interpreters; the pinned baselines in `tests/test_baseline.lua` are untouched and pass. |
| Visual RNG vs simulation RNG | Verified. No `math.random` and no `src.core.rng` in `src/render`, `game.lua` or `practice.lua`. Effects use `love.math.newRandomGenerator(1234)` (own instance, not the global generator), the stadium and fallen-rider art use `src/render/stadium/rng.lua` (pure LCG), all seeded from constants. The per-tick hash above includes the simulation RNG state and matches G1. |
| Bounded resources | Verified. Particle pool fixed at 900 (`MAXP`, spawn returns when full, swap-remove keeps it dense); tyre-mark stamps capped (24) per frame; one fallen-body record per rider; sprite quads are created once per frame index and cached; stadium, lighting, backdrop canvases are built when a resolution/look is (re)built (`rebuildCanvases`) and backdrops are cached per size. Nothing allocates GPU objects per frame. Measured: 900-slot pool, about 350 live in a busy scene; 2.2 MB Lua at start, 5 MB peak (`docs/g2b/REVIEW.md`). |
| Asset provenance, reproducibility | Verified. All art is original and generated (`docs/g2b/ASSETS.md`: no third-party images, fonts, models or code). `luajit tools/art/bake.lua` re-run on a clean checkout of `e80416a` reproduced all five checked-in files **byte for byte** (SHA-256 of both `.lua` metadata files and all three PNG pages; ImageMagick was installed for the lossless recompression step, without it the pixels are the same and the files larger). |
| Shader and browser portability | Verified by reading. One shader only (`src/render/post.lua`): GLSL ES style, explicit float literals, no derivatives, no loops, no `#version`; compile failure is caught (`pcall`) and the game runs unshaded. Lighting and effects use canvases, blend modes and meshes (`newMesh` static triangles/fan), no other shader. Every repeating texture is a power of two (128 or 256), the WebGL1 rule from `docs/browser.md`. A grep finds no threads, `io`, `ffi`, `os.execute` or mesh/shader features beyond the above in `src` outside `src/dev`. Browser boot, play and shader compile were re-checked in G2-B (`docs/browser.md`). |
| G1 lifecycle fixes (P1-01, P1-02, router latch, restart rules) | Preserved. `src/input/router.lua`, `src/app/session.lua`, and all lifecycle code are untouched; the diff of `game.lua` contains no change to `startedHeat`, `newSession` arming, pause handling or the latch (it adds only render state, dev hooks and `effects:clear(true)`). `tests/test_router.lua`, `test_carryover.lua`, `test_lifecycle.lua`, `test_session.lua` unchanged and green. |
| Dev hooks | `--fallat` (`crash.fall`, the one place that can alter a simulation), `SPEEDWAY_HUD_FAKE`, `SPEEDWAY_SCREENTIME`, `--seq`, `--perf`, `--window` are all gated on `dev` (`fallAt = dev and args.fallat`, `if self.dev then ...`), i.e. unreachable in the arcade build. Note: `require("tools.perf")` fails if `--dev --perf` is used on the packaged `.love` (tools are not packaged); harmless, dev only. |

Findings that need action: none. Observations: the `--perf`/packaged-`.love` note above, and `Screen.finish` switches the canvas
filter to linear when the shader is present, which is intended (sharp-bilinear) and covered by `tests/test_screen.lua`.

## 4. Verification

| Check | Result |
|---|---|
| Full `make check` on a clean worktree of `e80416a` (Linux aarch64 sandbox, exit 0) | luacheck 0 warnings in 107 files; 256/256 tests on LuaJIT 2.1 and on Lua 5.1; 12 AI heats per profile all finished (57.1 s / 63.2 s); 3x2 competitions finished; smoke self-test OK and the 6 real-app smoke runs OK |
| CI on PR #2 at `e80416a` | lint, luajit, lua51, smoke 1 to 6: pass |
| CI on the closeout commit | recorded in the PR #2 description and the review report below (a commit cannot contain its own CI result) |

## 5. Remaining limitations (accurate, not softened)

- **Browser:** feasibility is verified (boots, plays, shaders compile, input works). **A stable 60 FPS on real browser
  hardware is not established**: measurements are headless Chromium with SwiftShader (software GL) and varied from 34 to 60 FPS
  with sandbox load (`docs/browser.md`).
- **Physical controllers:** acceptance is still open. G2 was accepted with keyboard play on the Mac; gamepads, the disconnect
  flow and 2 to 4 local players on real pads were not exercised.
- **Native performance:** the owner judged smoothness by eye on macOS (A2). **No numerical native performance result is
  claimed**; the only numbers are software-GL sandbox figures in `docs/g2b/REVIEW.md`.
- **Classic-specific HUD layout:** the infield zones assume the Classic oval; adapting them to other stadiums belongs to G4.
- **Practice mode (`--practice`):** visual parity with the race view (animated stadium layer, lighting) is an open polish item.
- Unchanged from G1 and still deferred to G4: starting-gate, racing-line and AI balance findings (`docs/G1-ACCEPTANCE.md`).
- Smaller visual notes (stacked grid cluster, shallow stands at 512x384, subtle crowd at 1x, gold P1 to P4 badges) are listed in
  `docs/g2b/REVIEW.md` and were not objected to in A1 to A4.

No unnecessary visual changes were made in the closeout, and no simulation, physics or AI parameter was touched.

## 6. Final independent-review report

- **Accepted runtime HEAD:** `e80416ac11f766346cc2a331d73a80880f19861f` (owner native macOS, A1 to A4 PASS). The closeout commit
  on top changes `docs/` only; its exact SHA and CI result are in the PR #2 description.
- **Scope vs main:** 156 files, +14,952 / -690 before this closeout. Runtime code changed only in `src/render/*`,
  `src/game.lua`, `src/practice.lua`, `src/platform/screen.lua`, `src/dev/overlay.lua`, `main.lua`; additions: `src/render/stadium/*`,
  `src/dev/hudfake.lua`, `stadiums/classic.lua`, `assets/sprites/*`, `tools/art`, `tools/capture.sh`, `tools/perf.lua`,
  `tools/web/browser-smoke.js`, five new test files. `src/sim`, `ai`, `app`, `comp`, `core`, `input`, `config/`, `tracks/` and every
  pre-existing test: untouched.
- **Determinism:** G1 `164e0d4` vs G2 `e80416a`, identical per-tick hash (world snapshot, AI actions, simulation RNG state) for 12 full
  competitions on LuaJIT and Lua 5.1; identical full output of heatsim 12/100/200, compsim 3x2 and 30x4, simrun. The 63.6 vs 63.2 s
  difference is the heat count (40 vs 12), not behaviour (section 2). No physics or AI was retuned.
- **Verification:** full `make check` on a clean `e80416a` worktree passed; CI on PR #2 at `e80416a` green (9 jobs).
- **Audit:** section 3, no findings requiring action.
- **Open:** section 5 (browser 60 FPS on real hardware, physical controllers, no numeric native performance, Classic HUD
  layout to G4, practice-mode visual parity).
- **Not done, by instruction:** no merge, no G3, no new native session.

## 7. Closure (2026-12-11)

Independent review: approved, no blocking findings (PR open and mergeable at `66c0b96`, CI run 48773007433 successful, changes after the
accepted runtime HEAD documentation-only, no changes to simulation, AI, session, competition, core, input, configuration or tracks;
the trace implementation and the relevant `game.lua` changes were inspected). The owner authorized a squash merge at exactly that head.

| Step | Result |
|---|---|
| Remote head and CI verified before merging | `g2-visuals` = `66c0b96`; CI 9 of 9 jobs green |
| Merge | PR #2 marked ready, squash-merged with the expected head enforced: merge commit `b6edd78d611ae1e65a389bc0bebf6b99c8d65b75` |
| Merged tree | `main^{tree}` = `66c0b96^{tree}` = `03f67bb7e2f0cd8360096c58dd0231e180e47506` |
| Local `main` | fast-forwarded to `b6edd78` |
| Post-merge CI on `b6edd78` (run 48870063335) | success, 9 of 9 jobs (lint, luajit, lua51, smoke 1 to 6) |

No runtime change was made after `e80416a`; no further native acceptance is requested; G3 is not started.

### Two evidence clarifications (non-blocking)

1. **The 63.6 s figure.** The historical native macOS G1 log reported 63.6 s for **12 heats**. The sample-size experiment in section 2
   reproduces 63.6 s at **40 heats** in the Linux sandbox, but it **does not conclusively explain** that historical macOS observation
   (the same 12-heat run gives 63.2 s here). The controlled G1/G2 comparisons (same interpreter, seeds, profile, track, difficulty and
   commands) nevertheless show **no regression**: identical outputs and identical per-tick hashes.
2. **Scope of the deterministic trace.** `docs/g2-determinism-trace.lua` exercises the pure `Session` **without rendering**. It
   establishes headless deterministic equivalence between G1 and G2. Rendering isolation (no visual use of the simulation RNG, no
   write-back into the world) is supported separately by code inspection (section 3) and by the application tests and smoke runs,
   not by the trace.

### Preserved, unchanged

All limitations of section 5 stand: browser 60 FPS on real hardware not established, physical controller acceptance open, no numerical
native performance claimed, Classic-specific HUD layout adaptation (G4), practice-mode visual parity open. The G1 findings deferred
to G4 (starting gate, racing line, AI balance; `docs/G1-ACCEPTANCE.md`) remain deferred.
