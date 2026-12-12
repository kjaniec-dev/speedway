# G3 Arcade loop and audio: implementation plan (for approval)

Status: **APPROVED by the owner (all five proposed decisions D1, D3, D4, D5, D6 confirmed); implementation in progress on `g3-arcade-audio`.** Baseline: `main` at `e253dd8` (G2 closed, 256 tests, CI green). The branch
`g3-arcade-audio` is created from verified `main` only after this plan is approved. Fast Track: this plan and the final native
acceptance are the only two owner gates.

What was checked while writing this plan (so it is not guesswork):

| Fact | How it was established |
|---|---|
| The audio state a race exposes: `bike.speed/throttle/revs/clutch/sliding/spin/beta/alphaR/gripUse/impact`, `rider.fall`, `Surface.sample().loose`, `world.events` (`contact`, `fall`, `recover`), `heat.phase/tape/flag/decisions`, `Laps.lapTimes` | read the code (`src/sim/*`) |
| There is **no rpm and no wheelspin variable** in the simulation (`revs` only exists while the clutch is held) | read the code; audio derives both from existing state, no simulation change (section 5.2) |
| LÖVE 11.5 here can play audio headlessly and **OpenAL Soft's `wave` driver writes a real WAV of what the game plays** | ran it: `ALSOFT_CONF` with `drivers=wave` produced a valid file from a looping `Source` |
| No `oggenc`, `ffmpeg`, `sox` or numpy in the sandbox; LuaJIT 2.1, Lua 5.1, python3 (stdlib), Xvfb, LÖVE 11.5 are present | `which` |
| Positional audio in LÖVE works for mono sources only; a static source is fully decoded into RAM | LÖVE wiki (Source, Tutorial:Audio) |
| Browser audio behaviour (autoplay, pan, seek, glitches in the no-thread build) | **not verified**, a spike in slice S0 |

## 1. Scope in one paragraph

A self-contained arcade machine: boot, attract (title, AI demo races, records, how to play), join, mode, options, race, results,
podium, one-press rematch, back to attract; everything with joystick + A + B; inactivity and abandonment handled; a full audio layer
(dynamic engines, effects, crowd, music, five volumes); local records per stadium and profile; both resolutions. Racing controls,
physics, AI, rules and the G2 look are untouched.

## 2. Open owner decisions (the plan states a default for each; approving the plan approves the defaults)

| # | Decision | Default in this plan |
|---|---|---|
| D1 | **Branding.** BRIEF.md says the title is *Speedway*. "SPEEDWAY '96" survives in: `src/render/ui.lua:185-200` (logo lockup with a red "'96" plate, used by every result screen), `src/render/raceview.lua:760` (HUD bottom bar), and **venue signage** painted in the stadium: `stadiums/classic.lua:1,53,73`, `src/render/stadium/{areas.lua:238, stands.lua:388, infield.lua, spec.lua:33}`, pinned by `tests/test_stadium.lua:28`; plus docs (`docs/g2b/STADIUM.md`, `HUD.md`). | All **new** G3 screens say plain **SPEEDWAY**. Change only the two UI-level sites (`ui.lua`, `raceview.lua`) so the product name is consistent. Leave the stadium signage ("SPEEDWAY '96" as the fictional event name on the venue) untouched until G4's stadium work; it was part of the A1 to A4 acceptance. No other G2 visual changes. |
| D2 | **Join model.** The number of humans is not a menu: every station (player 1 to 4, fixed bindings) joins with its own A. 1 joined = Single Player, 2 to 4 = Local Multiplayer, AI fills the rest. | As described (section 3). |
| D3 | **Attract sound** in an office. | Attract plays music and demo engines at about half level (`attract_volume = 0.5`), operator-switchable to silent. Music during heats **off** by default (toggle in AUDIO). |
| D4 | **Records identity.** No initials entry (it is a third screen and a text-entry problem for a 2-button stick). | Entries show helmet colour, player count and date. Top 5 per table. Initials are a G4 candidate. |
| D5 | **Time Attack and Practice** (section 4.3). | **Not in G3.** |
| D6 | **Escape quits the game** (`Game:keypressed`). Wrong for an unattended machine. | Production build: Escape does nothing unless `config/arcade.lua: operator_quit = true`. Dev build unchanged. |
| D7 | **Package size.** | Audio adds at most 8 MB to the `.love` (budget, measured at the end of S6). |

## 3. Arcade state machine

One small explicit table in `src/arcade/machine.lua`, pure Lua 5.1 (no LÖVE), driven by `update(m, dt, navEvents, ctx)` and
returning data commands and audio/UI events. The race itself is **not** rewritten: the existing `Session` (heat, result, standings,
final) and the P1-01/P1-02 code in `Game` stay, wrapped as state `race`.

```
BOOT -> ATTRACT[title | demo | records | howto] -> JOIN -> MODE -> OPTIONS -> RACE[heat|result|standings] -> PODIUM -> REMATCH
          ^   any fresh A -------^                B back  B back     |  abandon / controller loss / idle   |   |
          +------------------------------------------------------------------------------------------------+---+ (leave, or timeout)
Overlays (not states): PAUSE(focus), PAUSE(controller lost), STILL-THERE?
```

| From | Input or condition | To | Rules |
|---|---|---|---|
| BOOT | assets ready (min 0.8 s logo, max 3 s) | ATTRACT/title | Never waits for input, also in the browser (audio just stays locked until the first gesture; section 8). |
| ATTRACT | fresh **A** from any station | JOIN, that station joined | The only interrupting input. Direction and B never interrupt (drift, vibration). Works during title, demo, records, howto. |
| ATTRACT | cycle timer | next page | title 10 s, demo up to 30 s of racing, records 8 s, how-to 6 s, repeat; page changes cross-fade 0.4 s. The demo is a real AI-only `Session` (seed from a fixed rotation, profile and look rotated), cut at 30 s or its finish. |
| JOIN | A on a free station | seat joined (max 4) | Seat bound to that station for the whole session. |
| JOIN | B on a joined station | that seat leaves; last seat gone: ATTRACT | |
| JOIN | host A, or 4 s with no new join | MODE | Join window restarts on each join, max 8 s total. Host = lowest joined slot. |
| MODE | host up/down, A | OPTIONS | Rows: QUICK RACE 1, **MINI CUP 4** (default, preselected), GRAND PRIX 8, CHAMPIONSHIP 12, CUSTOM 1 to 15, each with an estimated duration. Late join (A on a free station) is still possible here and on OPTIONS. |
| MODE / OPTIONS | host B | previous screen (MODE back to JOIN) | |
| OPTIONS | host | rows: PROFILE (Arcade / Simulation), AI (Easy / Medium / Hard), TIE-BREAK, TIME (Day / Night), HEATS (CUSTOM only), AUDIO, then **START** (preselected) | left/right change a value, up/down move, A on START begins. Values start from the last used (persisted). |
| OPTIONS | A on START | RACE | `Devices.requireRelease()` exactly as `Game.newSession` does today. |
| RACE | heat ends | result -> standings -> next heat, as in G1/G2 | A of any joined human continues after the 0.9 s anti-skip time (kept); results and standings auto-continue after the idle time below. |
| RACE | final heat done | PODIUM | Podium, trophy, records banners (existing final screen, reworked). |
| PODIUM -> REMATCH | A after 1.2 s (or auto after 8 s) | REMATCH | |
| REMATCH | RACE AGAIN (preselected) / CHANGE SETUP (B) / LEAVE | RACE / MODE / ATTRACT | One press for a rematch with the same seats, mode and options and a **new seed**. Several humans: after the host confirms, each other seat must press A within 5 s or its seat is released to AI (nobody is forced to wait for an absent friend). |
| any menu or screen | no input from any joined seat for the idle time | ATTRACT | Table below. |
| RACE (heat) | see abandoned races | ATTRACT | Never triggered by missing button *edges*. |

Seeds: base seed from the clock at boot (or `--seed`), plus a session counter; printed to the log, so a race is reproducible. The clock
is read only by the application layer, never by `src/sim`.

Direct launch: the existing options (`--humans`, `--heats`, `--profile`, `--smoke`, ...) keep starting a race directly, exactly as in
G2, so the whole G1/G2 smoke suite and tooling keep working unchanged. Plain `love .` (and the packaged build) runs the arcade loop.

### 3.1 Inactivity and abandonment policy (all in `config/arcade.lua`, seconds; the smoke build may scale them under `allow_dev`)

| Situation | Policy | Default |
|---|---|---|
| JOIN / MODE / OPTIONS / REMATCH, no input from any joined seat | visible countdown "STILL THERE?" for the last 10 s, then ATTRACT, seats cleared | 40 s idle |
| Result and standings screens | auto-continue (a result left alone is not a reason to lose the competition) | 20 s / 15 s |
| PODIUM / REMATCH unanswered | ATTRACT | 8 s + 20 s |
| **Heat, human controls all neutral** | "Activity" is *any non-neutral control state* (held throttle, a direction held, B held), **not** a new edge, so a rider holding A all lap is never idle. Only continuous neutral controls count, and only while the heat is `racing`. | warn at 20 s, hand that seat to AI (`Session.handOverToAI`) at 30 s; that seat's heat and the competition are then **ineligible for records** |
| All humans handed over or gone | abandon: fade to ATTRACT at once (no results screens, no records) | immediate |
| Focus lost (existing pause) | race pauses (kept); demo pauses; audio fades to silence; resume on a fresh press | after 60 s: abandon to ATTRACT |
| Controller lost (existing pause) | pause; **auto-resume on replug**; any *other* active seat holding B for 3 s hands the lost seat to AI; nobody left: auto-handover after 30 s then abandon. Keyboard Enter keeps working (dev/operator), but no recovery step needs a keyboard. | 30 s |
| Stuck input | a button or direction held more than 20 s is *stuck*: ignored by menus and activity timers until released (a stuck stick must not scroll a menu forever or keep the machine out of attract) | 20 s |
| Pad lost in a menu | that seat is released with a short notice | immediate |

Termination argument (tested, section 10): every state has a finite exit; the only states without a timer are race phases, which the
G1 rules already bound (timeout 180 s, restarts max 2).

## 4. Menus, input contract and setup

### 4.1 Input contract (`src/arcade/nav.lua`, pure, on top of `Router:physical`)

- **Navigation events** per station: `up down left right a b`, produced only from *fresh edges* of the physical state. A and B never
  repeat. Directions repeat after 0.40 s then every 0.12 s while held. Opposite directions cancel; with two directions the one that
  was pressed last wins (no diagonal ambiguity).
- **Re-arm on every transition**: when the machine changes screen, everything currently held on every station is *disarmed* until it
  has been released once (A, B and directions). This is the menu-side twin of the gameplay latch; the gameplay latch (P1-02) is still
  armed exactly where `Game` arms it today (heat start, rematch, resume), and the integration test reruns the carry-over scenarios
  through the arcade flow.
- **Ownership**: events carry the station slot. Menus obey the host only (lowest joined slot; passes on when the host leaves). Join
  and leave obey their own station. Result and podium continue on A from any joined seat. Simultaneous input in one frame is
  processed in slot order, at most one *state change* per frame (the second event is dropped, never queued across a transition).
- **Focus and disconnect**: an unfocused window reports nothing and nothing counts as a release; on regain everything held is
  disarmed. A removed pad is neutral; in menus it releases its seat.
- **B semantics**: JOIN leave, MODE/OPTIONS back, REMATCH change setup; in a race B stays the slide / clutch button and nothing else.
- No keyboard, mouse, third button or Start button is required anywhere; keyboard stays a development convenience.

### 4.2 Setup model (`src/arcade/setup.lua`, pure)

`{ seats[1..4], competition = quick|mini|gp|championship|custom(n), profile, difficulty, tieBreak, look }`, validated against
`Competition.PRESETS` (1 to 15) and the profile files. Persisted without the seats. `Session` is built from it by one function; the
existing `--heats/--profile/--difficulty/--tiebreak/--look` options feed the same model.

### 4.3 Time Attack and Practice: evaluated, not included

Time Attack needs a heat with absent riders: a new `Heat`/`Session` option to pre-exclude AI slots, plus HUD and result-screen changes
(three "excluded" cards must not appear), plus its own records and screens. That is not physics, but it touches the heat object, HUD
and results and adds a third record family. Practice is the G0 prototype class (`src/practice.lua`) whose visual parity with G2 is
still an open item (`docs/G2-ACCEPTANCE.md` section 5). Both would add a mode's worth of work to a milestone that is already
large. **Excluded**; nothing in the design blocks them: record keys carry an `event` field (`race` now), and setup has a mode slot.

## 5. Audio

Separation: `src/audio/` is a read-only observer. It takes a snapshot of the world (and the event list `Session.step` already returns)
after the simulation steps and never writes to it. Its randomness is its own small generator; it never requires `src.core.rng` or
uses `math.random` (a test greps for it; a second test hashes a whole competition with and without audio attached, simulation RNG
state included).

### 5.1 Architecture

| Module | Role | LÖVE? |
|---|---|---|
| `src/audio/engine_model.lua` | per-rider state -> `{ rpm, load, gain, rasp, spin, overrun }` (section 5.2) | no |
| `src/audio/cues.lua` | gameplay events and state transitions -> cue commands (section 5.3) | no |
| `src/audio/mix.lua` | five buses (master, engines, effects, crowd, music), mute, ducking, level budget | no |
| `src/audio/voices.lua` | pre-allocated source pools, priorities, stealing, hard caps, counters | no (backend injected) |
| `src/audio/crowd.lua`, `music.lua` | layer logic and the state -> track table | no |
| `src/audio/backend_love.lua`, `backend_null.lua` | real `love.audio` / recording fake used by tests | yes / no |

All sources are created at load; **no source or SoundData is created during play**. Cap: 32 concurrent sources on desktop, 24 on the
web build (config), counted by `voices` and asserted in tests. A watchdog (every 0.5 s) re-plays any loop that should be running but
is not (recovers from a suspended or restarted audio context).

### 5.2 Engine audio (the priority): offline-baked pulse-train loops, runtime crossfade and pitch

**Why this approach.** A speedway machine is a single-cylinder 500 cc four-stroke on methanol with an open pipe, one fixed gear and
no brakes: the sound is a hard, barking pulse at the firing rate (rpm / 120 Hz), very rich in rasp, with the throttle-lift crackle
and the launch howl as its signature. A runtime synthesiser would be costly on the interpreter-only browser build (no LuaJIT) and
risks glitches; recorded samples are not available and must not be borrowed. So: **model it offline, ship loops, play them cheaply.**
The baker is pure Lua like the G2 sprite baker, deterministic, with no dependencies.

**Baking (`tools/audio/synth/engine.lua`).**
- For each *character* (2 of them, "tight" and "deep", so riders are tellable apart beyond pitch) and each *rpm anchor*
  (2200, 3200, 4600, 6400, 8400, 10400: neighbours differ by 24 to 45 %, so runtime pitch shift stays within about +-20 %):
  render K firing pulses into a loop of exactly L samples (loop = whole number of pulses, no click).
- One pulse = a short low-frequency thump (damped sine plus harmonics) + a band-limited noise burst (exhaust blow-down), through an
  open-pipe resonator (2 to 3 ms feedback delay, ringing) and a soft saturator. Per-pulse jitter (about 3 % amplitude, 0.5 % timing)
  from a seeded generator creates the rasp; high end rolled off above about 5 kHz so four engines are not fatiguing; rendered at 44.1 kHz
  and decimated to 22.05 kHz mono.
- Two loops per anchor, **phase-locked by construction** (same L, same pulse positions): **ON** (full pulses, valvetrain whine) and
  **OFF** (overrun: weaker pulses plus random pops and crackle). Total: 2 characters x 6 anchors x 2 = 24 loops of about 0.8 s, about
  0.85 MB.
- One-shots in the same family: `launch_bark` (clutch dump), `stall`, `restart_bark`, `limiter_stutter`.

**Runtime per rider** (`engine_model` + `voices`): 
- `rpm`: before the tape, from `bike.revs` (clutch held) or, for the Arcade auto-clutch, a slewed ramp driven by throttle; racing: idle +
  (limiter - idle) x `speed / vTop`, plus a **wheelspin term** from throttle against rear grip use (`gripUse`, `alphaR`, low speed) so a
  launch or a throttle-slide revs up beyond the road speed. Smoothed with a 60 to 90 ms slew so pitch moves naturally, with a faster
  attack than release. All of it is derived from existing fields; slice S5 starts with an audit of which field is best (and records the
  result in `docs/g3/AUDIO.md`). If an input proves unusable the fallback is audio-side estimation, never a simulation change.
- Voice = the anchor nearest to the rpm (hysteresis), played as ON and OFF sources with `setPitch(rpm / anchorRpm)` and gains from
  throttle/overrun. Two sources per rider in steady state. When the anchor changes, the new loop starts at the *same phase* (`seek` to
  the old position scaled by `L_new / L_old`) and crossfades over about 120 ms; if `seek` proves unreliable in the web build, the double
  pulse for 120 ms is accepted (it is masked by the hysteresis).
- Gain: own bike +3 dB, AI -3 dB in a one-player game, equal in multiplayer; sliding and wheelspin add rasp and gravel layers
  (below); riders that are out of the heat are silent.
- Stereo: mono sources placed with `Source:setPosition` (listener fixed, `x` from the world position across the track, attenuation
  disabled) where the platform supports it; otherwise centred. Verified in S0, never required.
- Crash: `fall` event -> pitch spike and gain collapse within 80 ms (wheel off the ground), scrape loop while sliding, then silence
  (engine dead while `rider.fall`); `recover` -> `restart_bark` and fade-in. Red flag: all engines drop to idle. After the finish:
  throttle-off overrun fading to idle.
- Four voices stay distinct through character (2 sets), a fixed per-slot detune (+-4 %, +-7 %), pan and the per-rider gain rule.

**Mix budget** (checked offline and by capture, section 10): four engines at full load peak at most -9 dBFS on the engine bus, effects
-6, crowd -18, music -12 (menus) or -20 (race, when enabled), master default 0.8, no clipping on the summed output; ducking: music
-6 dB for 1.5 s under start, crash and finish cues.

### 5.3 Effects, crowd and music

| Cue | Driven by (real state, never a timer of its own) |
|---|---|
| Start machine, red lamp, tape release, green | `heat.phase` grid -> ready (lamp), `heat.tape.state` down -> rising (release), `flag` green (horn). No fixed "3-2-1" is invented: the real start is a seeded random delay, and the sound follows it (lamp tone, rising crowd tension in `tape`, release whip). |
| Launch | per rider `bike.clutch` true -> false; scaled by `launchK` |
| Tyre slide | looped layer per rider: gain from `alphaR`/`sliding`, pitch from speed |
| Gravel and dirt | looped layer: gain from speed x `Surface.sample().loose` and slip; roost bursts on wheelspin |
| Minor / major impact | `contact` events: closing speed bands (1 to 4 / above); fence hit from `bike.impact` and `fall.cause == "fence"`; panned to the contact |
| Crash, recover | `fall` (serious variant when `serious`), `recover` |
| Race stopped, restart, warning, penalty, exclusion | `heat.decisions` (RACE_STOPPED, RESTART, WARNING, TIME_PENALTY, EXCLUDED, FALSE_START, TAPE_CONTACT) |
| Last lap, finish | leader enters the last lap (bell, same predicate as the HUD banner), each rider finishing, chequered flag |
| Heat result, podium, record | state `result`, `final`, a new entry from the records module |
| Menu move / confirm / back / join / leave / error | machine events |

Polyphony per cue is capped (pre-cloned sources; oldest or lowest priority is stolen). Roughly 60 effect files, 22.05 kHz mono WAV,
about 1.8 MB.

Crowd (`crowd.lua`): bed of two background loops (8 s, different lengths so they never line up), an *anticipation* layer whose gain and
pitch rise through `ready`/`tape` and drop at the release, reaction one-shots (gasp on a crash, cheer on a lead change from
`Heat.order`, roar on each finish, rising swell and bell on the last lap, applause loop on the podium). Each reaction has a cooldown
and 3 variants chosen round-robin with a little gain/pitch variation from the audio generator; bus level stays low so it never masks
the engines.

Music (original, late-1990s arcade racing, energetic arcade rock with an electronic edge; **no sampled or borrowed material**):

| Track | Use | Length |
|---|---|---|
| Title / menu theme (distinctive hook, about 130 BPM) | title, JOIN, MODE, OPTIONS | 40 s loop |
| Attract theme (variation of the title theme, more drive) | demo races and records pages | 40 s loop |
| Race loop (sparser, below the engines) | heats, only when enabled | 40 s loop |
| Results jingle, podium fanfare, record sting, rematch tag | results, final, record, rematch | 4 s / 9 s / 2 s / 3 s |

Composition lives as data (patterns) in `tools/audio/music/*.lua` and is rendered by the same baker (subtractive saw/pulse leads with
a distortion stage for the guitar-like voice, bass, synthesised kit). Everything is original and reproducible. **Honest risk:** a
synthesised soundtrack can sound thin; mitigation is to keep it short, behind the engines in the mix, and make tracks replaceable
files (`assets/audio/music/<id>.*` plus loop points in the manifest) so better material can be swapped in later without code changes.

Formats: all effects and engine loops 22.05 kHz mono 16-bit WAV, `static`. Music: Ogg Vorbis if an encoder is available to produce
them (slice S0 checks; the files are checked in, the game needs no encoder), otherwise 22.05 kHz mono WAV, decided by the size budget.
Same loader either way.

### 5.4 Controls

Five independent volumes (master, engines, effects, crowd, music; 0 to 10 steps) and mute, on an AUDIO page reachable from OPTIONS,
persisted in `settings.dat`, applied on load. `music_in_race` toggle (default off). Operator-level `attract_volume` in
`config/arcade.lua`.

### 5.5 Provenance and regeneration

`docs/g3/AUDIO.md` (like `docs/g2b/ASSETS.md`): every file is generated by `tools/audio/bake.lua` from source in the repository; no
third-party samples, recordings, fonts or music. `tools/audio/MANIFEST` lists each file with its generator, parameters, seed and
SHA-256. Regenerate: `luajit tools/audio/bake.lua [engine|sfx|crowd|music]`. Floating-point libraries differ between platforms, so
the CI check (`tools/audio/verify.lua`) compares a fresh bake with the checked-in files **within +-1 LSB** rather than by hash; exact
hashes are documented for the reference machine only.

## 6. Records and persistence

**Where.** `love.filesystem` only (save directory of identity `speedway`); never `load`, `loadstring`, `dofile`, `require` on anything
read from the save directory. Modules: `src/store/codec.lua` (pure, strict parser and writer), `store.lua` (filesystem access behind
an injected interface so tests use a fake), `records.lua`, `settings.lua`.

**Format.** Plain UTF-8 text, versioned, not Lua:

```
SPEEDWAY-DATA records 1
lap  <stadium> <profile> <ms> <colour> <players> <unixtime>
heat <stadium> <profile> <ms> <colour> <players> <unixtime>
crc 1A2B3C4D
```

Strict per-field validators (ids `[a-z0-9_]{1,24}`, time 20 000 to 600 000 ms, colour from the four helmets, players 1 to 4); invalid
lines are dropped, never repaired; unknown keys are ignored (forward compatibility). **Versions**: older versions are migrated by a
table of pure functions (v1 is the first, a fixture-based test proves the mechanism); a *newer* version is read best-effort and the
file is then **never overwritten** (no downgrade data loss). **Corruption**: a bad checksum or unreadable file falls back to the
`.bak` copy, then to empty defaults; the corrupt file is copied once to `*.corrupt`. **Writes**: write `.bak`, verify by reading it
back, then write the main file, on each new record (not every frame). **Failure**: if the directory is not writable (read-only
volume, full disk, browser storage denied), play continues with in-memory records, one non-blocking notice "RECORDS NOT SAVED" on the
podium and records screens, no crash, no retry storm (backoff 30 s).

**Keys.** `records[stadiumId][profileId]` with ids taken from `trackDef.id` and `config/profiles/*.lua`; nothing in the code names
`classic` (a test builds a second fake stadium and profile and checks isolation). Reserved field `event = "race"`.

**Eligibility** (`src/arcade/eligibility.lua`, pure, decided from the heat and a per-session integrity record kept by the machine):
- Human rider, session not a demo, `build.allow_dev` false or no dev feature used in the session (`--dev`, tuning overrides,
  `--fallat`, time scaling, step mode, `--slide` override, hand-over of any seat to AI during that heat, abandonment).
- **Best heat time**: heat outcome `finished`, the rider finished, not excluded, **no time penalty**, time from tape rise
  (`entry.rawTime`); restarted heats count from their last start.
- **Best lap**: a lap from `Laps.lapTimes` in a heat that was not void, in which the rider did not fall or reposition and got no
  cutting, tape or false-start decision during that lap (tracked by a small observer of events and decisions; laps before a restart
  are discarded with the restart).
- AI-only runs, demo races, void or classified-only heats and heats with an ineligible rider never create entries.
- Difficulty does not partition records (documented); profile does.

Settings (`settings.dat`, same codec): volumes, mute, music-in-race, last setup, look.

**Browser:** same code path through `love.filesystem`; love.js maps the save directory to browser storage. Feasibility (survives a
page reload, behaviour when storage is denied) is tested in S0 and reported separately from desktop; it is not assumed.

## 7. Presentation

All new screens are drawn with the existing `Ui` toolkit, `Bigfont`, `PixelFont`, the baked bike atlas and the Classic stadium, on
the same grid logic as `Screens.geom` for 640x512 and 512x384 (a test renders every screen at both sizes and checks text stays on
screen and prompts are readable).

- **Title**: original lockup in the G2 language (gold italic outlined "SPEEDWAY", chequered strips, floodlight sweep), the four helmet
  colours racing across a parallax stadium with dust, blinking **PRESS A**, "1 to 4 players". Procedural, no new art assets.
- **Join**: four seat cards with helmet sprites that pop in on join, "A JOIN / B LEAVE", host marker.
- **Mode, Options, Audio**: big rows with a side panel (estimated duration, profile chip), values with arrows, volume bars.
- **Podium and records**: the G2 final screen extended with record banners and the rematch menu (RACE AGAIN / CHANGE SETUP / LEAVE);
  records pages (best lap, best heat per profile) used both in attract and after a race.
- **Overlays**: STILL THERE? countdown, controller lost (with the controller-only recovery text), focus lost, RECORDS NOT SAVED.
- **Transitions**: 0.3 to 0.4 s chequer wipes and fades; all presentations skippable with A after 0.9 s.
- Day/night: selectable in OPTIONS; the demo rotates them. Changing `look` rebuilds the stadium canvases under a fade; if the measured
  rebuild is above about 250 ms both looks are built once at boot instead (measured in S2, section 11).

## 8. Browser considerations

Preserve the love.js feasibility target; no framework integration is built. To be investigated in **S0** (spike page plus the existing
`tools/web/browser-smoke.js`) and kept in `docs/browser.md`:

| Topic | Expectation / plan |
|---|---|
| Autoplay | An `AudioContext` starts suspended until a user gesture. A keyboard or pointer event unlocks it; **gamepad button presses are not user gestures**, so a pad-only kiosk needs the browser flag `--autoplay-policy=no-user-gesture-required` (documented operator note) or the future framework resuming the context. Without it the attract loop is silent until the first keypress; the game never blocks on this. |
| Suspend / recovery | `love.focus(false)`: fade out, pause; on regain re-issue playback (the watchdog does it anyway). Tab hidden: same path. |
| Compat build audio | `docs/browser.md` records "dodgy audio without threads": measure with the real mix (24 sources, pitch changes, the pre-cloned pools); fall back to a lower voice cap and fewer crowd layers through config if it glitches. |
| LÖVE audio features in the build | verify `setPitch` per frame, `setPosition` panning, `seek`, `clone`, `isPlaying`; each has a documented fallback (no pan; accepted double pulse; counters instead of `isPlaying`). |
| Size and startup | measure `.love` size, load time of the audio set, decode memory (all `static`); lazy-load music per track. |
| Persistence, input routing, focus | IndexedDB round trip across a reload; keyboard routing in the page; focus/visibility handling. |

Evidence method: headless Chromium, SwiftShader, `AudioContext.state`, an `AnalyserNode` tap to prove non-silent output, frame
heartbeats. **This is feasibility evidence only, not real-hardware browser acceptance, and will be labelled so.**

## 9. Architecture, determinism, production build

- Simulation, AI, rules, gate and collision geometry: unchanged. `src/sim`, `src/ai`, `src/comp`, `src/core`, `config/handling.lua`,
  `config/rules.lua`, `config/profiles`, `tracks/` are not edited. The simulation stays 120 Hz; rendering stays interpolated.
- `Game` gains a small "arcade-hosted" mode in which result/standings advancement is requested by the machine through the same
  functions (`Session.advance`, `startedHeat`, the latch calls), and a `configure(setup)` that reuses the built stadium. The direct
  launch mode is the G2 behaviour.
- No new third-party code.
- **Production build cannot reach dev tools**: `make release` writes a `config/build.lua` with `allow_dev = false` into the package
  (today `make love` ships `allow_dev = true`). Also gated on `allow_dev`: `--test`, `--practice`, `--smoke`, `--perf`, `--seq`,
  `--shot`, `--ffwd`, `--stop`, `--fallat`, `--window`, `--clean`, the `SPEEDWAY_*` environment variables and the arcade timer scaling;
  Escape per D6. A test runs the packaged `.love` and checks each of these is inert.

## 10. Implementation slices and dependencies

Three independent streams can run in parallel (separate worktrees); interfaces are fixed by the contracts above (machine commands
and events as plain data, `Store`/`Records` API, `Audio.frame(snapshot, events)` and `Audio.cue(name, params)`).

| Slice | Content | Depends on | Size |
|---|---|---|---|
| **S0** Spike + Draft PR | branch, Draft PR (CI on), `docs/g3/SPIKES.md`: OpenAL wave capture script, love.js audio page (pitch, pan, seek, clone, autoplay), browser persistence round trip, Ogg encoder availability, stadium rebuild cost, `Game` audit | plan approval | S |
| **S1** Arcade core | `config/arcade.lua`, `nav.lua`, `setup.lua`, `machine.lua`, `idle` policy, `eligibility.lua` (pure) + their tests | S0 | M |
| **S2** Integration | `src/arcade/app.lua` glue, `Game` arcade-hosted mode, `make release`, dev gating, demo sessions, direct-launch compatibility | S1 | M |
| **S3** Screens | title, attract pages, join, mode, options, rematch, podium and records screens, overlays, transitions, both resolutions, D1 branding change | S1 (API), S2 | L |
| **S4** Persistence and records | codec, store, records, settings, migration, corruption handling | S0 | M |
| **S5** Audio core and engines | `src/audio/*`, null backend, engine model, engine baker and loops, mix, voices, engine capture tool | S0 | L |
| **S6** Audio content | SFX bank, crowd, music (data + renderer), AUDIO page hookup, `docs/g3/AUDIO.md`, manifest and verify tool | S5, S3 for the AUDIO page | L |
| **S7** Hardening and evidence | arcade smoke scenarios, determinism comparison, browser evidence, screenshots, audio capture, performance, docs, acceptance checklist | all | M |

Critical path: S0 -> S1 -> S2 -> S3 -> S7. S4 and S5/S6 run beside it and merge at S2/S3.

## 11. Tests, CI and evidence

**Automated (extends the 256; no existing test file is edited, only `tests/run.lua` registrations):**

| Area | Tests |
|---|---|
| Machine | every row of the section 3 table; illegal events ignored; a random-input fuzz over many sessions never leaves the state set and *always* reaches ATTRACT within a computed bound when input stops; demo is interrupted by A only; demo and abandoned sessions create no records or player data; join/leave/host hand-over; late join; rematch keeps seats and uses a new seed; seat confirmation timeout |
| Input | edge detection, repeat timing, opposite directions, re-arm on transition (A, B, directions), stuck input, simultaneous input in one frame, per-slot ownership, focus loss and regain, pad removal and replug, carry-over through the arcade flow with the real router and latch (the P1-02 scenarios replayed) |
| Policy | each timer with a fake clock; "active race with no new edges is never interrupted"; idle hand-over to AI; controller recovery without a keyboard |
| Setup | all competition presets and custom 1 to 15, profile, difficulty, tie-break, look, validation of bad values |
| Records / store | eligibility matrix (demo, AI-only, dev, penalty, void, hand-over, fall inside a lap), key isolation with a second stadium/profile, codec round trip, corrupt and truncated files, bad checksum, `.bak` recovery, newer-version file not overwritten, migration fixture, fuzz of the parser, "no `load` on save data" grep, unwritable directory |
| Audio | event-to-cue mapping for every cue in 5.3; engine model monotonic in speed, throttle release, clutch revving, crash and recovery, red flag; four-rider distinctness; bounded voice count over a long scripted and a fuzzed run; pools never grow; all loops stop after state changes; volumes and mute; **no simulation RNG use** and **identical Session hash with and without audio**; asset format checks (sample rate, loop length = whole pulses) |
| Rendering | every new screen at 640x512 and 512x384 draws without error and inside bounds |
| Regression | all existing tests unchanged; `tests/test_baseline.lua` pins unchanged |

**Real LÖVE smoke** (`tools/smoke.lua`, strict `[smoke] OK` marker semantics and `tools/smoke_selftest.sh` unchanged in spirit): new
scenarios drive the full loop with the scripted station: attract -> demo -> interrupt -> join -> mode -> options -> 1-heat race ->
podium -> rematch -> leave -> attract; a two-seat run with a late join, a seat that goes idle, and a controller loss; the existing six
G1/G2 scenarios stay. Timers are scaled under `allow_dev` for speed.

**Audio capture job**: LÖVE under Xvfb with `ALSOFT_DRIVERS=wave` plays a scripted heat; a Lua/python-stdlib analyser asserts non-silence,
no clipping (peak below full scale), RMS band per phase (grid, race, crash, podium), and the active-source counter never above the cap;
the WAV is uploaded as a CI artifact. This records what the real game plays, not an offline mock-up.

**CI** (Ubuntu runners, parallel jobs as today): `lint`, `luajit`, `lua51`, `assets` (bake verify within +-1 LSB, manifest check), smoke
matrix extended from 6 to 9 parts, `audio` capture. Target stays about 3 minutes wall clock; the heavy items run beside each other.

**Deliverables at the end**: exact HEAD and CI run; full `make check`; test counts; deterministic comparison against G2: the existing
trace (`docs/g2-determinism-trace.lua`) run on `b6edd78` and on G3 HEAD must give identical per-tick hashes for 12 competitions on
LuaJIT and Lua 5.1, plus identical `heatsim`/`compsim` output; in-engine screenshots of every main screen at both resolutions; recorded
audio samples (engine run-up, launch, a crash, a full heat, crowd, music tracks, menu sounds) plus the offline level report; asset
provenance; browser evidence with limitations; one native acceptance checklist.

## 12. Native acceptance (one consolidated session, macOS, prepared at S7)

1. Full loop with the controller you have: attract -> demo -> A -> join -> Mini Cup -> race -> podium -> rematch -> leave -> attract.
2. Menu navigation with only stick + A + B on a pad (or keyboard standing in); held-button carry-over across screens.
3. Audio by ear: engine run-up and launch, four-bike pitch and distinctness, slide/gravel, crash and recovery, crowd, music, mix
   fatigue over a 4-heat cup; volume sliders and mute; attract level.
4. Day and night racing; both resolutions; fullscreen.
5. Records: set a lap and a heat, restart the app, check persistence; unwritable-folder behaviour if you want to try it.
6. Rematch speed; two players and a late join; unplugging a pad (only if physical pads are available).
7. Idle behaviour: leave it alone in each menu and during a race (with a held throttle: must not be interrupted).

Anything not executed is reported as not verified. **Physical controller acceptance is claimed only if you run item 2/6 on a pad.**

## 13. Non-goals

Team Battle, new stadiums, dynamic gameplay-affecting surface evolution, AI rebalance, career, online multiplayer, company framework
integration (G4/G5 or out of scope); initials entry; Time Attack and Practice (D5); any change to physics, AI, rules, gate or
collision geometry; shaders beyond the G2 post pass; a general-purpose engine or scene framework.

## 14. Remaining uncertainties

- Browser audio quality and glitches in the compat (no-thread) build, `setPosition` panning and `seek` there, and AudioContext
  recovery: unknown until S0; each has a fallback and none blocks desktop.
- Sound quality is a matter of ears. The sandbox cannot judge taste; it can prove levels, clipping, loop seams and spectrum, and
  capture real output. Engine realism and music quality are decided at native acceptance; a poor result is fixed by retuning the
  baker parameters or swapping asset files, not by redesign.
- Synthesised music may sound thin (section 5.3 mitigation).
- Ogg encoder availability decides music format and size (budget D7).
- Rpm and wheelspin are derived, not simulated; if the derivation feels wrong the fix stays in `engine_model.lua`.
- Cost of rebuilding the stadium for a look change (decided by measurement in S2).
- Floating-point differences make the audio bake reproducible within tolerance, not bit-for-bit across platforms.
- Physical controllers, real-hardware browser performance and native numeric performance remain unverified, as after G2.
- Operator needs of the real machine (quit key, fullscreen, volume defaults) are assumed, not known (D6, D3).
