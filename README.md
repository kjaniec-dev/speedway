# Speedway

Arcade 2D motorcycle speedway racing for a company arcade machine. Lua + LÖVE 11.5.
Authoritative brief and roadmap: [`docs/BRIEF.md`](docs/BRIEF.md).
Current milestone: **G1 — racing and rules** (plan: [`docs/G1-PLAN.md`](docs/G1-PLAN.md), results and acceptance checklist: [`docs/G1-ACCEPTANCE.md`](docs/G1-ACCEPTANCE.md)).
G0 handling prototype accepted: [`docs/G0-ACCEPTANCE.md`](docs/G0-ACCEPTANCE.md), tag `g0`.

## Run

```sh
brew install --cask love   # macOS; Windows: install LÖVE 11.5 from love2d.org
love . --dev               # a full 4-heat Mini Cup, you vs 3 AI riders, with dev tools
love .                     # the same as the arcade build exposes it (no dev tools)
```

`make run ARGS="..."` and `make play ARGS="..."` are shortcuts for the two commands above.

### Races and competitions

| What | Command |
|---|---|
| Single race (1 heat) | `love . --heats=1` |
| Mini Cup, 4 heats (default) | `love .` |
| Grand Prix 8 / Championship 12 | `love . --heats=gp` / `--heats=championship` |
| Any length 1-15 | `love . --heats=7` |
| Simulation rules | `love . --profile=simulation` |
| AI difficulty | `--difficulty=easy\|medium\|hard` (or 0..1) |
| Equal points: tie-break by wins | `--tiebreak` |
| Two humans (P1 + P2), AI fills the rest | `love . --humans=2` |
| Four humans | `love . --humans=4` |
| Humans in slots 1 and 3 only | `love . --humans=1,3` |
| Watch the AI race (no humans) | `love . --humans=0` |
| Solo handling practice (G0 prototype) | `love . --practice` (`--autopilot` = test driver rides) |

Other options: `--seed=N` (start delays and AI form), `--res=512x384`, `--slide=natural|assisted|hybrid`,
`--fullscreen`, `--look=night` (floodlit variant), `--scale=fit` (largest aspect-correct scale
instead of whole-number scales; sharp at any window size).

### Controls (joystick + 2 buttons per player)

| Player | Steer | A | B |
|---|---|---|---|
| P1 | arrows | Z (also LCtrl, Space) | X (also LAlt, LShift) |
| P2 | W A S D | G | H |
| P3 | I J K L | N | M |
| P4 | numpad 8 4 5 6 | numpad 1 | numpad 2 |
| any player | d-pad / left stick of "their" gamepad (1st, 2nd, ... pad connected) | A | B or X |

Bindings live in `config/bindings.lua` (no key may be bound twice; a test checks it). Keyboards can only
report a limited number of simultaneous keys ("ghosting"): with 3-4 players on one keyboard some
combinations may not register. That is a hardware limit, not a game bug; use gamepads for 3-4 players.

**Button B changes meaning at the start:**

- *Before the tape rises*: B is the **clutch**. Hold **B + A** to rev (legal, the bike does not move) and
  **release B as the tape rises**. Good revs (the sweet spot) plus a quick release give the best launch.
- *In Arcade*, holding **A alone** (without ever touching B) is an automatic clutch with an average launch,
  and pressing A only after the tape rises also works.
- *In Simulation*, A alone before the tape moves the bike: that is a false start.
- *While racing*, B is **slide / weight shift**. It only works once the clutch has been released and
  0.6 s have passed, so a bounce on the button cannot throw you sideways at the launch. Still holding B
  after the launch? In Simulation the bike stays on the clutch; in Arcade the clutch frees itself after 0.5 s.

There are no brakes: lift off the throttle to slow down, and slide sideways to scrub speed.

Esc quits, F11 / Alt+Enter toggles fullscreen, F9 toggles whole-number / fit scaling. On the result screens press **A** (any player) to continue.
If the window loses focus the heat pauses (press a button to resume); if a gamepad disconnects the heat
pauses until it is back, or **Enter** lets an AI rider take over.

Dev keys (`--dev` only): F1 telemetry (rider 1) · F2 tuning panel (`[` `]` select, `-` `=` adjust,
Shift x10, Backspace reset, F5 save to `config/tuning_<profile>.lua`) · F3 slow motion · F4 hand rider 1
to the AI · F6 switch profile (restarts the competition) · F7 slide mode · F8 resolution · F10 shader ·
P pause · `.` single step · R restart the competition. Practice also has F9 (save replay), F4 (autopilot).

## Rules in one screen

- 4 riders (slots), 4 laps, standing start behind a tape. Heat points 3-2-1-0, cumulative standings after
  every heat. Gate = (slot + heat) mod 4 so every rider uses every gate once in four heats; helmets
  (red, blue, white, yellow) belong to the rider, never to the gate. The tape is angled (inside gates start
  slightly further back) so the outside gates are not punished by the longer path.
- **Referee** (on-screen text): false start (first = warning + restart), tape contact, collisions judged on
  physical evidence (who moved into whom; unclear = RACING INCIDENT, no penalty), cutting the corner over
  the infield grass, riding the wrong way, serious crashes. Time penalties are added to the finishing
  time; exclusions score 0 and only apply to that heat, never to the competition.
- **Arcade**: contact costs speed and stability, falls recover in about 3 s, no stoppages, penalties are
  time penalties. **Simulation**: crashes are consequential, serious ones stop the heat (RACE STOPPED,
  restart), repeated false starts, tape contact, cutting and wrong way exclude, dangerous riding excludes.
- At most **2 restarts** per heat (false starts and stoppages share them). A third stoppage ends the heat
  and classifies it by distance. A heat times out after 180 s of racing. Details: `docs/G1-ACCEPTANCE.md`.

## Quality

```sh
make check      # luacheck + tests (LuaJIT and Lua 5.1) + headless sim + a few competitive heats + app smoke test (Xvfb)
make smoke      # the real app with a scripted player (FULL=1: every scenario)
make sim        # test-driver laps per racing line and profile (G0 handling)
make heatsim    # many 4-rider AI heats: wins by gate, line and personality, falls, referee
make compsim    # full AI competitions through the same session the game uses
love . --test # run the test suite inside LÖVE (no separate Lua needed)
luajit tools/replay.lua <replay file>   # replay a saved session headlessly (F9 saves one)
```

Use the official LuaJIT. The OpenResty fork shipped by Ubuntu on arm64 miscompiles
the simulation with its JIT on (see `docs/browser.md`).

## Layout

```
src/core     math, seeded RNG, serialization          (pure Lua)
src/sim      track, surface, bike physics, laps, world (pure Lua, no LÖVE: lint-enforced)
src/ai       race AI (racer), test line driver, headless harness (pure Lua)
src/comp     competition: gates, scoring, standings    (pure Lua)
src/app      session: competition + heats + AI         (pure Lua)
src/input    normalized actions + 4-player router (pure) + device reading
src/render   layout (pure), stadium, bikes, race view, screens, effects, pixel font, post shader
src/platform screen scaling
src/dev      telemetry/tuning overlay, tuning files    (dev builds only)
config       handling, rules, profiles, bindings, build flags
tracks       data-driven stadium definitions
tests        dependency-free test runner and suites
tools        check script, headless sim, replay, web build
```

Browser build: `make web`, then `node tools/web/serve.js build/web` (see `docs/browser.md`).
