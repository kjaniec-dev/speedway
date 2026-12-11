# G3 S0 feasibility spikes (Stream F)

Date of measurements: 2026-12-11. Sandbox: aarch64 Linux, 12 cores shared with other sessions, LÖVE 11.5 desktop, Xvfb with Mesa
llvmpipe (software GL), headless Chromium 1255 with ANGLE/SwiftShader, love.js pinned at `c4f04e18` (LÖVE 11.5 wasm) built in the two
existing flavours (compat = no threads, threads = pthreads + COOP/COEP).

**Honest scope.** Everything browser-side is headless Chromium on a software GPU with no sound device: it is **feasibility evidence, not
real-hardware browser acceptance** (no ears, no real audio device latency, no Safari/Firefox, no physical gamepad). Timings are
single runs on a busy shared machine: use them for orders of magnitude and for the pass/fail of mechanisms, not as benchmarks. Each topic
below is marked **verified** (measured here, evidence file named) or **not verified**.

Raw evidence (console logs, phase tables, analysis outputs) is committed in `tools/spikes/evidence/`. Tools: section 7.

## 0. Decisions this gives the plan (read this first)

1. **Web audio design works within the plan's limits**, in both builds: 32 simultaneous looping static sources with per-frame
   `setPitch`/`setVolume`/`setPosition`, `clone`, `seek`/`tell`, `pause`/`play` per source, one-shot `isPlaying` completion. The web
   cap of 24 sources is comfortable; the hard cap of the engine is 64 (desktop too).
2. **The compat build did not show the "dodgy audio without threads" of the love.js README** in this environment: rendered output was
   non-silent and continuous, and frame rate stayed at 57 to 60 fps with 24 to 32 sources (the threaded build was not better; in this
   single run it showed more long frames). Real hardware may differ: keep the planned config fallback (lower cap, fewer crowd layers).
3. **Three love.audio calls kill the browser game and must never be used** (they raise a JavaScript exception inside the web build's OpenAL
   layer that aborts the main loop for good): `love.audio.stop()` (all), `love.audio.stop(a, b)` (list form) and `love.audio.play(a, b)` /
   `love.audio.play({a, b})` on stopped sources. `love.audio.pause()` and `pause(a, b)` do not throw but **do nothing** in the web build.
   `backend_love` must use only per-source calls (`Source:play/pause/stop/seek/...`); a test should grep for the bulk forms.
4. **Autoplay.** Without a gesture the context stays `suspended`; the game does not break (sources report `isPlaying() == true`, `tell()` stays at 0
   and everything starts by itself when the context resumes). A real key press or mouse click resumes it in 4 to 25 ms. **Synthetic or
   non-gesture input (our stand-in for a gamepad press) never resumes it.** `--autoplay-policy=no-user-gesture-required` makes the context run from
   creation (verified, both builds). The page needs no extra code for keyboard/mouse: love.js already listens.
5. **Same-phase crossfade: use `play()` then `seek()`**, not `seek()` then `play()`. Both worked until the 64-source cap was exceeded once in a
   session; afterwards `seek()` before `play()` was silently ignored (source started at 0), `play()`-then-`seek()` kept working. Never exceed the
   cap, and prefer play-then-seek (the new source is at volume 0 in a crossfade anyway).
6. **Panning needs depth.** Web Audio panning follows the azimuth only: `setPosition(x, 0, 0)` with any `x != 0` is a hard pan. Use
   `setPosition(x, 0, -d)` (source in front of the listener), e.g. `-1` for gentle, `-0.3` for wide. Desktop OpenAL pans more strongly at the same coordinates.
7. **Persistence round trip works** (reload, close, restart) but only because love.js flushes IndexedDB from a `beforeunload` handler:
   a crashed or killed kiosk browser loses everything since page load, and **if storage is unavailable the game never starts**. Both are
   fixed by a 2-line post-build patch (`tools/spikes/patch_lovejs_persist.py`, verified): proposal for `tools/web/build.sh`, flush after each
   records write via `window.speedwaySync()`.
8. **Stadium rebuild for a look change costs 380 to 990 ms** (desktop software GL; both looks, both resolutions): above the 250 ms rule,
   so **both looks must be built once at boot** (S2).
9. **Ogg Vorbis music is possible**: no encoder binary exists, but the system libraries do, and `tools/spikes/ogg_encode.py` (ctypes, stdlib
   only) encodes a 30 s loop to 105 to 206 KB (vs 1.3 MB WAV); LÖVE desktop and the love.js build both decode it (SNR 26 to 32 dB). Recommended
   format for music if the size budget matters; WAV remains fine within the 4.5 MB music budget.
10. **Real-game audio capture works** on desktop (OpenAL Soft `wave` driver under Xvfb) and `analyse_wav.py` gives peak/RMS/clips.

## 1. Results table

Legend: C = compat build, T = threaded build. "Evidence" names files in `tools/spikes/evidence/`.

| # | Topic | Result | Evidence | Verified? | Fallback / recommendation |
|---|---|---|---|---|---|
| 1.1 | AudioContext creation and state before a gesture | One `AudioContext` (44100 Hz, baseLatency 0.01 s) created 1.4 to 3.8 s after navigation, **`suspended`** in C and T. Headless Chromium enforces the default policy (checked with no flag). Lua side: `isPlaying()` = true, `tell()` frozen at 0.0000 for the 8 s measured, no error. | `compat-nogesture`, `threads-nogesture`, `compat-defaultpolicy-nogesture`, `compat-key` | verified | A loop started right after load needs no re-issue: it starts by itself on resume. `isPlaying` cannot detect suspension; detect it by `tell()` not advancing for about 0.5 s (watchdog), then only wait. |
| 1.2 | Resume by real key press / mouse click | `resume()` is called by love.js's own listener on keydown/mousedown/touchstart, `userActivation.isActive=true`, resolves in 4 to 25 ms; first non-silent blocks within about 0.5 s; all 4 loops then audible. Same in C and T. | `compat-key`, `compat-mouse`, `threads-key` | verified | None needed. |
| 1.3 | Input that is not a user gesture (stand-in for gamepad) | Synthetic keydown/mousedown dispatched without user activation: love.js calls `resume()` 4 times, **all stay pending, context `suspended` for the whole 40 s window, silence**. | `compat-untrusted` | verified (stand-in; a physical pad not tested) | Kiosk: Chromium flag `--autoplay-policy=no-user-gesture-required`, or the host page/framework resumes the context on its first real input. Pad-only attract stays silent until then; the game must not block on it. |
| 1.4 | `--autoplay-policy=no-user-gesture-required` | Context `running` at creation, sound from the first loop with no gesture, `tell()` advances from the start. Same in C and T. | `compat-autoplayflag`, `threads-autoplayflag` | verified | This is the operator note for gamepad-only kiosks. |
| 1.5 | Context suspended and resumed in the middle of play (browser/OS suspend, simulated with `ctx.suspend()` 3 s then `resume()`) | Output stopped for 3.06 s (block gap), **resumed by itself within 0.5 s of `resume()`**, `isPlaying()` true throughout, no Lua action needed. | `compat-suspend`, `threads-suspend` | verified | The planned 0.5 s watchdog is a safety net, not required. A real tab-hidden / `visibilitychange` path was not exercised. |
| 1.6 | 24 and 32 simultaneous looping static sources | 24 and 32 all `isPlaying` (count == `getActiveSourceCount`), tap non-silent and continuous (96 to 100 % of the expected blocks in C, 91 to 97 % in T). C: 24/32 sources fps min 57 avg 59.7; T: min 51 avg 55.9. Gap between audio blocks up to 79 to 165 ms (46 ms nominal), the same size as in the 1-source baseline (92 to 205 ms): sandbox scheduling noise, no sustained underrun. | `compat-key`, `threads-key` (+ `.timeline.txt`) | verified (headless) | Config cap (web 24). If a real browser glitches: lower the cap and drop crowd layers. |
| 1.7 | Source cap | **64 simultaneous sources, same on desktop and web.** The 65th `Source:play()` returns false; `isPlaying()` counts stay at 64. After exceeding it once, `seek()` before `play()` stopped working in the web build (row 1.10). | `compat-key` (ramp64), `desktop-wave-capture.spike-log` | verified | Never create more play requests than the configured cap; `voices` counts them. |
| 1.8 | Per-frame `setPitch` / `setVolume` / `setPosition` on 8 sources among 24/32 | Work, audible effect visible in tap RMS (volume ramp 0..1: levels follow, pitch sweep +-15 % continuous). CPU of the whole per-frame audio update (24 calls on 8 sources + counting `isPlaying` on all): C avg 0.18 ms, max 6.9 ms; T avg 0.46 ms, max 79.6 ms (3 spikes of 59 to 80 ms in one run). | `compat-key`, `threads-key` | verified | Keep per-frame calls to the sources whose value changed beyond a small epsilon (voices already planned). |
| 1.9 | Click-free setPitch/setVolume and gapless looping (sine of 352 whole cycles, 4 s windows) | Steady sine, pitch sweep and volume ramp: no dropouts (longest zero run 1 sample outside the intended volume zero crossings). **Rare isolated 1-sample discontinuities** (steps up to 0.33 on a 0.3 peak sine = full-scale tick): 0 to 3 per 4 s window, in both builds, in 5 of 12 sine windows over 4 runs; also present with constant pitch and volume. Cause not determined (loop re-scheduling of the web OpenAL layer or main-thread stalls). | `noramp-web-1/2`, `noramp-web-threads-1/2` | verified (rate), cause not verified | Bake seam-free loops (already planned) and accept; if audible at native acceptance, switch long loops to `stream` or reduce loop restarts (longer loops). |
| 1.10 | `seek()`/`tell()` for same-phase crossfade | `tell()` updates every frame, resolution below 12 ms. `play()` then `seek(tell(a))`: phase difference 0.0 ms in nearly all trials (a few at 6 to 12 ms, one frame), clone of playing or of a never-played base source. `seek()` then `play()`: 0.0 to 0.1 ms in 20 of 20 trials in the healthy state (C and T), but **ignored in the web build after the 64-source cap was exceeded** (source starts at 0; 4 of 4 trials failed in each of 4 runs, C and T; no failure in the 5 runs that skipped the cap test). Crossfade of a 440 Hz sine with b seeked to a: amplitude dip 0.0 to 0.2 dB (play-then-seek, 6 of 6), up to 6.9 dB when seek-before-play had failed. | `compat-key`, `noramp-*`, `compat-key-noramp64` | verified | **play-then-seek** with the new source at volume 0; if `tell(b)` differs from the request by more than 20 ms after seeking, accept the double pulse. |
| 1.11 | `Source:clone()` of pre-loaded sources | Works, shares the loaded buffer; 0.02 to 0.10 ms per clone (32 clones). | `compat-key`, `threads-key` | verified | Still create all clones at load (plan). |
| 1.12 | `setPosition` panning of mono sources | Works in C and T. With the source in front (`z = -1`): x=-1 L 0.37 / R 0.16 peak (7.6 dB), x=0 equal, x=+1 mirrored; `z = -0.3` x=-1: 0.54 / 0.08 (16.6 dB); `z = 0` any x != 0: **hard pan** (R 0.57, L 0.000). Continuous sweep works. Desktop OpenAL at `z = -1`, x=+-1: L/R about 20 to 22 dB apart. | `compat-key` (pan_*), `desktop-wave-capture.analysis` | verified | If it ever failed: centre everything (plan). Choose `z` so web and desktop pans are acceptable (z = -1 .. -0.5). |
| 1.13 | `isPlaying()` for one-shots | True at +0.15 s, false at +0.6 s for a 0.4 s one-shot, reliable (6 of 6 per run, C and T). `Source:pause()` then `isPlaying()` false, `tell()` held, `Source:play()` continues from the held position. | `compat-key`, `threads-key` | verified | Counters instead of `isPlaying` are not needed. |
| 1.14 | `love.audio.pause()` (all) | Returns the list of sources but **does nothing** in the web build (still playing, `tell()` advances). Desktop: pauses. `love.audio.pause(a, b)` the same no-op. | `compat-key` (BULK), `danger-pauseall`, `danger-pauselist`, `desktop-wave-capture.spike-log` | verified | Pause by iterating `Source:pause()` over the owned sources (plan: `a:stopAll`). |
| 1.15 | `love.audio.stop()`, `stop(a, b)`, `play(a, b)` / `play({a, b})` on stopped sources | **Throw `TypeError: Cannot read properties of undefined (reading 'length')` from the web OpenAL layer (`setSourceState` / `stopSourceAudio`); the exception escapes Lua `pcall`, the main loop stops (heartbeats end), sound keeps playing.** Seen in C (all four forms) and T (`stop()` all). Single-source `Source:play/stop/pause` are fine (used all over). | `danger-stopall`, `danger-stopall-threads`, `danger-stoplist`, `danger-playlist`, `danger-playtable` | verified | Never call them. Grep test on `backend_love`/the whole `src` for `love.audio.stop(`, `love.audio.play(` with two sources. |
| 1.16 | Load and decode cost (browser) | 6 short static WAVs 3 to 10 ms; 30 s static WAV 8 to 85 ms; 30 s Ogg Vorbis static decode 23 to 61 ms (C 61, T 23); Ogg `stream` source creation 1 to 7 ms. Decode memory not measured. | `compat-key`, `ogg-load-web*` | verified (times), memory not verified | Lazy-load music per track (plan). |
| 1.17 | Ogg Vorbis in the web build | `newSource("music.ogg", "static")` works in C and T; playback non-silent (tap peak 0.27, RMS -27.9 dB at volume 0.6). | `ogg-load-web`, `ogg-load-web-threads` | verified | Same loader for WAV and Ogg. |
| 1.18 | Window focus / visibility events at start-up | Browser build delivers `love.focus(true)`, `visible(true)`, `visible(false)`, `focus(false)`, `focus(true)`, `visible(true)` within the first frame (desktop: focus true once). | `compat-key` (spike log) | verified (headless) | `Game:focus(false)` pauses a heat only when one is running; for the audio fade and the pause logic debounce focus loss (e.g. ignore it before the first rendered frame, see audit item 5). |
| 1.19 | Tab hidden / `visibilitychange` | Not exercised. | - | **not verified** | Same path as focus loss (plan). |
| 1.20 | Frame time with the audio mix (compat) | 70 heartbeats: fps min 50 avg 58.7, worst frame 155 ms, 61 of about 8400 frames over 50 ms, in the 1-source baseline 7 of about 700: dominated by software rendering and machine load, not by audio. Threaded run: fps min 43 avg 55.5, worst frame 286 ms, 154 frames over 50 ms. | `compat-key`, `threads-key` | verified (headless) | Compat build is not worse than threaded: keep it as the default target (no COOP/COEP needed). |

## 2. Persistence round trip (browser)

Method: `tools/web/audio-spike.js --mode=persist` runs the spike game (its `love.load` reads then writes `persist.txt` through
`love.filesystem`) in a persistent Chromium profile, with `page.reload()`, graceful close, close without `beforeunload`, and a forced
`indexedDB.open` failure.

| Case | C | T | Evidence |
|---|---|---|---|
| Write cost in Lua (2 KB file) / 100 writes of 1 KB | 0.5 to 2.6 ms / 2.2 to 7.6 ms total (writes go to MEMFS) | same | `persist-compat.json`, `persist-threads.json` |
| Same profile, `page.reload()` | file existed after reload, content intact | same | verified |
| Browser closed with `beforeunload` (`page.close({runBeforeUnload:true})`), restart same profile | file existed | same | verified |
| Browser/context closed **without** `beforeunload` (crash / killed kiosk) | **file lost** (`existed=false` after restart) | same | verified |
| Storage denied (`indexedDB.open` throws `SecurityError`) | **game never started**: no Lua output at all in 12 s ("Preparing..." forever; love.js prints the error and never releases the `IDBFS_sync` run dependency) | same | verified (simulated: a real private-mode/policy denial was not exercised) |
| Mechanism | `love.js` mounts `IDBFS` at `/home/web_user/love` (the save directory is `/home/web_user/love/<identity>`), `FS.syncfs(true)` before start, `FS.syncfs(false)` only in `beforeunload`. `Module.FS` is **not exported** by the pinned build. | | source of `love.js` |
| Patched build (`patch_lovejs_persist.py`: always release the run dependency; export `Module.FS` and `window.speedwaySync(cb)`) | `syncfs(false)` 3.4 to 14 ms for the spike's files; data survives close **without** `beforeunload`; with storage denied the game starts (heartbeat after 5.3 s, volatile save, `syncfs` reports `SecurityError` to JS) | not run (C only) | `persist-patched.json` |

Recommendations: (a) integrator adds the patch to `tools/web/build.sh` (the pinned love.js text is matched exactly and the script fails
loudly if it changes); (b) Lua cannot call JS in this build, so the host page calls `window.speedwaySync()` every few seconds and on `visibilitychange`
(cost 3 to 14 ms for small files) instead of after each write; (c) Lua cannot see an IndexedDB failure, so RECORDS NOT SAVED on
the web only reflects MEMFS write failures; the host page should surface a storage error. Not verified: quota exhaustion, Safari/Firefox.

## 3. Desktop capture with OpenAL Soft's `wave` driver

`tools/spikes/capture_wave.sh` writes an `ALSOFT_CONF` (`drivers=wave`, `frequency=44100`, `channels=stereo`, `sample-type=int16`,
`[wave] file=<out.wav>`) and runs the spike game under `xvfb-run`. **Verified:** it produced a 143.27 s, 44.1 kHz, stereo, 16-bit WAV
(25 MB), real time (the run took 143 s), content equal to what the game plays. Without the config, LÖVE under Xvfb prints
`Could not open device.` and is silent.

`tools/spikes/analyse_wav.py` (stdlib only: PCM 8/16/24/32 and float, extensible, sizes of 0 tolerated) reports per channel peak, overall RMS,
clipped samples, RMS/peak per window, per-channel RMS (`--lr`), silent windows and longest silent run. Result for the capture: peak 0 dBFS
(32 summed full-scale sources: 353 clipped samples, expected), RMS -15.9 dBFS, 16 of 144 one-second windows silent (the deliberate stop
phases), no NaN, desktop panning visible (L -21.9 / R -44.5 dB RMS at x=-1, z=-1). The desktop timeline reproduces the web results for
cap (64), `seek`, `clone`, `isPlaying` (`desktop-wave-capture.spike-log`) and differs in `love.audio.pause()` (works on desktop).
Evidence: `desktop-wave-capture.analysis.txt`.

**Ogg Vorbis encoder.** `oggenc`, `ffmpeg`, `sox`, `lame`, `flac`, numpy: none. Python has no Vorbis module. The system libraries
`libogg`, `libvorbis`, `libvorbisenc` are present, so `tools/spikes/ogg_encode.py` (ctypes, no install) works; output decodes in LÖVE
(`love tools/spikes/oggcheck a.ogg a.wav`): 30 s loop 1,302,690 B WAV -> 105,323 B (q 0.1, SNR 25.6 dB) / 148,511 B (q 0.3, SNR 28.7 dB) /
205,787 B (q 0.5, SNR 31.9 dB), same sample count, encode 0.4 s. PyPI is reachable (`pip download` of a wheel worked into the scratch
directory); nothing was installed. Evidence: `ogg-encoder.txt`. Note: Ogg loops are sample-exact only via the loop points in the
manifest (the Vorbis codec adds no gap in LÖVE's decode here: same sample count), and a lossy codec changes the loop seam slightly: re-run
the seam metric on the decoded file.

## 4. Stadium rebuild cost for a look change (real game code, desktop software GL)

`tools/spikes/stadium_bench.sh` (copies the repo to a scratch folder, runs `Game.new` then `Game:rebuildCanvases` after toggling `look`)
plus the game's own dev line from plain launches (`xvfb-run -a love . --dev --look=L --res=R --humans=0 --shot=2`, three launches each).
Renderer: Mesa llvmpipe (software), on a shared machine, so noisy.

| Resolution | Look | Own dev line, cold start, 3 launches (ms) | In-process rebuild after toggling (ms) |
|---|---|---|---|
| 640x512 | day | 657, 414, 381 | 612, 612 (warm) |
| 640x512 | night | 553, 843, 465 | 753, 647 (warm) |
| 512x384 | day | 579, 441, 464 | 925, 813 |
| 512x384 | night | 707, 705, 660 | 988, 777 |

First `Game.new` in the bench process (track build + post shader + first stadium): 1285 ms (640x512), 1223 ms (512x384).
**Decision rule: above about 250 ms both looks must be built once at boot.** Every number is 1.5 to 4 times the threshold, so: build both looks
at boot (or at the first idle moment of the attract loop behind the title fade) and swap, do not rebuild on a look change. Memory for the
second set of canvases was not measured. On real GPUs the numbers will be lower; the margin is too large to change the decision, but note that
the cost on the interpreter-only web build was **not measured** (the browser run of this milestone's S2 should do it).

## 5. Audit of `src/game.lua` for the arcade-hosted mode (what must be factored)

(Read at commit `e253dd8`; `src/game.lua` and `main.lua` are integrator-owned.)

1. **Construction is monolithic.** `Game.new(opts)` builds the track, the session (`newSession`), the layout, the stadium art
   (`setResolution -> rebuildCanvases -> Stadium.build`, the expensive part), `Post.load` and the effects. The stadium depends only on
   track + resolution + look, never on the session. Needed: `Game.new` keeps the once-per-boot part; a `Game:configure(setup)` (humans,
   heats, difficulty, tie-break, seed, profile, demo) builds only the `Session` and resets per-session state (`acc`, `screenTime`,
   `lastState`, `paused/pauseReason`, `lostSlots`, `padAcknowledged`, `effects:clear`, `Devices.requireRelease`) and reuses
   `art/stadium/layout/post`. `newSession` reads `self.opts` (`humans`, `heats`, `difficulty`, `tieBreak`, `seed`, `slideMode`, `demo`): it must
   take the setup table.
2. **Seed.** A rematch (`final` + button, or `R`) calls `newSession` with the same `opts.seed`: identical starts and AI form. The machine
   must pass a fresh seed per session (given in, not `os.time` inside pure logic).
3. **Look change.** `look` is fixed in `Game.new`. Needs `Game:setLook(look)`: with both looks built at boot (section 4) it swaps two
   pre-built `art` tables (`art`, `stadium`, `art.drawAnimated`, `art.drawLighting`, `art.shadowAt`, `Effects` dirt layer) between heats.
   `rebuildCanvases` also recreates `Effects` (resets particles/marks): swap only outside a heat.
4. **Result/standings advancement lives inside the game.** `updateScreens(dt)` owns `MIN_SCREEN_TIME` (0.9 s), edge detection
   (`Devices.anyPressed()` + `prevPressed`), the demo auto-advance (3.5 s) and, for `final`, calls `newSession` itself (rematch). Hosted: the
   machine decides when to leave each screen and what follows `final` (podium, records, rematch menu). Needed: public `Game:advance()`
   (does `Session.advance`, `startedHeat()` when leaving `standings`, `enterState`), readable `state`/`screenTime`/`MIN_SCREEN_TIME`, and a
   flag that stops `final` from starting a new session by itself. G2 direct launch stays the default behaviour.
5. **Pause.** `paused/pauseReason` has three owners: `dev` (key `P`), `focus` (`Game:focus`, resumed by a fresh press via
   `Devices.anyPressed`) and `controller` (`lostPads`; Enter hands the slot to the AI, hard-coded in `keypressed`). STILL THERE?,
   controller-lost recovery text and the kiosk policy are machine concepts. Needed: `Game:setPaused(reason|nil)` driven by the machine,
   focus/controller detection kept as requests the machine accepts, read-only `paused`/`pauseReason` for `ctx.paused` of the audio and for
   `RaceView.drawOverlay`. `Game:focus` pausing only when a heat runs with a human must be preserved, and (topic 1.18) the web build flaps
   focus at start-up, so debounce it.
6. **Escape and global keys.** `keypressed("escape")` calls `love.event.quit()` directly; `F9` (scaling), `F11`/`Alt+Enter` (fullscreen),
   `Return` (controller hand-over) are handled there too. Hosted: `keypressed` returns `handled`, never quits; Escape belongs to the
   machine (D6); fullscreen/scaling stay platform keys in `main.lua`. Dev keys already sit behind `self.dev`.
7. **Per-frame hooks audio and machine need.** `Game:update` discards the `events` returned by `simStep()`: the audio needs the events of
   the frame (reused table) and `paused`. `update` also mixes the web heartbeat, `Devices.update`, screens and the fixed-step loop: split
   into `updateScreens`/`updateRace` so the attract demo (`demo`, no humans) can run without the game consuming buttons that belong to the
   menus. Audio `update(dt, ctx)` runs after the sim steps of the same frame.
8. **Drawing.** `Game:draw` owns `Screen.begin/finish` and picks the result screens. The machine needs its pages (title, JOIN, MODE,
   OPTIONS, records, podium) and overlays inside the same `Screen`/post pass with or without the race under them: expose `drawRace(alpha)` and
   `drawScreens()` and let the machine own `Screen.begin/finish` when hosted.
9. **Keep working unchanged:** `--smoke`/`--perf` wrappers (they wrap `game`), `fastForward`, `advanceFixed`, `Game.Heat`, determinism (audio and
   machine never touch `Session` state), `Devices.requireRelease()` after a new session or heat (the confirm button never becomes a throttle).
10. **Smaller:** the `love.system.getOS() == "Web"` heartbeat stays (smoke tests use it); `setResolution` (dev `F8`) calls `Screen.fitWindow`
    (no-op on the Web), the machine fixes the resolution; `main.lua` assembles `opts` from the command line and owns all callback routing
    (`keypressed`, `focus`, joystick): hosted, the machine sits between `main.lua` and `Game`.

## 6. Not verified (so nobody assumes otherwise)

- Real-hardware browsers, Safari/Firefox, mobile; audible quality (no ears; the tap only proves non-silence, levels, gaps, steps).
- A physical gamepad (the "not a gesture" case is a synthetic stand-in); tab hidden / `visibilitychange`; quota or private-mode storage denial (simulated only).
- Decode memory of the audio set; stadium rebuild cost in the web build; the causes of the rare 1-sample ticks (1.9) and of the seek-before-play failure after the source cap (1.10).
- The first compat-key run of the first matrix was disturbed by the desktop capture running concurrently and is not used; later quiet runs
  are. Two browser instances were never run at the same time in the reported runs, but other sessions share the machine.
- Harness artefact: the last phase (`end`) shows a 2 to 4 s stall in the tap summaries because the harness serialises its recorded blocks out of the page
  then; those frames are excluded from the frame statistics above.

## 7. Tools and how to rerun

| Tool | Use |
|---|---|
| `tools/spikes/gen_audiopage_wavs.lua` | generates the spike's WAVs (4 pulse loops 0.8 s, sine, one-shot, 29.5 s music) with `tools/audio/lib/wav.lua` (`WAVLIB=` overrides) |
| `tools/spikes/audiopage/` | the spike game (`love tools/spikes/audiopage [--quit] [--skip=phase,..] [--danger=playlist|playtable|pauselist|stoplist|pauseall|stopall]`); web arguments are injected by the harness |
| `tools/spikes/build_audiopage.sh [out]` | builds `build/spikes/{web,web-threads}` with the pinned love.js (falls back to the main checkout's `build/vendor/love.js`) |
| `tools/web/audio-spike.js` | headless Chromium driver with the AudioContext tap (`--mode=audio` or `--mode=persist`, `--gesture`, `--autoplay`, `--args`, `--suspend-at`, `--build`); needs `NODE_PATH` with `playwright-core` |
| `tools/spikes/run_browser_matrix.sh` | the full matrix (about 25 min) |
| `tools/spikes/patch_lovejs_persist.py` | the persistence patch (section 2) |
| `tools/spikes/capture_wave.sh`, `analyse_wav.py` | desktop capture and analysis (section 3) |
| `tools/spikes/ogg_encode.py`, `oggcheck/` | Ogg encoder through system libraries, and the decode check |
| `tools/spikes/stadium_bench.sh`, `stadium_bench/` | section 4 |
