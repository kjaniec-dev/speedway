# Speedway

Arcade 2D motorcycle speedway racing for a company arcade machine. Lua + LÖVE 11.5.
Authoritative brief and roadmap: [`docs/BRIEF.md`](docs/BRIEF.md).
Current milestone: **G1 — racing and rules** (plan: [`docs/G1-PLAN.md`](docs/G1-PLAN.md)).
G0 handling prototype accepted: [`docs/G0-ACCEPTANCE.md`](docs/G0-ACCEPTANCE.md), tag `g0`.

## Run

```sh
brew install --cask love   # macOS; Windows: install LÖVE 11.5 from love2d.org
make run                   # = love . --dev   (telemetry, tuning, debug keys)
make play                  # = love .         (what the arcade build exposes)
```

Options: `--res=512x384`, `--profile=simulation`, `--slide=natural|assisted|hybrid`,
`--autopilot` (test driver rides for you), `--fullscreen`.

## Controls (joystick + 2 buttons)

| Action | Player 1 keyboard | Gamepad |
|---|---|---|
| Steer | ← → | d-pad / left stick |
| A — throttle | Z (also LCtrl, Space) | A |
| B — slide / weight shift | X (also LAlt, LShift) | B or X |
| Reset to start | R | Back / Start |
| Fullscreen | F11 or Alt+Enter | |

There are no brakes: lift off the throttle to slow down, and slide sideways to scrub speed.

Dev keys (`--dev` only): F1 telemetry · F2 tuning panel (`[` `]` select, `-` `=` adjust,
Shift ×10, Backspace reset, F5 save to `config/tuning_<profile>.lua`) · F3 slow motion ·
F4 autopilot · F6 profile Arcade/Simulation · F7 slide mode · F8 resolution · F9 save
replay · F10 shader · P pause · N single step.

## Quality

```sh
make check    # luacheck + tests (LuaJIT and Lua 5.1) + headless simulation
make sim      # bot laps per racing line and profile
love . --test # run the test suite inside LÖVE (no separate Lua needed)
luajit tools/replay.lua <replay file>   # replay a saved session headlessly (F9 saves one)
```

Use the official LuaJIT. The OpenResty fork shipped by Ubuntu on arm64 miscompiles
the simulation with its JIT on (see `docs/browser.md`).

## Layout

```
src/core     math, seeded RNG, serialization          (pure Lua)
src/sim      track, surface, bike physics, laps, world (pure Lua, no LÖVE: lint-enforced)
src/ai       test line driver (G1 brings real AI)      (pure Lua)
src/input    normalized actions (pure) + device reading
src/render   layout (pure), stadium, bikes, effects, HUD, pixel font, post shader
src/platform screen scaling
src/dev      telemetry/tuning overlay, tuning files    (dev builds only)
config       handling parameters, profiles, bindings, build flags
tracks       data-driven stadium definitions
tests        dependency-free test runner and suites
tools        check script, headless sim, replay, web build
```

Browser build: `make web`, then `node tools/web/serve.js build/web` (see `docs/browser.md`).
