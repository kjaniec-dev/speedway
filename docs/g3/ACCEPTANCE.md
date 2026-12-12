# G3 acceptance package (arcade loop, audio, records)

Branch `g3-arcade-audio`, Draft PR #3 (do not merge without the owner's explicit authorization; G4 is not started). Plan:
`docs/G3-PLAN.md` (approved), stream contracts `docs/g3/CONTRACTS.md`. **Nothing here is native acceptance.** Everything below was
measured in the Linux sandbox (Xvfb, software GL, OpenAL file output, fake pads). Subjective audio quality, physical controllers and
real-hardware browser behaviour are NOT claimed.

## 1. Exact state

| Item | Value |
|---|---|
| Validated code HEAD | `7e3dd22564535167acc7cea2906aa5acf76a525a` (closing-lap fix). CI run **48959445363**: all 15 jobs green (lint, luajit, lua51, love-tests, audio, smoke 1-9). Commits after it change documentation only (the PR head shows the last one and its own CI run) |
| Previous reviewed HEAD | `55830942` (CI run 48911609701), before the closing-lap fix |
| Baseline | `main` e253dd8 (G2 closed, 256 tests) |
| Tests | 571 on LuaJIT and Lua 5.1, 584 inside LÖVE (rendering tests included); the 256 existing tests are unchanged |
| Package | `make release` -> `build/speedway-release.love` 13.2 MB; audio adds 7.26 MB zipped (budget 8 MB) |

## 2. Deterministic comparison against G2

`docs/g2-determinism-trace.lua` (per-tick hash of World snapshot + actions + sim RNG over full AI competitions), 6 seeds x 2 profiles =
12 competitions of 4 heats (about 29,500 ticks each), run on `b6edd78` (G2) and on the G3 tree: output byte-identical on LuaJIT and on
Lua 5.1, and LuaJIT == Lua 5.1 (re-run after the closing-lap fix; `git diff` of `src/sim src/comp src/core src/ai config tracks` against the
previous reviewed HEAD is empty). G3 edits nothing in `src/sim`, `src/comp`, `src/core`, physics, rules, profiles or tracks. One edit in
`src/ai/racer.lua` (a nil guard, section 6) changes nothing on paths that did not crash.

## 3. What was built

| Area | Files | Notes |
|---|---|---|
| Arcade machine | `src/arcade/{machine,nav,setup,idle}.lua`, `config/arcade.lua`, `docs/g3/ARCADE.md` | pure, deterministic; states boot, attract(title/demo/records/howto), join, mode, options(+audio), race, podium, rematch; overlays |
| App glue | `src/arcade/app.lua`, `src/game.lua` (hosted mode), `main.lua`, `src/app/launch.lua` | direct launch (smoke, capture, simulations) unchanged on dev builds |
| Records / settings | `src/store/*`, `src/arcade/eligibility.lua`, `docs/g3/RECORDS.md` | text format with crc, `.bak`/`.corrupt`, newer-version never overwritten |
| Screens | `src/render/arcade_screens.lua`, `src/render/arcade/*`, `docs/g3/SCREENS.md`, `docs/g3/shots/` (68 PNGs, both resolutions) | |
| Audio | `src/audio/*`, `tools/audio/*`, `docs/g3/AUDIO.md` | 90 baked files + runtime |
| Production lockdown | `tools/release.sh`, `tools/release_check.sh` | allow_dev = false in the package |
| Browser | `docs/g3/SPIKES.md`, `docs/browser.md` (G3 section), `tools/web/patch_persist.py` | feasibility only |

## 4. Audio: assets, provenance, regeneration

All audio is generated from source in this repository (pure Lua, deterministic, seeded). No third-party samples, recordings,
fonts or music. Provenance table per file family: `docs/g3/AUDIO.md`. Manifest with SHA-256: `tools/audio/MANIFEST`.

| Group | Files | Raw | Zipped |
|---|---|---|---|
| engine (24 loops + 5 one-shots) | 29 | 1.07 MB | 0.99 MB |
| sfx | 40 | 1.42 MB | 1.13 MB |
| crowd | 14 | 1.43 MB | 1.30 MB |
| music (3 loops, 4 jingles) | 7 | 4.19 MB | 3.83 MB |

Regenerate: `luajit tools/audio/bake.lua [engine|sfx|crowd|music|all]`; check: `luajit tools/audio/bake.lua verify all`
(+-1 LSB against the checked-in files; a full re-bake on the reference machine reproduced every committed file byte for byte; CI runs
the verify step). Music is 16-bit 22.05 kHz mono WAV: no Ogg encoder binary exists in the sandbox (an encoder through libvorbisenc via
ctypes works, `tools/spikes/ogg_encode.py`, and would cut the music to about 1/20; not adopted, the size budget is met without it).

Measured (not heard): engine pulse rate within 0.6 % of the nominal firing rate for 22 of 24 loops (worst 1.7 %), loop seam step ratio
0.02 to 0.25, four engines at full load peak -9.7 dBFS on the engine bus; real LÖVE audio path non-silent, no clipping; 16 to 18
sources in a heat (cap 32); no source is created after load (counter constant at 192 over repeated sessions).

### Audio samples (what to listen to)

Offline/model renders (`docs/g3/audio_samples/`): `engine_runup.wav` (idle, clutch revving, launch, lift-off, overrun through the
runtime model), `start.wav`, `crash.wav`, `crowd.wav`, `music_title.wav`, `music_attract.wav`, `podium.wav`, `ui.wav`.
Real-game recordings (what LÖVE actually played, OpenAL file writer): `real_arcade_loop_16k.wav` (110 s, mono, 16 kHz review copy of the 48 kHz stereo capture) plus its timeline
`real_arcade_loop.log` (see section 8). Capture: `sh tools/audio/capture/arcade.sh out.wav` (arcade loop) and
`sh tools/audio/capture/run.sh heat|solo` (scripted heat).

## 5. Lifecycle validation (real app, Xvfb, scripted stations, timers scaled)

`tools/smoke_arcade.lua`, part of `tools/smoke.sh` (items 7 to 9, CI) and `make smoke FULL=1`:

| Scenario | What it proves |
|---|---|
| `loop` | attract -> demo (B and the stick do not interrupt it) -> A -> join -> mode -> options -> 1-heat race -> result -> podium -> rematch (fresh competition, new seed, starts on the grid) -> idle seat handed to AI -> nobody left -> abandon -> attract |
| `two` | two seats, one goes idle and is handed to the AI, the other finishes; the hand-over competition creates no records |
| `lost` | controller removed in a heat: paused, tick frozen; replug resumes by itself (no keyboard) |
| `records` + `records_read` | a legitimate clean heat writes a heat time and laps; a second process reads them back after restart |
| `repeat --rounds=8` | 8 full loops: audio sources created constant (192), peak playing 29 to 31 (cap 32), Lua heap 4281 -> 4420 KB (flattening; census shows no per-session table growth) |

Unit/fuzz: 60 random-input sessions with invariants every frame; after input stops the machine always reaches ATTRACT within the computed
bound (791 s at defaults); P1-02 carry-over scenarios replayed through the arcade flow with the real Router; a held throttle is never
inactivity (idle counts only continuous neutral controls while racing). Stuck controls (> 20 s) are ignored by menus and the idle timers.
Production lockdown: `sh tools/release.sh && sh tools/release_check.sh` runs the packaged `.love` with every dev flag and proves
`--dev --test --practice --smoke --shot --ffwd --fallat --perf --seq --window --seed --heats ...` are inert; Escape does nothing unless
`config/arcade.lua: operator_quit = true` (dev builds: Escape quits).

## 6. Defects found and fixed during G3

- **AI crash on mid-race hand-over** (`Session.handOverToAI` after the start: `racer.lua` `ai.u` nil). Existing G1 code path (controller
  lost + Enter). Fixed with a guard that cannot change any previously working path (determinism section 2); regression test
  `tests/g3/test_handover.lua` crashes without the fix.
- **Closing lap of the last finisher missing from the lap records** (independent review finding). The flag falls at the grid distance
  and a lap closes at the start line about 7 ticks later; the last finisher ends the heat on the flag, so that lap was never timed.
  Fixed without touching the simulation: `src/arcade/laptail.lua` steps a COPY of the rider after the heat with `World.step` and the
  player's real controls (`Heat.resolveInput`, finishing phase) until `Laps.update` closes the lap (the same tick count the unchanged
  simulation gives when a heat continues; no extrapolation, no `finishTime - lapStart`); `src/arcade/recorder.lua` submits each heat
  exactly once. Evidence: `tests/g3/test_laptail.lua` (copy equals the real continuing heat to the tick; the real heat is untouched; a
  human who finishes last with his best lap on the final lap gets it into the table; one `submitMany`; flush, demo, dev, hand-over,
  penalty, exclusion, fall and no-crossing cases) and the real-app smoke `lastlap` (a held-back human finishes last: closing lap
  measured, 4 of 4 laps recorded, one submission; with the fix disabled the same smoke fails with 3 of 4). Details and rejected
  alternatives: `docs/g3/RECORDS.md` section 6, item 1.
- Stadium rebuild on every demo look change (about 1 s on software GL): both looks are now built at boot and cached.

## 7. Browser feasibility (headless Chromium + SwiftShader; NOT real-hardware acceptance)

Details and evidence: `docs/g3/SPIKES.md`. Findings that shaped the code: audio works in the compat and threaded builds (32 looping
sources with per-frame pitch/volume/position, clone, seek, pause); **bulk `love.audio.stop()/play(a, b)/pause()` break the web build**
(guard test `tests/g3/test_audio_safety.lua`); mono pan needs `setPosition(x, 0, -1)` (done); the AudioContext starts suspended until a
keyboard/mouse gesture (a pad press is not a gesture: kiosk needs `--autoplay-policy=no-user-gesture-required` or the framework);
IndexedDB persistence survives reload but love.js only flushes on `beforeunload` and a missing IndexedDB stops the game from starting:
`tools/web/patch_persist.py` (applied by `tools/web/build.sh`) fixes both and flushes every 10 s; focus events in the first frame are
debounced (0.2 s). Not verified: Safari/Firefox, tab hidden, a physical gamepad, real storage denial, browser decode memory, real GPU fps.

## 8. Known limitations (honest)

- Engine realism, music, crowd and mix balance are unjudged by ear (synthesised, measurable only). Music may sound thin; tracks are
  replaceable files (`assets/audio/music/*.wav` + manifest) without code changes. Idle engine loop is 1 s (repetition may be audible).
- Levels were set from a measured budget; the real-game recording (110 s, final defaults) peaks at -7 dBFS (right channel), RMS -29.6 dBFS, no clipping,
  longest silence 2.76 s (the start); defaults raised to master 10, engines 9, effects 9, crowd 7, music 7: tune `Mix.NOMINAL` / defaults after listening.
- Title track is sparse between bike passes (about 3.5 s); JOIN helmets and how-to icons are small at 512x384 (see `docs/g3/SCREENS.md`).
- The closing lap of the last finisher is measured by stepping a copy of the rider for the few ticks (about 7) between the flag and
  the line, with the player's real controls (`docs/g3/RECORDS.md` section 6, item 1); a fall or no crossing within 2 s gives no lap.
  It is a bounded counterfactual continuation using the player's post-finish inputs, not a visibly completed lap, and an early flush
  (leaving the result screen, ending the session) can discard it.
- Stadium signage still reads "SPEEDWAY '96" (decision D1: G4). Time Attack and Practice are not in G3 (D5).
- No initials entry (D4). Difficulty does not partition records; profile does.
- Physical controllers, real-hardware browser fps, native macOS performance: not verified.

## 9. Native macOS acceptance checklist (one session)

**Launch** (LÖVE 11.5 installed; from the repository root of the PR branch `g3-arcade-audio`):

    git fetch origin && git checkout g3-arcade-audio && git pull --ff-only
    love .                      # arcade mode, windowed 640x512 (the game opens in the title attract screen)
    love . --fullscreen         # or press F11 / Alt+Enter in the window
    make release && love build/speedway-release.love     # the production package (item 8); needs `zip`

Records and settings live in LÖVE's save folder for "speedway" (`~/Library/Application Support/LOVE/speedway`). Delete `records.dat` and
`settings.dat` there for a clean start. Developer options (`--dev --test --practice --humans=N --smoke=...`) exist only in the
development build (`love .`); the production package ignores them.

**Closing-lap check (new):** in a 1-heat quick race, let the AI riders finish first and finish LAST yourself with your best lap on the
final lap; open the RECORDS page. The BEST LAP table keeps only the top 5 over ALL heats, so an existing table does not necessarily
show all four laps of the new heat. On a CLEAN records file (delete `records.dat` first) the table must show the 4 laps of that heat,
the closing lap included (it is row 1 when it is the fastest). On an existing table, check only that the closing lap is there when
its time ranks in the top 5 (in particular as row 1 when it beats every stored lap), and that replaying the same heat adds no
duplicate of it. The closing lap is a counterfactual continuation measured with your post-finish controls, not a lap you visibly rode
(`docs/g3/RECORDS.md` section 6, item 1); leaving the result screen at once can discard it.

Anything not executed is reported as not verified. Physical controller acceptance counts only if items 2 and 6 are run on a pad.

1. **Full loop** with the controller you have: attract (title -> demo -> records -> how to play) -> A -> join -> Mini Cup -> race ->
   result/standings -> podium -> rematch -> leave -> attract. Leave the machine alone for several minutes: it must cycle by itself.
2. **Menus with stick + A + B only** (pad or keyboard standing in): navigation speed and feel; a button held across a screen change
   never acts on the next screen (try holding A through result -> standings -> next heat start, and through rematch).
3. **Audio by ear**: title music; demo engines; pre-start revving under the clutch (B + A) and the launch; four-bike pitch and
   distinctness; throttle lift / overrun; slide and gravel; crash and recovery; crowd (gasp, cheer, last-lap swell, podium applause);
   referee horns/bell; result/podium/record jingles; listening fatigue over a 4-heat cup; the five volume sliders and mute; attract
   level (about half); race music off by default and the toggle in AUDIO.
4. **Day and night** racing (OPTIONS: TIME), both resolutions (`--res=512x384`), fullscreen (F11 / Alt+Enter).
5. **Records**: set a heat time and a lap, quit, restart: they are shown (RECORDS page, podium banners). Optional: make the save folder
   read-only and check the RECORDS NOT SAVED notice and that play continues.
6. **Two players and a late join** (A on a free station on MODE/OPTIONS); a seat that stops touching its controls for 30 s in a race
   goes to the AI with a warning at 20 s; unplug a pad mid-heat (pause, replug resumes; another seat holding B for 3 s hands the lost seat
   to the AI) - only with physical pads.
7. **Idle behaviour**: do nothing in JOIN/MODE/OPTIONS/REMATCH (STILL THERE? for the last 10 s, then attract); in a race hold the
   throttle without steering (must never be treated as idle); in a race with all controls neutral (30 s, then attract).
8. **Production build**: `make release`, run `love build/speedway-release.love`: Escape does nothing; `--dev`, `--test`, `--smoke`
   etc. on the command line change nothing.
9. Rematch speed (one press, new seed) and that nothing in the loop needs a keyboard.
