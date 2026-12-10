# G1 acceptance record (owner: native gameplay acceptable for this milestone; scope below)

## Closure
**G1 is closed.** PR #1 was squash-merged into `main` on 2026-12-10 by explicit owner authorization, pinned to the approved
head `07c30f655dc93a5d906076548932c1bcea6e08a4` (CI run 48569562908, 9/9 jobs green). Merge commit
`164e0d4e39101e1a57b580e9c48032bef333915d`; its tree is identical to the approved head's tree (`98ee2d2`). Post-merge CI on `main`
(run 48578075757) is green. G2 is not started.

Remaining deferred findings (all to **G4 Content & Polish**, see "Deferred findings" below): starting-gate bias, racing-line
balance, AI balance. Not verified natively and not claimed: the manual-checklist items beyond finishing a race, Simulation-profile
play, 2-4 human multiplayer, physical gamepad / arcade-controller acceptance.

Originally: branch `g1-racing`, Draft PR #1 against `main`.

## Native acceptance (macOS, reported by the owner)
- Reported 2026-12-09 on `df80ae8` (P1-01 and P1-02 fixes included): **native macOS gameplay is acceptable for the current
  milestone.** The owner completed a race and finished third.
- Native `make check` at `df80ae8` (owner's Mac): **179/179 tests, 24/24 headless heats, 6/6 competitions** passed.
  (That is the headless part of `make check`: 12 AI heats x 2 profiles and 3 competitions x 2 profiles. The owner did not
  report the Xvfb smoke stage, which needs Linux, so no native smoke result is claimed.)
- **Not verified, therefore not claimed:** the individual items of the manual checklist below (apart from completing and
  placing in a race), the P1-02 native retest scenarios, Simulation-profile play, multiplayer with 2-4 humans, and any
  physical gamepad / arcade-controller acceptance. Controller behaviour is covered by automated tests with fake devices only.
- History: native run 1 (baseline `0f0411c`) failed with P1-01 (AI crash after a stop before the tape); its fix was accepted
  at the technical-evidence level, and P1-02 (held button carried over from a screen) was found during that investigation.
  Both are fixed below. No runtime code changed after `df80ae8`, so no further native session is requested.

## Continuous integration
- `.github/workflows/ci.yml`, on pull requests and pushes to `main`, Ubuntu 24.04 runners, parallel jobs
  (target 2-3 minutes): `lint` (luacheck), `luajit` (tests + headless simulations; official LuaJIT built once and cached),
  `lua51` (tests on Lua 5.1), `smoke` (the real LÖVE app under Xvfb, the six quick-set scenarios as a matrix via
  `tools/smoke.sh part N`). The smoke job passes only when the app prints its `[smoke] OK` marker (a clean exit status is not
  enough) and runs with `SMOKE_REQUIRED=1`, so missing `love` / `xvfb-run` is a failure there, never a silent skip; on a
  developer machine without them `tools/smoke.sh` still skips. `tools/smoke_selftest.sh` (run by the `lint` job and by
  `make check`) proves these rules with fake `love` / `xvfb-run`: a love that exits 0 without the marker fails, missing
  dependencies fail under `CI` or `SMOKE_REQUIRED=1` and skip otherwise. The full smoke matrix (`make smoke FULL=1`, 24 runs) stays a local pre-release check.

## Deferred findings (recorded, not fixed in G1)
Per the owner's closeout instruction these are deferred to **G4 Content & Polish** (`docs/BRIEF.md` section 14 is the
authoritative roadmap; G5 stays the company framework integration). The G1 acceptance criterion "racing-line balance resolved by
competitive testing" is therefore **not met and explicitly waived for G1**: G1 is accepted with these findings open, and
G4's "balancing" scope includes them. Their detail below comes from the existing investigation (see "Racing-line
investigation" and "Known weaknesses"); the owner's feedback did not itemise further findings.
- **Starting gate:** gate 1 still wins most in Arcade (identical AI riders: 58 %); even after the angled-tape stagger
  (0.75 m per gate) the outer gates are slightly disadvantaged.
- **Racing line:** Arcade line curve is a bowl (best at u .35-.45); Simulation is flat there but the kerb line costs 12-25 %.
  Arcade AI "no sliding" is a test-driver limit (corner factor 0.88), not physics.
- **AI balance:** equal-pace AI riders form a train; Simulation "inside" specialist wins only ~4-8 %, "outside" ~35 %; hard AI
  in Simulation: 1.3 falls/heat and occasional early classification after 2 restarts.

## Automated evidence (Linux aarch64 sandbox, headless; also run by CI on x86_64 runners)
- `make check`: luacheck 0 warnings; 179 tests pass on LuaJIT 2.1 and Lua 5.1 (P1-01 lifecycle and P1-02 carryover included);
  `love . --test` 179 pass; real-app smoke matrix `make smoke FULL=1`: 24/24 (2 profiles x 6 behaviours x 2 scenarios).
- Tests cover: contact evidence, crashes (chain cap, safe re-entry), start/clutch/launch/lockout, false start,
  tape contact, finish with sub-tick times, penalties, exclusions, void/classified/timeout, restart cap,
  referee responsibility, cutting, wrong way, competition 1-15 heats, ties, single recording, 4-player input
  router (independence, pad stability, disconnect, focus), whole-session determinism, AI heats terminate.
- Screenshots via xvfb checked for race view, result, standings, final.

## Commands
- Single race: `love . --heats=1` · Mini Cup: `love .` · GP/Championship: `--heats=gp|championship` · 1-15: `--heats=N`
- Multiplayer: `--humans=2`, `--humans=4`, `--humans=1,3` · Simulation: `--profile=simulation` · AI demo: `--humans=0`
- Dev: `make run ARGS="..."` · Practice (G0): `love . --practice`

## Intentional changes to G0
- Classic surface grip curve: (0 .84, .25 .97, .6 1.03, 1 1.12) -> (0 .90, .25 .99, .6 1.04, 1 1.07).
  G0 handling still pinned against the old surface in `tests/test_baseline.lua`; the new stadium is pinned separately.
  Test-driver 4-lap ticks old -> new (arcade in/mid/out 7235/6869/7056 -> 7157/6835/7055; sim 8168/7564/7675 -> 8262/7456/7655).
- Angled tape: Classic `start.stagger = 0.75` m per gate (gate 1 furthest back). Solo handling untouched.
- No change to handling parameters or profiles' handling.

## Racing-line investigation (4-rider heats, tools/heatsim.lua, tools/linescan.lua)
- Arcade "no sliding": test-driver limit (corner factor 0.88), not physics; at 0.95-1.0 it slides 30-40 % and is ~5 % faster.
- Inside grass (7 %): AI navigation (kerb cut-in at bend ends); kerb-avoid term -> grass <= 0.5 %.
- Gate bias: outer gates lost ~1 % pace (longer path). Mixed field gate-1 win rate old 47.5 % -> 38.5 % (Arcade), Sim gate wins 17-30 % -> 20-33 %.
- Surface: Arcade line curve is a bowl (best u .35-.45, ends +3-5 %); Simulation flat u .35-.88 within ~1.5 %, kerb line +12-25 %.
- Mixed 200 heats, difficulty .5, wins technician/aggressive/inside/outside: Arcade 30.5/33.5/15/21 %, Simulation 33.5/24/7.5/35 %.
- Heats: Arcade 57 s, 0 falls; Simulation 63.5 s, 0.58 falls/heat, 0.17 restarts/heat. All heats finish. Full competitions: 30x4 heats per profile, 15-heat runs, none unfinished.

## Known weaknesses
- Equal-pace AI riders form a train; gate 1 still wins most in Arcade (identical riders: 58 %).
- Simulation: AI "inside" specialist wins only ~4-8 %, "outside" ~35 %; pace offsets did not fix it (structural: kerb line + traffic).
- Hard AI in Simulation: 1.3 falls/heat and occasional early classification after 2 restarts.
- Visuals are temporary (G2). Gamepad input untested natively (owner: no physical controller acceptance). Keyboard ghosting is a hardware limit.
- Lua 5.1 test run takes ~60 s.

## Manual acceptance checklist (macOS) - not itemised by the owner; only "completed a race and finished third" is reported
1. `love . --dev --humans=1`: grid, READY lights, tape rises; hold B+A, release B at the tape: strong launch. Try A only (Arcade: auto launch).
2. Arcade: release B early -> FALSE START, warning + restart. Simulation: A alone before tape -> false start; repeat -> EXCLUDED.
3. After launch, tap B at once: no slide until ~0.6 s; later B slides.
4. Ram a rider from behind in Simulation: CRASH, bike lies, gets up in ~5 s; blame text; serious crash -> RACE STOPPED + RESTART (max 2).
5. Finish a heat: result screen (times, penalties, points), standings, gate rotation, final standings (`--heats=2`).
6. `--humans=2` / `--humans=4`: all inputs independent; unplug a pad: pause, Enter = AI takes over; alt-tab: pause.
7. Does racing feel fair/fun? Report line balance and Simulation difficulty.

## P1-01: AI crash on a stop before the tape (found in the first native macOS run)
- Symptom: `src/ai/racer.lua:120: attempt to perform arithmetic on field 'raceStartTick'` during `love . --heats=1`,
  after the first heat, when the next heat (the explicit rematch from the final screen) was about to start.
- Root cause: one defect. `Racer.startAction` handled grid/ready/tape and then assumed "racing" for every other phase, but a
  stop before the tape (false start, tape contact) puts the heat in `stopped` while `raceStartTick` is still nil (it is only
  set when the tape rises). The rematch heat false-started because the player was still holding A from dismissing the final
  screen (Simulation: A alone before the tape is a false start); Arcade reaches it by releasing B early (checklist item 2).
  `--heats=1` was respected: no heat starts by itself, the competition waits on the final screen for the explicit press.
- Why 145 tests missed it: only humans can cause a stop before the tape, and no test combined a misbehaving human with AI
  riders in a `Session`; `test_heat` has no AI; compsim/heatsim are all-AI and AI never false-starts. A mid-race red flag keeps
  its race clock, so the stop paths that were tested were safe.
- Fix: the AI holds still while the heat is `done` or stopped before the tape (`heat.stopKind == "start"`). Mid-race red
  flags run exactly the old code, so all-AI competitions and heats are bit-for-bit unchanged (compsim 6x3 and heatsim 30 identical
  before/after). No physics, balance or graphics change.
- Regression coverage: `tests/test_lifecycle.lua` (all 16 human/AI sets x both profiles x idle/gas/creep, restarts, 4-heat
  transitions, single-heat final screen, repeated competitions, AI launch timing after restarts, random-input fuzz of the race
  state invariants). `tools/smoke.lua` + `tools/smoke.sh` (`make smoke`, `make smoke FULL=1`, part of `make check`) drive the
  real LÖVE app under Xvfb with a scripted keyboard player through results, standings, final, explicit rematch and repeated
  competitions; before the fix it reproduces the crash with the reported stack.

## P1-02: a button held while dismissing a screen leaked into the next heat (found while investigating P1-01)
- Symptom: holding A while dismissing the final results (or the standings) started the next competition / heat with A
  already down: in Simulation a false start, in Arcade a silent early throttle. A held B could likewise select the manual
  clutch in Arcade (`usedB`) without the player meaning to.
- Fix (input layer only): the router has a **release latch** (`Router:requireRelease`). Whatever A or B is physically held
  at the moment a heat begins is ignored until that button has been let go once; the next press is a normal input with no
  delay. The latch is per player and per device (keyboard / gamepad): releasing the keyboard never un-blocks a pad button
  that is still down, and one player's latch never touches another player. Directions are never latched, nor is any button
  that was not held at the transition. Screens still see the held button (fresh-press detection is physical), a window
  without focus does not count as a release, and `Router:update()` runs every frame so a latch ends on any screen.
- Armed (`src/game.lua`): next heat after the standings (`startedHeat`), every new competition (`newSession`: first start,
  explicit rematch, `R`, profile change), and the end of a pause (focus return, pad back, Enter = AI takes over) but only
  while the heat is still before the tape; during the race nothing is latched. Restarts after a stoppage are not a menu
  transition and are not latched: a rider who keeps A down through a red flag is still judged on the grid.
- Consequence to know about: after a carried-over press the player lets go once, then presses normally. The grid and READY
  phases last 2.6 s or more, so there is time to re-press B for the clutch (Simulation: A without B in READY is a false start).
- Not changed: physics, AI, balance, graphics, referee. All-AI heatsim/compsim are bit-for-bit identical.
- Regression coverage: `tests/test_router.lua` (latch: A/B, directions, per player, per device, update, focus, replug,
  physical screens), `tests/test_carryover.lua` (real router + sessions, both profiles: carried A across next heat and
  rematch gives no false start and never reaches the bike; carried B does not select the manual clutch; four players; with the
  latch disabled 5 of these fail; deliberate violations after a carried press and legitimate A+B revving with no input delay
  are still correct). Real-app smoke (`tools/smoke.lua`): behaviours `carry` (A) and `carryb` (B) assert on the real input
  path that the held button is inert in the first ticks of every carried heat and that no false start follows; `gas` and
  `creep` prove deliberate violations are still detected (Simulation: A without the clutch; both profiles: clutch let go early).

## Native retest scenarios (P1-02), optional and not yet reported
1. `love . --heats=1 --profile=simulation`: finish the heat, on the final screen **press and keep holding A** (Z) through the
   rematch start. Expected: no false start; the bike does not rev until you let go and press A again.
2. Same with `--heats=4`: hold A while dismissing the result and standings screens; the next heat starts clean.
3. Hold B (X) through the transition, let go, press B again: it works as the clutch. Arcade: a held B does not switch to the manual clutch.
4. Deliberate violations still count: let go, then press A without B in READY (Simulation), or release B early (both profiles).
5. `--humans=2`: hold A on one pad/keyboard only; the other player's A works immediately.
