# G3 arcade core (stream D): state machine, input contract, policy

Files: `config/arcade.lua`, `src/arcade/{nav,setup,idle,machine}.lua`, `tests/arcade/*`. Pure Lua 5.1, no LÖVE, no clock, no
`math.random`. Design: `docs/G3-PLAN.md` sections 3, 3.1, 4; interface: `docs/g3/CONTRACTS.md` section 5. This file describes what was
**built**; where it differs from the contract it says so (section 9).

## 1. How the integrator drives it

```lua
local Nav, Machine = require("src.arcade.nav"), require("src.arcade.machine")
local nav = Nav.new(cfg.nav)
local m = Machine.new{ config = cfg, setup = settings.lastSetup, audio = settings.volumes, baseSeed = seed }

-- every rendered frame (love.update), after Devices.update():
local physical = {}                                           -- Router:physical(slot) for slots 1..4
for slot = 1, 4 do physical[slot] = router:physical(slot) end
local events = nav:update(dt, physical, focused)
local active, anyHeld, held = nav:context()
local cmds = Machine.update(m, dt, events, {
  active = active,                          -- menu activity (stuck controls excluded)
  focused = focused,
  padsLost = router:missing(),
  held = held,                              -- held[slot].b is used by the controller-lost recovery
  race = session and { state = session.state, phase = session.heat.phase, humansActive = anyHeld } or nil,
  demoFinished = demoSession ~= nil and demoSession.state ~= "heat",
  records = { saved = not records:persistFailed() },
  assetsReady = assetsLoaded, operatorQuit = escapePressed, devUsed = devFlagUsed,
})
for _, c in ipairs(cmds) do execute(c) end                    -- section 3
if m.stateChanged ~= seenChanged then seenChanged = m.stateChanged; nav:disarmAll(physical) end
if session and not m.paused then --[[ step the simulation as Game does today ]] end
```

Order matters in two places: `nav:disarmAll(physical)` runs **after** `Machine.update` whenever `m.stateChanged` moved (this is the
menu-side re-arm of plan 4.1; `stateChanged` also moves when the race wrapper changes screen, i.e. heat -> result -> standings, and
when an `advance` is requested); and the simulation steps only while `m.paused` is false. `Machine.update` is safe to call with
`dt = 0`, with junk events (they are ignored) and with a partial `ctx` (every field is optional).

Execution of the commands is the integrator's; the machine never touches a Session, a Router or the filesystem.

## 2. State table as built

States: `boot attract join mode options race podium rematch` (`Machine.STATES`). At most **one state change per update**: events
after a state change in the same frame are dropped, never queued. Events are processed in slot order.

| State | Event / condition | Result | Notes |
|---|---|---|---|
| boot | `t >= boot.min` and assets ready, or `t >= boot.max` | attract/title | all input ignored; never waits for input. First update emits `look` and `mode silent`. |
| attract | fresh **A**, any station | join, that station joined (host) | the only interrupting input (also during the demo, which is ended with `endSession leave`); directions and B are ignored |
| attract | page timer | next page (fade) | title 10 s, demo until 30 racing seconds (or `demoFinished`, or 45 s total), records 8 s, how-to 6 s; wraps |
| join | A on a free station | seat joined (notice, cue `ui_join`) | up to 4; the window restarts |
| join | A on the host | mode | |
| join | B on a joined station | that seat leaves; none left: attract | host passes to the lowest remaining seat |
| join | `join.window` (4 s) since the last join, or `join.max` (8 s) since entering | mode | only when entered from attract; entered by B from MODE there is **no auto-advance** (idle limit only) |
| mode | host up/down | move selection (wraps) | rows quick 1, **mini 4** (preselected), gp 8, championship 12, custom; each with an estimate |
| mode | host A | options (START preselected) | competition stored in the setup |
| mode | host B | join | |
| mode / options | A on a free station | late join | host = lowest joined slot, so a late lower slot becomes host |
| mode / options | B on a joined non-host | that seat leaves | |
| options | host up/down | move row (wraps) | rows: profile, ai, tiebreak, time, heats (custom only), audio, **start** |
| options | host left/right, or A | change value / step it | A on audio opens the AUDIO page |
| options | host A on START | race (`newSession`, `requireRelease`) | the A is consumed: it is disarmed until released |
| options | host B | mode (AUDIO page open: closes it) | |
| options/AUDIO | up/down, left/right | rows `master engines effects crowd music muted music_in_race back` | volumes 0..10 (clamped, no wrap), toggles; `setVolumes` at once, `persist` when the page closes |
| race (heat) | humans hand over / abandon | see policy (section 6) | A, B and directions have no machine function in a heat |
| race | session state `result` / `standings` | result / standings screen | cue `result` / `standings` |
| race (result, standings) | A of a joined human after 0.9 s, or auto after 20 s / 15 s | `advance` | the machine waits for the session to change before it advances again |
| race | session state `heat` again | next heat | cue `heat_start` |
| race | session state `final` | podium | cue `podium`, `mode podium` |
| podium | A of a joined human after 1.2 s, or auto after 8 s | rematch | cue `rematch` |
| rematch | host up/down | RACE AGAIN (1), CHANGE SETUP (2), LEAVE (3) | |
| rematch | host A on RACE AGAIN, one human | race (`newSession`, reason `rematch`, new seed) | same seats, setup; replaces the finished session without `endSession` |
| rematch | host A on RACE AGAIN, several humans | pending confirmation | each other seat presses A within 5 s; `rematchConfirm[slot]` counts down; a seat that does not answer (or loses its pad) is released to the AI; all answered: start at once. Host B cancels. |
| rematch | CHANGE SETUP, or host B | mode (`endSession leave`) | seats and setup kept |
| rematch | LEAVE | attract (`endSession leave`) | seats cleared |
| rematch | `rematch.idle` (20 s) with no input | attract (`endSession idle`) | STILL THERE? in the last 10 s |
| join(B-entered) / mode / options | `menu.idle` (40 s) with no input of a joined seat | attract | STILL THERE? in the last 10 s; seats cleared; settings flushed |
| any menu or podium | a joined seat's pad is lost | that seat is released (notice, cue `ui_error`); none left: attract | a seat that joined by keyboard while its pad was already missing is not treated as lost |
| any | focus lost 60 s | attract (abandon) | section 6 |

Illegal events (a key that means nothing in the state, a station that is not allowed, unknown slot or key, non-table events) are ignored
with no command and no state change; the tests send every key from every station into every state.

## 3. Commands (`Machine.update` return value, in order)

All plain tables, `cmd` is the discriminator.

| Command | Fields | Integrator action |
|---|---|---|
| `newSession` | `setup` (validated Setup), `seats` (slots ascending, `{}` for the demo), `seed`, `demo`, `look`, `profile`, `reason` = `start` \| `rematch` \| `demo` | build the Session with `Setup.sessionOpts(c.setup, c.seats, c.seed)`; replaces a live session when `reason == "rematch"` (no `endSession` is sent before it) |
| `endSession` | `reason` = `abandon` \| `leave` \| `idle` \| `demoDone`, `noRecords` (bool), `ineligible` (bool) | discard the Session: no results screens, no records. `noRecords` is true for demos and abandoned sessions |
| `advance` | | `Session.advance`; when it lands in a heat also the gameplay latch (`Game:startedHeat`) |
| `handOver` | `slot`, `reason` = `idle` \| `lost` | `Session.handOverToAI(session, slot)` |
| `requireRelease` | | `Devices.requireRelease()`: after `newSession` (start and rematch), and when a pause ends while the heat is still in grid / ready / tape (never during `racing`, where a rider keeps the throttle) |
| `persist` | `what = "settings"` | save the setup and the volumes from `m.setup` / `m.audio`; emitted when OPTIONS or the AUDIO page is left or a race starts, not on every key |
| `cue` | `name` = `ui_move ui_confirm ui_back ui_join ui_leave ui_error ui_tick ui_warn ui_start`, `result standings podium rematch heat_start` | audio UI cue |
| `mode` | `mode` = `silent` \| `attract` \| `menu` \| `race` \| `result` \| `podium` | audio context (`result` covers result and standings) |
| `look` | `look` = `day` \| `night` | stadium look for the next session / demo; sent only when it changes (and once at boot) |
| `setVolumes` | `volumes` = copy of `m.audio` | **addition**: `Audio:setVolumes` at once while the AUDIO page is edited |
| `quit` | | only when `config.operator_quit` is true and `ctx.operatorQuit` was set; once; never from gameplay |

Cue use per transition: join `ui_join`, leave `ui_leave`, move `ui_move`, confirm/back as named, race start `ui_start` + `heat_start`,
the still-there countdown `ui_warn` once and `ui_tick` per second, hand-over `ui_leave`.

## 4. Context (`ctx`) accepted by `Machine.update`

| Field | Meaning |
|---|---|
| `active[slot]` | `Nav:active`: any non-neutral, non-stuck control. Menu idle logic |
| `race.humansActive[slot]` | `Nav:anyHeld`: any non-neutral control **including stuck ones**. Heat idle logic: a throttle held all lap is activity. Falls back to `active` |
| `race.state` / `race.phase` | the Session state (`heat result standings final`) and `heat.phase` (idle counts only in `racing`; the demo's 30 racing seconds likewise) |
| `focused` | window focus (default true) |
| `padsLost` | `Router:missing()`; only seats that were joined **before** the pad went missing are treated as lost |
| `held[slot].b` | needed for the 3 s B recovery |
| `demoFinished` | the demo Session left `heat` |
| `records.saved` | false shows the RECORDS NOT SAVED overlay on podium, rematch and the records page |
| `assetsReady` | default true; boot waits for it up to `boot.max` |
| `operatorQuit` | Escape / operator key; honoured only if `config.operator_quit` |
| `devUsed` | any dev feature used: sticky `m.session.devUsed` |
| `handOverLost` | **addition**: the dev / operator keyboard shortcut (Enter): hands the lost seats over at once. Nothing requires it |

## 5. Input contract (`Nav`)

`Nav.new(cfg.nav)`, `nav:update(dt, physical, focused) -> events`, events `{slot, key}` with key `up down left right a b`, ordered by
slot then key.

- Events come from **fresh edges** only. A and B never repeat. A direction repeats after 0.40 s, then every 0.12 s, while it is still
  the effective direction (one repeat per frame at most).
- Opposite directions cancel (no event, no repeat). Of two perpendicular directions the one pressed last wins (never a diagonal); when
  the winner is released the other one does **not** fire (no phantom move).
- `nav:disarmAll(physical)`: everything held now (A, B, directions) is ignored until it has been released once. The integrator calls it
  when `m.stateChanged` moved. Also used internally when the window regains focus.
- Stuck: a control held for more than `nav.stuck` (20 s) is ignored for events and for `active()` until released; `anyHeld()` still sees
  it (race idle logic) and `stuck(slot, key)` reports it.
- Unfocused: nothing is reported and nothing counts as a release (state frozen); on regain the held controls are adopted and disarmed.
- A missing pad is an all-false table: a release without an event. A replugged pad that has a button held produces a fresh edge.
- `n:held(slot, key)`, `n:heldFor(slot, key)`, `n:active(slot)`, `n:anyHeld(slot)`, `n:stuck(slot, key)`, `n:context()` (returns
  `active, anyHeld, held` tables for the machine context).
- Ownership: menus obey the host (lowest joined slot); join, leave, late join obey their own station; result and podium continue on A
  from any joined human seat. A seat handed over to the AI is no longer joined.
- The gameplay latch (`Router:requireRelease`, P1-02) stays the integrator's: the machine only says when (`requireRelease`). The tests
  replay the P1-02 scenarios through the whole flow (section 8).

## 6. Policy and timers (`config/arcade.lua`, seconds; `Config.scale(cfg, k)` multiplies every listed duration)

| Key | Default | What |
|---|---|---|
| `boot.min` / `boot.max` | 0.8 / 3 | logo time |
| `attract.title / demo / records / howto` | 10 / 30 / 8 / 6 | page lengths (demo counts racing seconds) |
| `attract.demo_cap` | 45 | demo page is cut after this long however it behaves |
| `attract.crossfade` | 0.4 | length of the fade between attract pages (`m.transition.dur`) |
| `join.window` / `join.max` | 4 / 8 | no-new-join window; maximum in JOIN |
| `menu.idle` / `menu.warn` | 40 / 10 | JOIN (entered by B), MODE, OPTIONS: no input of a joined seat; STILL THERE? countdown |
| `result.min` / `result.auto` | 0.9 / 20 | anti-skip time; auto-continue of the heat result |
| `standings.min` / `standings.auto` | 0.9 / 15 | same for the standings |
| `podium.min` / `podium.auto` | 1.2 / 8 | A allowed after; auto to rematch |
| `rematch.idle` / `rematch.confirm` | 20 / 5 | unanswered rematch menu (countdown in the last min(10, half)); other seats confirm within |
| `heat.idle_warn` / `heat.idle_handover` | 20 / 30 | continuous neutral controls while racing |
| `focus.abandon` | 60 | window without focus (or waiting for the press after it is back) |
| `lost.handover` / `lost.b_hold` | 30 / 3 | controller lost: automatic hand-over; other seat holds B |
| `nav.repeat_delay / repeat_rate / stuck` | 0.40 / 0.12 / 20 | not scaled except `stuck` |
| `ui.notice` / `ui.transition` | 2.5 / 0.35 | notice lifetime; wipe/fade length |
| `bounds.min_racing / max_heat / max_heats` | 30 / 600 / 15 | assumptions about the simulation used only to compute the bound (a 4-lap heat measures 55 to 62 s of racing; heat timeout 180 s, 2 restarts) |
| `attract_volume`, `operator_quit`, `max_sources` | 0.5, false, 32 | consumed by the integrator / audio |

Policy as built:

- **Seat idle (heat).** Per human seat, `Idle` counts consecutive seconds with all controls neutral, only while `race.phase ==
  "racing"` and the heat is not paused. Any non-neutral control (including a stuck one, i.e. a throttle held for a whole lap) resets
  it; grid, ready, tape, finishing, stopped freeze it. The count **carries over between heats** (the result and standings screens
  neither count nor reset it). From `idle_warn`: `seats[slot].idleWarn` = seconds left, overlay `seat_idle`. At `idle_handover`:
  `handOver` (`reason idle`), the seat is released, `m.session.handedOver[slot] = true`, `m.session.ineligible = true`. No human left:
  `endSession abandon` at once (no results screens, `noRecords`), ATTRACT.
- **Controller lost (heat, a joined seat whose pad disappeared).** `m.paused = true`, overlay `controller_lost` with the lost slots,
  `remaining` to the automatic hand-over and `canHandOver` (another human seat exists). Replug: resumes by itself, `requireRelease` if the
  heat is still in grid / ready / tape. Another seat that **releases and then holds B** for `lost.b_hold` hands every lost seat over
  (`reason lost`; a B already held when the pause began does not count). After `lost.handover` the lost seats go to the AI. No human left:
  abandon. Idle clocks are frozen while paused. No step needs a keyboard (the keyboard shortcut `ctx.handOverLost` is optional).
- **Focus.** Unfocused: every state timer freezes (`dtEff = 0`), overlay `focus`, the demo and a heat with humans pause (`m.paused`).
  A heat with humans keeps waiting after the window is back until a fresh press of a joined seat (a button held at the regain is disarmed
  by `Nav`); menus and the demo resume by themselves. The 60 s count covers both the unfocused time and the wait for the press; at 60 s the
  machine abandons to ATTRACT (no records).
- **Menus.** `menu.idle` / `rematch.idle`: input of a joined seat (an event, or a held non-stuck control) resets the clock; a stranger's
  stick does not. Overlay `still_there` for the last `menu.warn` seconds (at most half the limit).
- **Records flags** (`m.session`, copied into `endSession`): `demo`, `abandoned`, `handedOver[slot]`, `ineligible` (any hand-over),
  `devUsed`, `noRecords` (= demo or abandoned). Demo and abandoned sessions never produce records; the integrator evaluates records
  per heat result with these flags plus `E.heatRecord(..., { demo, devUsed, handedOver, players, humans })`.
- **Seeds.** `seed = Setup.seedFor(baseSeed, counter)`, the counter counts every `newSession` (demos too). Same base seed and same
  inputs: same seeds. The machine never reads a clock.

## 7. View model (read only; plain fields on `m`)

```
m.state     "boot"|"attract"|"join"|"mode"|"options"|"race"|"podium"|"rematch"      m.t  seconds in the state (frozen while unfocused)
m.page      attract: "title"|"demo"|"records"|"howto"   m.pageT   m.pageIndex 1..4
m.seats[1..4]   { joined, joinT (since joining, for the pop-in), idleWarn = false | seconds left until the hand-over }
m.host      lowest joined slot | nil
m.setup     { competition, heats (custom), profile, difficulty, tieBreak, look }        (the persisted last setup)
m.audio     { master, engines, effects, crowd, music = 0..10, muted, music_in_race }    (feed Audio:setVolumes / settings)
m.menu      modeSel 1..5, modeRows[i] = { id, label, heats|nil, seconds, text = "ABOUT 6 MIN" }
            optSel, optRows[i] = { id = profile|ai|tiebreak|time|heats|audio|start, label, value, text }
            audioOpen, audioSel 1..8, audioRows[i] = { id, label, value, text }
            rematchSel 1..3, rematchConfirm = nil | { [slot] = seconds left }
m.overlay   nil | { kind="still_there", remaining } | { kind="controller_lost", slots, remaining, canHandOver }
                | { kind="focus", remaining } | { kind="seat_idle", slot, remaining } | { kind="records_unsaved" }
            (priority in that order: focus, controller_lost, seat_idle, still_there, records_unsaved)
m.notice    nil | { text, t }   (2.5 s: "SEAT 2 JOINED", "SEAT 2 LEFT", "SEAT 2 TO AI", "SEAT 2 CONTROLLER LOST")
m.transition nil | { kind="wipe"|"fade", t=0..1, toState, dur = seconds }   (page changes inside attract: kind "fade", toState "attract", dur 0.4)
m.demo      { on, seed, look, profile, t, racingT }
m.race      { state = "heat"|"result"|"standings"|"final", humansActive = {[slot]=bool}, t (seconds on this screen) }
m.podium    { t, canContinue }
m.paused    true while the heat must not be simulated (focus, controller lost; also the attract demo while unfocused)
m.session   { live, demo, counter, seed, handedOver = {[slot]=true}, ineligible, abandoned, noRecords, devUsed }
m.stateChanged  counter (call nav:disarmAll when it moves)
```

## 8. Tests (`tests/arcade/index.lua`; about 114 tests, about 6 s on LuaJIT)

| File | Covers |
|---|---|
| `test_setup.lua` | presets, custom 1..15, validation of bad values, cycling, `sessionOpts` feeding real Sessions, seeds, config scale and plan 3.1 defaults |
| `test_nav.lua` | edges, A/B no repeat, repeat timing (0.40 / 0.12), opposite and perpendicular directions, disarm, stuck, focus loss and regain, pad removal, slot order |
| `test_machine.lua` | every row of section 2: boot, attract (pages, A from each station on each page, B and directions never interrupt the demo, same-frame input), join, mode, options, AUDIO, race wrapper, podium, rematch (single, multi-seat confirm, timeout, cancel, change setup, leave, idle), STILL THERE?, pad lost in menus, illegal events, quit, seeds, view model, the whole smoke loop |
| `test_policy.lua` | seat idle (warn / hand-over / abandon, clock only while racing, carry-over between heats, held throttle never idle, stuck-length holds), controller lost (replug, B recovery, 30 s, only human, both lost, latch at resume), focus (pause, press to resume, 60 s, menus freeze, demo pauses), eligibility flags |
| `test_flow.lua` | the P1-02 scenarios of `tests/test_carryover.lua` replayed with the **real Router** (fake keyboard and pads), real Nav, Machine and Session through START, standings and rematch; two players; the deliberate-violation checks; demo; idle hand-over on a real Session |
| `test_fuzz.lua` | 60 random sessions (noise and cooperative) with invariants every frame, all states, pages, overlays and commands covered, and the termination bound |

`tests/arcade/rig.lua` is the integrator stand-in used by all of them (not a test module): it executes the commands against a scripted
heat or a real Session and applies the `stateChanged` -> `disarmAll` rule.

## 9. Differences from CONTRACTS section 5

- `ctx.active` excludes stuck controls (menus); the race idle uses `ctx.race.humansActive`, which must be `Nav:anyHeld` (stuck
  included) so that a throttle held for a whole lap is never idle. `nav:context()` returns all three tables.
- New in ctx: `held` (B recovery), `assetsReady`, `operatorQuit`, `devUsed`, `handOverLost`.
- New command `setVolumes`; `endSession` carries `noRecords` and `ineligible`; `newSession` does not precede a rematch with `endSession`.
- New view fields: `m.paused`, `m.audio`, `m.session`, `m.menu.modeRows/audioRows`, `m.race.t`, `m.demo.racingT`, `m.x` (private, do not use).
- `Config.scale` lives on the config table: `require("config.arcade").scale(cfg, k)`; also `Config.copy`, `Config.validate`, `Config.DURATIONS`.
- A seat handed over to the AI leaves `joined` (it is AI now; it cannot continue screens or confirm a rematch).
- JOIN entered by B from MODE does not auto-advance after 4 s (it would loop).
- The host is the lowest joined slot, so a late join of a lower slot passes the host role to it.
- `Idle.bound(cfg)` (section 10) is in `src/arcade/idle.lua` and `Machine.bound(m)`.

## 10. Termination argument

Every state has a finite exit, computed from the configuration (`Idle.bound`, 791 s with the defaults, 79.1 s at scale 0.1):

- boot: `boot.max`. attract: already there.
- join: `join.max` to MODE (or only the idle limit when entered by B); mode, options: `menu.idle`. So a menu chain is at most
  `join.max + menu.idle`.
- race: the only states without a timer of the machine are the heat phases, bounded by the simulation (`bounds.max_heat`, the G1 rules:
  timeout 180 s, at most 2 restarts). A human with neutral controls reaches `heat.idle_handover` racing seconds after
  `ceil(idle_handover / bounds.min_racing)` heats at most; result and standings auto-continue (`result.auto + standings.auto` per
  heat); the abandonment is immediate. The final heat leads to podium (`podium.auto`) and rematch (`rematch.idle`).
- overlays: focus lost ends after `focus.abandon`, controller lost after `lost.handover`, both added to the bound (they pause the other
  clocks).

`bound = boot.max + max(menu chain, race chain) + focus.abandon + lost.handover`. The fuzz test stops all input in random states
(focus and pads frozen as they are), runs until ATTRACT and asserts it happens within the bound, and a mutation check (an idle limit
multiplied by 100) makes it fail. A second test walks every state of the unscaled configuration to ATTRACT.

## 11. Not covered here

Real devices (physical pads), drawing (stream E), audio (streams A/B), records (stream C: `src/arcade/eligibility.lua`), the
`Game`/`main.lua` wiring (integrator). The demo's own session, the stadium look rebuild and the records evaluation are executed by
the integrator from the commands above.
