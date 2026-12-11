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
  company framework is the main unknown, deferred to G5.

## Determinism note

Official LuaJIT 2.1, LuaJIT's interpreter and PUC Lua 5.1 produced identical
simulation results in our tests. The **OpenResty LuaJIT fork** (Ubuntu's arm64
`luajit` package) gave different results with its JIT on, and failed with a spurious
runtime error. Use official LuaJIT for tests and tooling. LÖVE's own bundled LuaJIT on
macOS and Windows is the official one.

## G2-B re-check (2026-12-11, final G2-B build)

Same method (headless Chromium, ANGLE + SwiftShader software GL, compat build, `make web`, then
`NODE_PATH=<playwright-core> node tools/web/browser-smoke.js [seconds] [outdir]`). The tool serves `build/web`,
drives player 1 through the start, and records the game's `[web]` heartbeat every 2 s (fps, tick, state, particles).

| Build | Heartbeats | fps min / avg / max | Errors |
|---|---|---|---|
| G2-B production, quiet machine (before the stadium/HUD merge) | 20 | 58 / 59.9 / 60 | 1 harmless 404 |
| G2-B final (merged), same sandbox, busier | 20 | 34 / 49.3 / 60 | 1 harmless 404 |
| commit before the merge, same later session | 20 | 40 / 53.6 / 60 | 1 harmless 404 |

What this means: the new assets (64-heading atlas), the sharp-bilinear shader, particles (up to about 420 in flight),
the animated stadium, lighting and the new HUD all load and run in the browser with no shader or WebGL error. The
frame rate under software rendering depends on how busy the sandbox is: the pre-merge and merged builds measured
within noise of each other in the same session, and desktop frame cost was equal too (below). **It is not a measure of
real browser performance on a GPU and it is not browser acceptance**; audio and real input devices are untested.

Desktop frame cost, same session, Xvfb software GL, 300 frames, two 120 Hz ticks per frame (`--perf=300`):
pre-merge commit 12.3 to 14.6 ms per frame, merged HEAD 12.5 to 13.7 ms.

## G3 (S0 spikes, 2026-12-11): audio, persistence, focus

Full numbers, evidence files and fallbacks: `docs/g3/SPIKES.md`. Method: headless Chromium + SwiftShader, an `AudioContext` tap
(`tools/web/audio-spike.js`) on the spike game `tools/spikes/audiopage`. **Feasibility evidence only, not real-hardware acceptance**
(no ears, no real audio device, no physical gamepad, Chromium only).

Rules found (both builds, compat and threaded, unless stated):

- **Autoplay.** The context is created `suspended`; a real key press or mouse click resumes it (4 to 25 ms). Non-gesture input (our stand-in
  for a gamepad press) never does. Chromium `--autoplay-policy=no-user-gesture-required` makes it `running` from the start (kiosk operator
  note). While suspended `isPlaying()` is true and `tell()` stays 0; loops start by themselves on resume. Suspend/resume in mid-play recovers within
  0.5 s without Lua action.
- **Audio features** that work: 32 looping static sources at once with per-frame `setPitch`/`setVolume`/`setPosition`, `clone`, `seek`/`tell`,
  per-source `pause`/`play`/`stop`, `isPlaying` for one-shot completion, Ogg Vorbis decode. Hard cap 64 sources (also on desktop).
  The compat build did not show the "dodgy audio without threads" of the love.js README here (57 to 60 fps with 24 to 32 sources).
- **Never call** `love.audio.stop()`, `love.audio.stop(a, b)`, `love.audio.play(a, b)` / `play({a, b})`: they throw inside the web
  OpenAL layer and abort the main loop permanently. `love.audio.pause()` is a silent no-op. Use per-source calls only.
- **Same-phase crossfade:** `play()` then `seek()`. `seek()` before `play()` also worked until the 64-source cap had been exceeded once,
  then it was silently ignored.
- **Panning:** web panning follows azimuth only; put the source in front (`setPosition(x, 0, -1)`), `z = 0` gives hard pans.
- **Persistence:** IndexedDB round trip works across reload and restart, but love.js flushes only in `beforeunload` (a crash loses the session's
  writes) and the game does not start at all if IndexedDB is unavailable. `tools/spikes/patch_lovejs_persist.py` fixes both and exports a
  `window.speedwaySync()` flush (3 to 14 ms); proposed for `tools/web/build.sh`.
- **Focus:** the browser build delivers `focus(true)/visible(true)/visible(false)/focus(false)/focus(true)/visible(true)` in the first frame:
  debounce focus-loss pauses at start-up.
- Not verified: tab hidden, Safari/Firefox, real devices, decode memory, stadium rebuild cost in the browser.
