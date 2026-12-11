# G3 audio

This file has one section per stream. **Engine and runtime** (below) is stream A: the audio core, the engine sound and the
proof tools. Stream B adds "Content, provenance, regeneration" (every other sound, crowd and music logic). Both streams
create this file in their own branch, so the integrator merges them by concatenation (stream B's head, then this section).

## Engine and runtime

### What this is

`src/audio/` is the whole runtime sound layer behind one small API (CONTRACTS section 2): it reads the real simulation, derives
an engine speed (rpm) per rider, plays the baked engine loops and the event sounds through an injected backend, and never
writes to the simulation. `tools/audio/synth/engine.lua` is the baker of the engine group (24 loops, 5 one-shots, 1.07 MB).

| File | Role |
|---|---|
| `src/audio/init.lua` | `Audio.new{backend, manifest, config, settings, seed}`, `update(dt, ctx)`, `cue(name, params)`, `setVolumes`, `focus`, `stats`, `stopAll`; the crowd/music hook protocol (header of the file) |
| `src/audio/backend_love.lua` | the real backend (`love.audio`); `load` is pcall-wrapped, `setRolloff(0)` (pan only, no distance attenuation) |
| `src/audio/backend_null.lua` | recording fake with a virtual clock, failure injection, optional real sample mixing (`render`) for the offline render |
| `src/audio/loader.lua` | builds every pool at load time (the only place that creates sources) |
| `src/audio/voices.lua` | slots, per-cue polyphony, global source cap with priority stealing, loop channels with tokens, watchdog, error back-off |
| `src/audio/mix.lua` | five buses (master, engines, effects, crowd, music), mute, focus fade, pause fade of the engines, ducking, level budget |
| `src/audio/observe.lua` | read-only snapshot of a `Session` for the audio layer (reused tables, no per-frame allocation) |
| `src/audio/engine_model.lua` | rpm, load, gain, rasp of one engine from simulated state (pure, unit-tested) |
| `src/audio/engine_voice.lua` | anchor choice with hysteresis, ON/OFF layers, same-phase crossfade, flutter, per-rider detune |
| `src/audio/cues.lua` | real state and events to cue commands (the cue table of plan 5.3) |
| `src/audio/prng.lua` | own seeded generator (the audio layer never touches `src.core.rng` or `math.random`; a test greps for both) |

### Wiring (for the integrator)

```lua
local Audio = require("src.audio")
local audio = Audio.new{
  backend  = require("src.audio.backend_love").new(love),
  manifest = love.filesystem.load("assets/audio/manifest.lua")(),
  config   = <config/arcade.lua table>,        -- max_sources, watchdog_period, attract_volume, stream_music, stream_seconds (all optional)
  settings = <volumes table or a store with :get("volume_master") ...>,
  seed     = <int>,
}
-- once per rendered frame, AFTER the simulation steps of that frame:
audio:update(dt, { mode = "race"|"attract"|"menu"|"silent", session = <Session>, events = <concatenated world events of the
                   frame>, humans = { [slot] = true }, paused = bool, demo = bool, screenT = seconds })
audio:cue("heat_start")            -- when a heat is (re)built; "session_end" stops everything; any catalogue id plays that sound
audio:focus(false)                 -- window lost focus: master fades out in 0.25 s
audio:setVolumes{ master = 8, engines = 8, ... muted = false }
```

* `events` are the lists `Session.step` returns (types `contact`, `fall`, `recover`); the game must concatenate the
  events of the 120 Hz steps of one frame (a reused table is fine). Without them the engine sound still works; only
  collisions, falls and recoveries stay silent.
* `ctx.silentSlots` (`{ [slot] = true }`) is a tool aid (the solo render mutes the three AI engines); the game does not set it.
* Everything is wrapped in `pcall`: an error is counted in `audio:stats()` (`frameErrors`, `errors`, `lastError`) and never
  reaches the game loop. After 12 backend errors within one second the layer goes quiet for a second and carries on.

### Engine sound: how it is made

A four-stroke single fires once per two crank turns, so the pulse rate is rpm / 120 Hz (3000 rpm = 25 Hz). A speedway bike has
one fixed gear and no clutch after the start, so after the launch the engine speed *is* the road speed.

**Baker** (`tools/audio/synth/engine.lua`, 44.1 kHz internally, decimated to 22.05 kHz). One firing pulse = a low thump (a
damped chirped sine), a mid noise burst, a hi crack burst and a click, excited into an open-megaphone pipe model (parallel
band-pass modes, two reflections off the open end, an asymmetric saturator for even harmonics) and then high-pass 52 Hz, low-pass
and a soft limiter. Gear/cam whine sits at exact multiples of the pulse rate. Per pulse: its own noise texture, amplitude and
timing jitter (loose and lopey at idle, tight near the limiter). Two **characters**, `tight` (crisp, high) and `deep` (fat, low),
each with 6 **anchors** (2200, 3200, 4600, 6400, 8400, 10400 rpm) and two layers: **ON** (firing under load) and **OFF**
(overrun: weak compression pulses, popping and crackle). For one anchor, ON and OFF share length, pulse positions and jitter,
so they can be crossfaded without a flam. Loop length = a whole number of pulses (K = 19, 27, 36, 48, 60, 70; 0.8 to 1.04 s),
synthesised circularly (three copies, the last one kept, so pulse tails wrap and every filter is in its periodic steady state),
then matched to an octave-band shape. One-shots: `launch_bark_1/2`, `stall`, `restart_bark`, `limiter_stutter`.
Tuning knobs: the `P` table at the top of the file (characters, `pulses`, `loopRmsDb`, `peakLimitDb`, `offRelDb`, `limitKnee`, ...).

**Runtime** (`engine_voice.lua`). Per frame the model gives rpm, load (1 = firing, 0 = overrun), gain and rasp (roughness).
* Anchor = the nearest in log rpm with 5 % hysteresis; pitch = wanted pulse rate x the loop's pulse period, so pitch moves
  smoothly inside an anchor (0.4 to 2.2 limits, normally within +-20 %).
* ON gain = sqrt(load), OFF gain = sqrt(1 - load): throttle lift crossfades firing to overrun.
* An anchor change starts the new loop at the **same pulse phase** (seek to the pulse index and fraction mapped into the new
  loop) and fades the old one out over 120 ms, equal power, at most two fading sets. If `seek` does not work on a platform the
  double pulse is accepted (tested through the null backend with `seekWorks = false`).
* Rasp adds a small random pitch and gain flutter (slides and wheelspin sound torn, not smooth); a slow per-rider drift keeps
  two bikes at the same rpm from beating forever.
* Rider identity: slot 1 `tight` x0.96, slot 2 `deep` x1.04, slot 3 `tight` x1.07, slot 4 `deep` x0.93 (character and detune).
* Gain rule (plan 5.2): in a game with exactly one human his own bike is +3 dB and the AI bikes -3 dB, otherwise all equal.
* A crash collapses the gain within 70 ms with a 28 % pitch spike over 60 ms, the engine is silent while `rider.fall` is set, a
  recovery plays `restart_bark`, resets to idle and fades the engine in over 0.3 s. A red flag drops every engine to idle; after
  the chequered flag a rider lifts, the load drops and the rpm falls to idle over 4 s.

### rpm derivation: which simulated fields, and the audit

The physics was not touched. `engine_model.update(m, dt, inp)` reads only these fields (all via `observe.lua`):

| Input | Source | Use |
|---|---|---|
| `bike.clutch`, `bike.revs` | `src/sim/bike.lua` | held on the clutch (before the tape): rpm = idle + (limit - idle) x revs |
| `bike.launchT` | idem | a launch is in progress; the clutch release edge plays `launch_bark` |
| `bike.speed` | idem | racing: road rpm = idle + (limit - idle) x speed / 16 |
| `bike.throttle` | idem | load; droop with the throttle closed |
| `bike.spin`, `bike.gripUse` | idem | wheelspin excess (+10 % rpm) and rasp |
| `bike.alphaR`, `bike.sliding`, `bike.beta` | idem | slide excess (+6 %), slide loop |
| `bike.impact`, `bike.onGrass`, surface looseness | idem, `sim.surface` | fence hits, gravel loop |
| `rider.fall`, `rider.out`, `rider.dist` | `world.riders[i]` | crash, silence, order, last lap |
| `heat.phase`, `heat.flag`, `heat.tape.state`, `heat.decisions`, `heat.laps`, `heat.startNo`, `heat.raceStartTick`, `heat.riders[i].finished/finishTick`, `world.tick` | `src/sim/heat.lua` | start procedure, referee sounds, bell, finishes |

Audit of a real all-AI heat (`tools/audio/` scripts, seed 3, arcade and simulation profiles):
* the clutch is held for about 5.4 s (650 ticks of 120 Hz) and `revs` rises to 0.82 to 0.91 with the AI, so the pre-start
  revving is real simulated state, not a timer;
* top speed is 14.8 to 15.0 m/s (arcade) and 14.5 to 14.9 m/s (simulation), hence `vRef` = 16 m/s for the limiter;
* `bike.spin` is true during 56 to 64 % of the racing ticks and `gripUse` is above 0.9 for 76 to 91 %: the rear tyre is
  nearly always at its limit under power, so wheelspin is the normal powered state and enters as a graded bonus, not as an event;
* `bike.sliding` is true 13 to 19 % (arcade) and 39 to 44 % (simulation) of the racing ticks.

Resulting rpm of the real heat through the model: idle 2300 on the grid, about 9000 while revving under the tape, 9.3k at the
launch sagging towards 8.2k and then rising, 7.6 to 8.6k in corners and up to 10.3k on the straights. Smoothing: attack 60 ms,
release 150 ms. Parameters: `EngineModel.PARAMS` (idle 2300, limit 10500, vRef 16, slip floor 7000, ...).

### Measured numbers

All from the baked files (`luajit tools/audio/engine_check.lua`) and from the real runtime (`tools/audio/runup.lua`).

* Engine group: 29 files, 1.07 MB (budget 1.2 MB); 22 050 Hz mono 16 bit.
* Loops (24): pulse rate by autocorrelation within +-0.6 % of the anchor for 22 of 24 (tight 2200 ON -1.7 %, deep 10400 OFF
  +1.2 %, the two weakest periodicities, 0.15 and 0.31); seam step ratio 0.02 to 0.25 (a click would be above 1); spectral jump
  at the seam 1.7 to 9.8 dB (limit in the tests 12 dB); loop peak -1.5 to -7.6 dBFS, ON RMS -15 dBFS (-16.6 where the peak limit
  bites), OFF RMS -19 dBFS. Centroid: tight 392 to 615 Hz, deep 225 to 337 Hz (ON loops, 8400/10400 rpm brightest).
  Most energy sits at 60 to 500 Hz (the table of band energies is printed by `engine_check.lua`).
* Level budget (null backend with the real samples through the real mixer, all volumes 10): four engines on the limiter
  under the clutch peak -9.7 dBFS (RMS -24.0), four racing at 15 m/s peak -12.4 dBFS, idling -17.7 dBFS. A test enforces
  "peak below -9 dBFS". `Mix.NOMINAL.engines` = 0.17 realises this. Honest note: the RMS is low (about -25 dBFS at full
  volume, -29 dBFS at the default volume 8) because the pulse crest factor is 12 to 15 dB; if the owner finds the engines
  too quiet, raise `Mix.NOMINAL.engines` (to 0.20, a peak of about -8 dBFS) or the default volume.
* Voices: a real heat with four engines plays 16 to 18 sources at peak (cap 32); the pools hold 84 sources with only the engine
  group baked (192 with the full catalogue) and never grow (`stats().created` is constant, tested).
* Cost: `audio:update` averages 0.2 to 0.3 ms per frame (LuaJIT and Lua 5.1) with four engines. The worst-frame numbers
  measured in this sandbox are meaningless (a control loop without any audio code shows the same 30 to 100 ms spikes).
* Pitch tracking through the whole chain (run-up render, steady windows of 0.4 s): median error 0.8 % of the wanted pulse
  rate, 90th percentile 5.3 % (17 windows).
* Real LÖVE: `tools/audio/capture/run.sh heat` plays 20 s of a real heat through `backend_love` and the real LÖVE audio path
  under OpenAL Soft's wave driver: non-silent (all volumes 10: RMS -29.3 dBFS, peak -14.2 dBFS), no silence longer than
  0.06 s, 16 sources at peak both by our counter and by `love.audio.getActiveSourceCount()`, no errors. `probe` verifies on
  the real path: seek before play (tone audible within 0.3 s), pan (left -9 dBFS against right -32 dBFS), pitch x2 (880 Hz
  measured) and an engine loop through `backend_love`.

### How to run, regenerate and check

```
luajit tools/audio/bake.lua engine                 # regenerate assets/audio/engine/* and the manifest (deterministic, ~2 s)
luajit tools/audio/engine_check.lua [--fresh] [--png DIR]   # pulse-rate, seam, peak/RMS, band-energy tables, spectrograms
luajit tools/audio/runup.lua solo out.wav [--png out.png] [--normalise]   # one bike: idle, blip, clutch revving, launch,
                                                   # acceleration, lifts, crash, restart (docs/g3/audio_samples/engine_runup.wav)
luajit tools/audio/runup.lua heat out.wav          # a real 4-bike heat
sh tools/audio/capture/run.sh heat|solo|probe [out.wav] [seconds]   # real LÖVE under xvfb-run + OpenAL wave driver + analysis
luajit tests/run.lua                               # the suite (tests/audio/* are registered in tests/audio/index.lua)
```

`docs/g3/audio_samples/engine_runup.wav` is the solo render (26 s, mono 22.05 kHz, 1.1 MB), normalised to peak -1 dBFS
for listening (the game itself plays about 10 dB quieter at volume 10; the report printed by `runup.lua` is the in-game level).

### Tests (`tests/audio/`)

`test_engine_model` (monotone rpm in speed, clutch revving, launch without collapse, lift lowers rpm and raises overrun, wheelspin,
crash within 80 ms, recovery, red flag, finish, fuzzed finiteness), `test_cues` (every cue from real phase/tape/flag/decision/
clutch/impact/contact/fall/recover state, once per edge, nothing on first sight, +-3 dB rule), `test_runtime` (pools never grow,
four distinct riders, anchor hysteresis, rev sweep, same-phase seek and the no-seek fallback, ON/OFF crossfade, crash and
recovery, red flag, pre-start revving, stopAll and state change, volumes/mute/focus/pause/ducking, watchdog, backend errors,
garbage input, missing engine assets, source cap and priorities, a scripted run and a fuzzed run with bounded voices),
`test_engine_assets` (catalogue agreement, 22050 Hz mono, loop length = whole pulses, phase-locked layers, pulse rate by
autocorrelation, seam, level, size), `test_integration` (no `math.random`/`core.rng`/wall clock in `src/audio`, only
read-only simulation requires, identical simulation hash with and without Audio attached in an AI heat and in a scripted
solo run with a crash, the session is bit-identical across `update`, deterministic sound for a seed, level budget, start
procedure order). The audio suite takes about 6.5 s (LuaJIT) and about 10 s (Lua 5.1).

### Limitations (honest)

* **Nothing here was judged by ear.** Realism was engineered with measurements: pulse rate, band energy, spectral shape, seams,
  level, spectrograms. Whether it sounds like a speedway bike is for the owner's listening: please judge
  `docs/g3/audio_samples/engine_runup.wav` first. The waveform is spiky (crest factor 12 to 15 dB), as a real exhaust is, but
  that is also why the loudness is conservative.
* Idle is a 1.04 s loop (19 pulses): over a long idle the repetition can be noticed; it is hidden by the slow drift, flutter and
  the load crossfade but not removed. A longer idle loop would cost 30 KB per second.
* The `tight` idle ON loop has weak periodicity (autocorrelation peak 0.15, pulse rate -1.7 %): the idle is deliberately lopey,
  with jitter and weak pulses; the autocorrelation check of the tests allows 2.5 %.
* Same-phase seek is verified in the null backend and in real LÖVE (`probe`: seek before play), but not under the browser build
  (love.js); if `seek` there turns out to be unreliable the fallback accepts a brief double pulse at anchor changes.
* The balance between the four engines and the effects/crowd/music (the stream B groups) has only been measured for the engine
  bus; the final mix is the integrator's and the owner's call (`Mix.NOMINAL`).
* The crowd/music hook (`src/audio/crowd.lua`, `music.lua`, optional, loaded with `pcall(require)`) follows the protocol in the
  header of `src/audio/init.lua`; it was written without consulting stream B, so check it against their modules when merging.
