# G1 acceptance record (implementation done, NOT natively accepted yet)

> **Native acceptance run 1 FAILED (P1-01)** on baseline `0f0411c`; fixed below, awaiting a new native run.

Branch `g1-racing`. Native macOS acceptance: **pending the owner's test**. Nothing below claims it.

## Automated evidence (Linux aarch64 sandbox, headless)
- `make check`: luacheck 0 warnings; 145 tests pass on LuaJIT 2.1 and Lua 5.1; `love . --test` 145 pass.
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
- Visuals are temporary (G2). Gamepad input untested natively. Keyboard ghosting is a hardware limit.
- Lua 5.1 test run takes ~60 s.

## Manual acceptance checklist (macOS)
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
