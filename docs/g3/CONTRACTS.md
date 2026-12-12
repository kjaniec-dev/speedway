# G3 stream contracts

Source of truth for the parallel G3 streams. Product scope and rationale: `docs/G3-PLAN.md` (approved). Where this file and the plan
differ, this file wins (it records decisions made while splitting the work). The integrator (main session) merges the streams.

## 0. Rules for every stream

- Lua 5.1 only (no `goto`, no integer division `//`, no bit operators). `src/audio`, `src/arcade`, `src/store` pure modules never touch
  `love` (backends are injected); `luacheck -q .` must stay clean (`.luacheckrc` is owned by the integrator: ask in your report if
  you need a `not_globals` entry, do not edit it).
- Never edit: `src/sim`, `src/ai`, `src/comp`, `src/core`, `src/app/session.lua`, `src/input`, `config/handling.lua`,
  `config/rules.lua`, `config/profiles`, `tracks/`, any existing `tests/test_*.lua`, `tests/run.lua`, `Makefile`,
  `.github/workflows`, `main.lua`, `src/game.lua` (integrator only). Request changes there in your report.
- Register tests ONLY in your own index (`tests/<area>/index.lua` returns a list of module names; each module is
  `return function(T) ... T.describe / T.it / T.expect ... end`, see `tests/audio/test_lib.lua`). The whole suite runs with
  `luajit tests/run.lua` and `lua5.1 tests/run.lua` (also inside LÖVE via `love . --test`). Use official LuaJIT (`/usr/local/bin/luajit`).
- All 256 existing tests plus the new ones must pass on LuaJIT and Lua 5.1 before you report.
- Determinism: nothing you write may call `math.random`, `os.time`/`os.clock` inside pure logic that affects the simulation, or
  `src.core.rng`. Time and seeds are passed in.
- Commit on your worktree branch with `git -c user.name=Claude -c user.email=noreply@anthropic.com commit` and end the message with
  `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`. Do NOT push, do NOT open PRs, do NOT merge, do not touch other
  worktrees. Commit small and often; the last commit is what gets merged.
- Report (your final message): what you built (files), how to run it, test counts, measured numbers, deviations from this contract,
  open problems, anything you need from the integrator. Be honest about what is unverified; do not claim "sounds good" or
  "looks good" without evidence a sandbox can give (spectra, levels, bounds checks, screenshots you looked at).
- Owner is a Polish-speaking product owner; all UI text is English.

## 1. Shared baker library (done, in the tree)

`tools/audio/lib/{wav,dsp,sha256}.lua`, dispatcher `tools/audio/bake.lua` (read its header: group modules
`tools/audio/synth/<group>.lua` return `function(ctx) -> items`), catalogue `src/audio/catalog.lua` (every file id the game plays; the
baker must produce exactly `Catalog.allFiles()`; the catalogue may be extended by the stream that needs a new id, keep it sorted by
topic and update the other stream through the integrator). Output goes to `assets/audio/<group>/<id>.wav` and
`assets/audio/manifest.lua` (generated; entries carry `file, group, rate, frames, bytes, peakDb, rmsDb, sha256, loop{first,last}, meta`).
Shipped format: 22050 Hz mono 16-bit WAV (music may use 22050 too; size budget below).
`bake.lua` runs `luajit tools/audio/bake.lua [group]`; only the group a stream owns may be baked by that stream (engine -> stream A,
sfx/crowd/music -> stream B) to avoid manifest conflicts: **when merging, the integrator re-bakes `manifest.lua`/`MANIFEST`**, so you
need not commit them if they conflict; commit your generated `assets/audio/<group>/*.wav` files.

Size budget for everything under `assets/audio`: engine <= 1.2 MB, sfx+crowd <= 3.0 MB, music <= 4.5 MB (uncompressed WAV; the
`.love` is zipped). No third-party samples, no recordings, no copyrighted melodies. Original material only.

## 2. Stream A: audio core and engine (src/audio/*, tools/audio/synth/engine.lua, tests/audio/*)

Own: `src/audio/{init,engine_model,voices,mix,cues,observe,backend_love,backend_null,loader}.lua`,
`tools/audio/synth/engine.lua`, `tools/audio/capture/*` (analysis of recorded WAV), `docs/g3/AUDIO.md` section "Engine and runtime".
Stream B owns `src/audio/{crowd,music,sfx_mix?}` and the other synth groups; do not edit each other's files.

Public API (`require("src.audio")`), used by the integrator, pure logic with an injected backend:

```lua
local Audio = require("src.audio")
local a = Audio.new{ backend = <backend>, manifest = <assets/audio/manifest table>, config = <table from config/arcade.lua>,
                     settings = <table from the settings store: volumes etc.>, seed = <int, own generator> }
a:update(dt, ctx)       -- once per rendered frame, AFTER the simulation steps of that frame. ctx:
                        --   ctx.mode     "silent" | "attract" | "menu" | "race" | "result" | "podium"
                        --   ctx.session  the Session (src/app/session.lua) when a heat/result is on screen, else nil (read only!)
                        --   ctx.events   list of world events of this frame (concatenate what Session.step returned; may be empty)
                        --   ctx.humans   {[slot]=true,...} slots of local human riders (for "own bike" gain), may be {}
                        --   ctx.paused   true while the race is paused (focus/controller): engines fade out
                        --   ctx.screenT  seconds since the current non-heat screen began
                        --   ctx.demo     true in the attract demo (levels use config.attract_volume)
a:cue(name, params)     -- one-shot UI / machine cues by catalogue id or machine event name (see section 2.2)
a:setVolumes(t)         -- { master, engines, effects, crowd, music = 0..10, muted = bool, music_in_race = bool }
a:focus(has)            -- window focus: fade to silence / resume
a:stats()               -- { sources = n, peakSources = n, byBus = {}, created = n (must be constant after load), clips = n }
a:stopAll()             -- immediately silence everything (state change safety); idempotent
```

`Audio.snapshot` is NOT needed: `observe.lua` reads `ctx.session.heat` / `heat.world.riders[i].bike` read-only. Fields available
(verified in the code): `bike.speed, throttle (0..1 ramp), revs (clutch revs 0..1, only while clutch), clutch (bool), launchK, sliding, spin,
beta, alphaR, gripUse, impact, onGrass, d (lateral), s`; `rider.fall` (table, `.t`, `.cause`, `.serious`), `rider.out`;
`heat.phase` (grid|ready|tape|racing|finishing|stopped|done), `heat.tape.state`, `heat.flag` (red|green|none|yellow|chequered), `heat.decisions`
(`.code`, `.rider`), `heat.restarts`, `heat.laps`, `Heat.order(h)`, `Heat.lapOf`, `world.events` (`kind` contact|fall|recover; check
`src/sim/crash.lua`, `contact.lua`), `Surface.sample` for loose surface. There is NO rpm or wheelspin variable: derive them (engine_model),
never change the simulation. 120 Hz sim, render frame typically 60 Hz.

### 2.1 Backend interface (`backend_love.lua` real, `backend_null.lua` recording fake used by every test)

```lua
backend.load(path, kind)      -> source | nil   -- kind "static" (all engine/sfx/crowd) | "stream" (long music if needed)
backend.master(volume)        -- listener volume
source:clone() / :play() / :stop() / :pause() / :isPlaying() / :setVolume(v) / :setPitch(p) / :setLooping(b)
source:seek(sec) / :tell() / :getDuration() / :setPosition(x,y,z) (mono sources) / :setRelative(b)
backend.now()                 -- seconds, monotonic (injected so tests use a fake clock)
```
All sources are created at load time (pools, clones); **nothing is created during play**; `stats().created` must not grow after
`Audio.new` returns (tested). Source cap `config.max_sources` (32 desktop / 24 web). Every call is wrapped so a backend error never
propagates to the game (count it in stats, back off).

### 2.2 Cue names that come from the integrator (`a:cue`)

`ui_move ui_confirm ui_back ui_join ui_leave ui_error ui_tick ui_warn ui_start` (catalogue ids), `result` (result screen entered),
`standings`, `podium`, `record` (new record), `rematch`, `heat_start` (new heat built: reset per-heat state), `session_end`
(abandon: stop everything). Race cues (lamp, tape, horn, impacts, crashes, flags, laps, finish...) come from `observe.lua` reading
`ctx.session`/`ctx.events` (table in plan section 5.3), never from timers of their own.

### 2.3 Engine requirements (priority 1 of the whole milestone: convincing speedway motorcycle audio)

Plan section 5.2 is the design; the owner's acceptance criteria are: authentic single-cylinder character (hard, barking, fast
pulses, rasp), distinct idle / revving / acceleration / throttle-release sounds, convincing pre-start revving under the clutch and a
clutch launch, smooth pitch and crossfade transitions, no audible loop seams, clipping or excessive repetition, rpm derived from
the existing simulated revs and state. A single-cylinder 4-stroke fires once per two crank turns: firing rate = rpm / 120 Hz
(3000 rpm = 25 Hz = a clearly pulsed "bap bap", 9000 rpm = 75 Hz). Make the pulses audible as pulses at idle and low rpm and merge
into a rasp near the limiter. Bake the loops so that the loop length is a whole number of firing pulses and the ON/OFF pair is
phase-locked. Provide tools to PROVE quality in a sandbox: spectrogram-like band energy table per loop, loop-seam discontinuity
metric (sample step and spectral jump at the seam, must be below a threshold in a test), pulse-rate check (autocorrelation peak at
rpm/120 Hz within 2 %), peak/RMS table, and a "run-up" render (offline mix of idle -> rev -> launch -> throttle lift -> overrun using
the SAME runtime model through the null backend) written to a WAV for the owner to listen to.
Also a real-game capture tool: `tools/audio/capture/run.sh` runs LÖVE under Xvfb with OpenAL Soft's `wave` driver
(`ALSOFT_CONF` file with `drivers=wave` and `[wave] file=<path>`; verified to work: the file contains exactly what the game plays) and
`analyse.lua` reports peak, RMS per time window, clipping count, silence runs. LÖVE needs a way to play a scripted heat with sound for
that: the integrator provides the app wiring later (flag `--audiotest`); until then your capture tool may drive `Audio` directly from
a tiny `love` script in `tools/audio/capture/main.lua` (a self-contained LÖVE game folder that requires the repo's `src`).

## 3. Stream B: audio content (tools/audio/synth/{sfx,crowd,music}.lua, src/audio/{crowd,music}.lua, tests/audio/*)

Own: `tools/audio/synth/{sfx,crowd,music}.lua` (and helper modules in `tools/audio/music/*.lua` for data/patterns),
`src/audio/crowd.lua` (layer logic, pure: `Crowd.new(opts)`, `:update(dt, state) -> list of {cue, gain, pitch}` commands that stream A's mixer
executes; define the command format in your report), `src/audio/music.lua` (pure: track selection by `ctx.mode`, race music only
when `music_in_race`, ducking requests, loop points from the manifest, jingle sequencing), `docs/g3/AUDIO.md` sections "Content, provenance, regeneration".

Produce EVERY id in `Catalog.allFiles()` for the groups sfx, crowd, music (engine group is stream A). Quality bar: designed sounds,
not test beeps: punchy start-lamp, a tape release that "whips", metal-fence impacts, body falls, gravel, crowd that reads as a crowd
(layered filtered noise bursts with formant-like shaping, not white noise), referee horn/bell/flag. Music (original, late-1990s
arcade racing, energetic arcade rock with an electronic edge, about 130 BPM): title/menu theme with a distinctive hook (loop,
about 32 to 40 s), attract variation (more drive), race loop (sparser, sits under the engines), results jingle ~4 s, podium fanfare ~9 s,
record sting ~2 s, rematch tag ~3 s. Compose as DATA (patterns/notes in `tools/audio/music/*.lua`) rendered by the baker: subtractive
saw/pulse leads with a distortion stage as the "guitar" voice, bass, synthesised kit (kick, snare, hats, crash), light arpeggio and
pads. Keep arrangement tight and levels sane (music bus -12 dBFS peak budget in menus). Loops must loop seamlessly (tails that ring
into the start, whole-bar length, loop points recorded in the item `loop` field). Be honest in the report about how it sounds in
terms you can measure (spectrum balance, dynamics, loop seam metric).
Tests (`tests/audio/test_content.lua` etc.): catalogue vs manifest agreement, format checks (rate, mono, non-silent, peak < 0, loop
seam), size budget, no NaN, music length is a whole number of bars at the stated tempo, determinism (bake twice, same samples).

## 4. Stream C: persistence, records, eligibility (src/store/*, src/arcade/eligibility.lua, tests/store/*)

Plan section 6 is the design. Own: `src/store/{codec,store,records,settings,migrate}.lua`, `src/arcade/eligibility.lua`, `tests/store/*`,
`docs/g3/RECORDS.md`. No LÖVE in any of them; the filesystem is an injected interface:
`fs = { read(path) -> string|nil, write(path, string) -> ok, err, exists(path) -> bool, remove(path), copy? }` (LÖVE glue = ~15 lines in the
integrator's `src/store/love_fs.lua`; you provide an in-memory fake `src/store/memfs.lua` with failure injection: unwritable, full disk,
truncated reads, partial writes).

```lua
local Records = require("src.store.records")
local r = Records.new{ fs = fs, now = function() return unixtime end, path = "records.dat" }
r:load()                                   -- never throws; sets r.notice = nil | "corrupt_recovered" | "newer_version" | "unreadable"
r:top(stadiumId, profileId, kind, n)       -- kind "lap" | "heat"; list of {ms, colour, players, time}, best first, max 5
r:submit(stadiumId, profileId, kind, {ms=, colour=, players=, time=}) -> rank | nil   -- inserts if in top 5; persists immediately
r:persistFailed()                          -- true while the last write failed (UI shows RECORDS NOT SAVED); backoff 30 s via now()
r:best(stadiumId, profileId, kind)         -- ms | nil
local S = require("src.store.settings")
local s = S.new{ fs = fs, path = "settings.dat" }; s:load(); s:get("volume_master") ; s:set(k, v) ; s:save()
-- keys (validated, defaults, ranges in the module): volume_master/engines/effects/crowd/music 0..10, muted, music_in_race (default false),
-- last setup {competition, heats, profile, difficulty, tieBreak, look}, look "day"|"night"
```
Format, validation, versioning, `.bak`/`.corrupt` handling, newer-version never overwritten, no `load`/`loadstring`/`dofile`/`require` on
saved data (a test greps the sources for it), parser fuzz tests. The format is the text format of plan section 6 (keep `SPEEDWAY-DATA
<kind> <version>` header, `crc` line, strict field validators). Settings share the codec.

`src/arcade/eligibility.lua` (pure): the plan's section 6 rules.
```lua
local E = require("src.arcade.eligibility")
local obs = E.observer(slots)               -- one per heat; feed it every frame step: obs:onEvents(world.events, heat) once per sim tick
E.heatRecord(heat, slot, obsState, ctx) -> nil | { kind="heat", ms=..., colour=..., players=... }
E.lapRecords(heat, slot, obsState, ctx) -> list of { kind="lap", ms=... }   -- only clean laps
-- ctx = { demo=bool, devUsed=bool, handedOver = {[slot]=true}, players = n, humans = {[slot]=true} }
```
Read `src/sim/{heat,laps,referee,crash}.lua` to get the real field names (`entry.rawTime`, `Laps.lapTimes`, decisions, `rider.fall`...);
test with real headless Sessions (see `tests/test_session.lua` for how to run one fast) as well as hand-made fakes. A heat that is
restarted discards earlier laps. AI-only, demo, void, penalty, excluded, hand-over and dev-used heats never produce entries.

## 5. Stream D: arcade core (src/arcade/{nav,setup,machine,idle}.lua, config/arcade.lua, tests/arcade/*)

Plan sections 3 and 4 are the design; this section fixes the interfaces the screens stream and the integrator code against.
Own: `config/arcade.lua`, `src/arcade/{nav,setup,idle,machine}.lua`, `tests/arcade/*`, `docs/g3/ARCADE.md` (state table as built,
command list, timer table). Eligibility is stream C's. No LÖVE.

`config/arcade.lua`: all timers and policy values of plan 3.1, join window, attract page lengths (title 10, demo <= 30, records 8,
howto 6), nav repeat (0.40 / 0.12), stuck threshold 20 s, `attract_volume = 0.5`, `operator_quit = false`, `max_sources`, `scale(config, k)`
helper returning a copy with all durations multiplied (smoke tests).

`Nav` (pure): `local n = Nav.new(cfg)`; `n:update(dt, physical, focused) -> events`, where `physical[slot] = {left,right,up,down,a,b}`
(what `Router:physical(slot)` returns; a missing pad is passed as an all-false table) and `events` is a list of `{slot=, key="up|down|left|right|a|b"}`
created from fresh edges only (A/B never repeat; directions repeat after 0.40 s then every 0.12 s; opposite directions cancel, last
pressed wins; stuck input > 20 s ignored until released). `n:disarmAll(physical)` = re-arm on screen transition (anything held must be released
once first). `n:active(slot)` = the station currently has any non-neutral, non-stuck control (idle logic; held throttle counts). `n:held(slot, key)`.
Focus loss: reports nothing, on regain disarms everything held.

`Setup` (pure): see plan 4.2. `Setup.default()`, `Setup.validate(t)`, `Setup.COMPETITIONS` (ordered rows: quick 1, mini 4, gp 8, championship 12,
custom n 1..15 with `Setup.estimateSeconds`), `Setup.cycle(setup, field, dir)`, `Setup.sessionOpts(setup, seats, seed) -> opts for Session.new`
(heats, humans = joined slots ascending, profile, difficulty number via the same table as main.lua easy .2 / medium .5 / hard .85, tieBreak, seed),
`Setup.seedFor(base, counter)`.

`Machine`: `local m = Machine.new{ config=, setup=<persisted or nil>, baseSeed=, clock-free }` and `local cmds = Machine.update(m, dt, navEvents, ctx)`.
Pure and deterministic given its inputs. `ctx` (all optional-safe): `{ active = {[slot]=bool} (Nav:active), focused = bool, padsLost = {slots},
race = { state = "heat|result|standings|final", phase = <heat.phase>, humansActive = {[slot]=bool}, finished = bool }, demoFinished = bool,
records = { saved = bool } }`. It returns a list of plain-data commands for the integrator, in order:

```
{cmd="newSession", setup=<validated Setup>, seats={slots}, seed=n, demo=bool, look="day|night", profile=..., reason="start|rematch|demo"}
{cmd="endSession", reason="abandon|leave|idle|demoDone"}          -- discard the Session, no records, no results screens
{cmd="advance"}                                                  -- Session.advance (result->standings->next heat | final), then latch
{cmd="handOver", slot=n, reason="idle|lost"}                     -- Session.handOverToAI
{cmd="requireRelease"}                                           -- Devices.requireRelease(): re-arm gameplay latch (heat start, resume)
{cmd="persist", what="settings"}
{cmd="cue", name="ui_move"|...}                                  -- audio UI cue (catalogue ids; also result/standings/podium/record/rematch/heat_start)
{cmd="mode", mode="silent|attract|menu|race|result|podium"}      -- audio context
{cmd="look", look="day|night"}                                   -- stadium look for the next session / demo
{cmd="quit"}                                                     -- only when config.operator_quit and an operator quit was requested (never from gameplay)
```

View model (plain fields on `m`; the screens stream reads them, never writes):

```
m.state   "boot" | "attract" | "join" | "mode" | "options" | "race" | "podium" | "rematch"       m.t  seconds in this state
m.page    attract only: "title" | "demo" | "records" | "howto"       m.pageT seconds in the page   m.pageIndex
m.seats   [1..4] = { joined = bool, joinT = seconds since joining (pop-in animation), idleWarn = false|seconds }
m.host    slot | nil
m.setup   { competition = "quick|mini|gp|championship|custom", heats = n (used by custom), profile = "arcade|simulation",
            difficulty = "easy|medium|hard", tieBreak = bool, look = "day|night" }
m.menu    { modeSel = 1..5, optSel = row index, optRows = ordered list of { id = "profile|ai|tiebreak|time|heats|audio|start", ... },
            audioSel = 1..8, audioOpen = bool, rematchSel = 1..3 (RACE AGAIN, CHANGE SETUP, LEAVE),
            rematchConfirm = nil | { [slot] = secondsLeft } }
m.overlay nil | { kind="still_there", remaining=sec } | { kind="controller_lost", slots={..}, remaining=sec, canHandOver=bool }
          | { kind="focus", remaining=sec } | { kind="seat_idle", slot=n, remaining=sec } | { kind="records_unsaved" }
m.notice  nil | { text="SEAT 2 LEFT", t=age }        m.transition nil | { kind="wipe"|"fade", t=0..1, toState=... }
m.demo    { on = bool, seed, look, profile, t }       m.race { state, humansActive }   m.podium { t, canContinue }
```
The machine is a fixed table of states with explicit exits (plan 3 tables), at most one state change per update, re-arm via `Nav:disarmAll`
(the integrator calls it when `cmds` contains a state change; expose `m.stateChanged` counter). Everything driven by `dt` and `ctx`;
timers from `config/arcade.lua`. Required tests: plan section 11 "Machine", "Input", "Policy", "Setup" rows (fuzz included, with a computed
bound on the time to reach ATTRACT after input stops).

## 6. Stream E: arcade screens (src/render/arcade_screens.lua + helpers, tests/screens/*)

Starts after stream D publishes the view model code (the integrator will hand you the merged `src/arcade/machine.lua`); until then
build against the view model above with hand-made fake `m` tables. Own: `src/render/arcade/*.lua`, `src/render/arcade_screens.lua`,
`tests/screens/*`, `docs/g3/SCREENS.md`. May edit `src/render/ui.lua` (branding D1: the logo says SPEEDWAY with no '96 plate; keep every existing
call site working) and the single HUD string in `src/render/raceview.lua` (`SPEEDWAY '96` -> `SPEEDWAY`), nothing else in existing render code
except by adding functions; the existing result/standings screens keep their look. The stadium signage is NOT touched (decision D1).

API: `local AS = require("src.render.arcade_screens")`; `AS.draw(L, m, env)` draws the whole current arcade state on a logical canvas
(`L` = layout as in `src/render/layout.lua`, 640x512 and 512x384), `env = { time = animation seconds, records = {top = fn(kind, profile) -> list},
settings = <settings accessors>, session = <Session or nil>, art = <stadium art or nil>, anim = <animTime> }`. Screens: title (animated:
parallax stadium, four helmet-coloured bikes racing past using the baked bike atlas via `src/render/bikes.lua`, floodlight sweep, dust,
blinking PRESS A, "1 TO 4 PLAYERS"), records page, how-to-play page (A = throttle, B = slide / clutch, joystick = steer; drawn controls
diagram), JOIN (four seat cards with helmet sprite pop-in, A JOIN / B LEAVE, host marker), MODE rows with duration estimates, OPTIONS rows
(values with arrows) and AUDIO page (volume bars), PODIUM (reworked final: podium steps, trophy, record banners) + REMATCH menu, overlays
(STILL THERE? countdown, CONTROLLER LOST with controller-only text, focus lost, seat idle, RECORDS NOT SAVED), transitions (chequer wipe,
fade). Demo mode draws the race underneath with a small "DEMO" / "PRESS A TO PLAY" marquee on top: the integrator draws the race, you
draw the overlay: `AS.drawDemoOverlay(L, m, env)`. Fast, readable at a glance, big type from `Bigfont`/`PixelFont` (existing G2
design language). Everything pure drawing: no allocations per frame in hot paths beyond small tables (reuse), no per-frame canvas creation.
Tests: inside LÖVE (`love . --test` under Xvfb, guard with `if not (love and love.graphics) then return end` so the plain Lua runs skip) render every screen at both
resolutions, assert no error, text bounds inside the canvas (use `PixelFont.width`/`Bigfont.width` to check strings fit), and save PNG
screenshots for the report with a dev helper `tools/capture.sh`-style script `tools/shots_arcade.sh` writing `docs/g3/shots/*.png`.
