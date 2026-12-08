# G1 — Racing and rules (plan)

> Status 2026-12-08: plan approved by the owner and implemented; see `docs/G1-ACCEPTANCE.md` for what
> was built, the evidence and the manual acceptance checklist.

**Goal:** a complete, fair competition on the Classic stadium: you and up to 3 friends
(or AI) race 4-lap heats with a start tape, referee, crashes, scoring and gate rotation,
in Arcade or Simulation rules. Visuals stay at G0 level (placeholders where needed);
major graphics move to G2.

G1 absorbs the old G1 (racing) and G2 (rules/competition). Not in G1: team battle, new
stadiums, dynamic surface wear, obstacles beyond fallen bikes, menus/attract/records,
audio (see "Later").

## Slices (each ends playable + tested; order matters)

1. **Four riders and contact.** World runs 4 bikes; deterministic rider–rider contact
   (impulse + friction, uses relative speed and angle), contact events carry the evidence
   the referee needs (who closed in, angle, relative speed). Position tracking from
   race distance (lap + progress), live order, accurate finish time (sub-tick). Solo
   handling untouched — `tests/test_baseline.lua` guards it.
2. **Heat state machine and start.** Grid → ready → seeded random delay → tape up → race
   → finish → result. Animated tape, 4 gates on the start line, light/flag state.
   Launch: hold B + A, release B as the tape rises; A alone = average auto-launch.
   Revving is legal; forward movement past a threshold = false start; touching = tape
   contact. Four laps, finish and classification.
3. **Race AI v1.** Replaces the test driver for racing (test driver stays for tests):
   start launch, line choice, throttle/slide control, corner anticipation, collision
   avoidance, simple overtake/defend, crash recovery, reliable finish. Four
   personalities (inside, outside, aggressive, technician); difficulty = decision
   quality/reaction/consistency, never grip or power; no rubber-banding.
4. **Crashes.** Falls/spinouts only from physical conditions (impact speed, relative
   velocity, direction, slip angle, grip). Fallen bike = temporary obstacle; safe
   re-entry. Arcade: minor contact = speed/stability loss, falls recover in ~3 s.
   Simulation: consequential, serious crashes can stop the heat.
5. **Referee.** One deterministic module: sim events in, decisions out with on-screen
   text (FALSE START, WARNING, TAPE CONTACT, CRASH, RACE STOPPED, RESTART, TIME PENALTY,
   EXCLUDED). Per-profile rule tables from BRIEF §5 (penalty vs exclusion, track
   cutting, wrong way), ambiguous contact = racing incident. Termination guarantees:
   ≤2 restarts, ~3 min timeout, void heat if nobody eligible, penalties re-sort result.
6. **Competition.** 1–15 heats (presets Quick 1 / Mini Cup 4 default / GP 8 /
   Championship 12 / Custom), gate = (slot + heat) mod 4, 3-2-1-0, cumulative standings
   after every heat, final standings, tie handling (shared position, optional tie-break).
   Plain-text standings screens between heats; setup via `config/competition.lua` and
   CLI flags (no menus until G3).
7. **Local multiplayer input.** Slots 1–4 each human or AI. P1 arrows + Z/X (+LCtrl/Space,
   LAlt/LShift), P2 WASD + G/H, P3 IJKL + N/M, P4 gamepad (or numpad); gamepads 1–4.
   All essential actions stay joystick + 2 buttons; no key bound twice; focus-loss safe.

## Racing-line balance (open from G0)

Not fixed by tuning the prototype bot. Slice 3 adds `tools/heatsim.lua`: many headless
4-AI heats reporting win rate and finishing position by gate and by racing line, lap
times by line, contacts/crashes per heat, heat duration, referee decisions. Balance is
judged on that data plus owner playtests, then adjusted through track/surface/handling
config — each intentional physics change updates the baseline test with a reason. Target:
no gate or line wins systematically; heats stay in 45–90 s.

## Testing

Unit tests per module; whole-heat determinism (same seed + inputs → same hash, replay
reproduces result); referee scenario tests (false start, tape, crash, restart cap,
timeout, void heat); AI-only heats must always terminate; luacheck keeps `src/sim`,
`src/ai`, `src/core` free of LÖVE. `make check` stays the single gate.

## Delivery

Local branch `g1-racing`, small commits per slice, no approval gates between slices.
Owner builds to try on the Mac: after slice 3 (first 4-rider heat vs AI), after slice 5
(rules), after slice 7 (full competition, 2+ local players). Feedback is optional between
those, not blocking.

## Defaults I'm assuming (tell me only if wrong)

- Launch mechanic exactly as in BRIEF §6; time penalty/exclusion values per BRIEF §5,
  tweakable in profile files.
- Simulation "serious crash stops the heat" = restart with eligible riders, still capped
  at 2 restarts.
- Humans may be 1–4; AI fills the rest; default difficulty medium.

## Later (unchanged order)

G2 visuals · G3 arcade loop + audio + records · G4 more stadiums, team battle, surface
wear, personalities polish · G5 company framework (when requirements exist).
