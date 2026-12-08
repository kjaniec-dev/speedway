# Browser feasibility (G0 smoke test)

**Result: the G0 build runs in a browser via love.js.** This is a feasibility check,
not browser acceptance: it ran in headless Chromium with a software GPU, so it says
nothing about real-world performance or audio.

## How it was built

- love.js from `github.com/Davidobot/love.js`, pinned to commit
  `c4f04e185033a7c9fbefa9be3bec88c41a90421b` (2024-05-13). Its prebuilt `love.wasm`
  is **LÖVE 11.5**, the same version as desktop. Do not use the npm package `love.js`:
  it is still 11.4 (last published 2022).
- `make web` → `build/web` (compatibility build, no threads) and `build/web-threads`
  (pthreads; needs `Cross-Origin-Opener-Policy: same-origin` and
  `Cross-Origin-Embedder-Policy: require-corp`).
- `node tools/web/serve.js build/web 8080` serves either build with those headers.

## What was verified (2026-12-08)

Environment: HeadlessChrome 159, WebGL via ANGLE + SwiftShader (software rendering).

| Check | Result |
|---|---|
| Boots and renders the stadium, HUD and bike (compat build) | ✅ screenshot taken |
| Boots (threaded build with COOP/COEP) | ✅ simulation ticking |
| 120 Hz fixed-step simulation advances; reported 60 FPS | ✅ console heartbeat |
| Keyboard input reaches the game (throttle key → bike moves) | ✅ speed 0 → 8.6 m/s |
| Post-processing shader compiles under WebGL | ✅ no shader error |
| Pure-Lua simulation in PUC Lua (no LuaJIT in the browser) | ✅ tests also pass on Lua 5.1 |

## Limitations and rules found

- **No LuaJIT in the browser.** The simulation runs on the interpreter; keep it light.
  Measured on desktop PUC Lua 5.1: 4 riders driven by test bots cost about 7 ms of CPU
  per simulated second (~0.7% of one core). WebAssembly will be slower, but the margin
  is large. Re-measure with the real G1 AI.
- **WebGL1 cannot repeat non-power-of-two textures.** A 96×96 repeated noise texture
  produced streaks. Rule: repeated textures must be 2^n × 2^n.
- **Shaders must be strict GLSL ES** (explicit float literals, no implicit
  int→float conversions).
- **Compat build:** the love.js README warns of "dodgy audio" without threads; there is
  no audio in G0, so this is untested. **Threaded build:** needs COOP/COEP headers from
  whatever hosts it (the company framework).
- **Audio** will need a user gesture before it starts (browser autoplay policy).
- **Persistence** maps to IndexedDB (untested; there is no persistence in G0).
- **Gamepads** go through the browser Gamepad API (untested).
- **Window sizing:** the page owns the canvas size, so `Screen.fitWindow` does nothing
  on the Web.
- **love.js has effectively one maintainer.** The Lua↔JavaScript bridge to the future
  company framework is the main unknown, deferred to G6.

## Determinism note

Official LuaJIT 2.1, LuaJIT's interpreter and PUC Lua 5.1 produced identical
simulation results in our tests. The **OpenResty LuaJIT fork** (Ubuntu's arm64
`luajit` package) gave different results with its JIT on, and failed with a spurious
runtime error. Use official LuaJIT for tests and tooling. LÖVE's own bundled LuaJIT on
macOS and Windows is the official one.
