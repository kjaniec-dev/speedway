# Speedway — authoritative project brief

This document consolidates the original bootstrap brief, the *Additional Gameplay
Requirements*, the *Additional track requirements*, the *Arcade and Simulation
gameplay profiles* addendum and the *Final Gameplay and Presentation Addendum*, plus
owner decisions made in conversation. Where sources conflict, the later addendum wins;
explicit resolutions are listed in §12. Not a claim of compliance with any real
speedway federation rules.

## 1. Product

Fast, competitive 2D top-down motorcycle **speedway** racing for a company arcade
machine: short sessions during breaks, premium 1990s-inspired pixel art with modern
lighting/particles, satisfying physics. **Fun first, arcade first, quality over scope.**

- Title: **Speedway** (owner decision; replaces the working title "SPEEDWAY '96").
- UI language: **English** only.
- Owner = product owner, creative director, manual tester. Development locally;
  later integration into an unknown company browser framework (G5, not speculative).

## 2. Technology

- Lua + **LÖVE 11.5** (LuaJIT on desktop; macOS and Windows during development).
- Browser via love.js (LÖVE 11.5 → WebAssembly) is a future target; smoke-tested in G0
  (see `docs/browser.md`).
- Logical resolution **640×512** (the arcade screen's native resolution, rendered 1:1);
  **512×384** supported. Integer scaling + letterboxing on other displays.
- Fixed-timestep simulation at **120 Hz**, interpolated rendering, target 60 FPS.
- Input: digital joystick + two buttons (A, B) per player; keyboard and gamepad for
  development. No mouse, no third button, no Start button required.
- GLSL shaders only for optional enhancements, written GLSL-ES-safe.
- Gameplay core in plain Lua 5.1 semantics; no FFI, native extensions or heavy
  third-party libraries. Seeded RNG; deterministic, serializable simulation state.

## 3. Rules and competition format

- 4 rider slots (humans or AI), exactly **4 laps** per heat, counterclockwise, standing
  start behind a tape, no brakes, heats of ~45–90 s.
- Heat scoring **3-2-1-0**; cumulative standings; intermediate standings after every
  heat; final standings and podium.
- Competition length 1–15 heats. Presets: Quick Race 1, **Mini Cup 4 (default)**,
  Grand Prix 8, Championship 12, Custom 1–15.
- **Gate rotation:** gate = (slot + heat) mod 4, so every rider uses every gate once
  per 4-heat cycle (cycle repeats for longer competitions). The tape is angled (stadium
  data `start.stagger`: the inside gates start slightly further back) so the longer outer
  path is not a built-in handicap; measured with competitive AI heats in G1.
- Helmets red, blue, white, yellow — bound to player identity, never to the gate.
- Equal final points → shared position, unless the optional tie-break (most heat wins,
  then best finishing positions) is enabled.

## 4. Game modes (eventual desktop release)

Single Player (1 human + 3 AI) · Local Multiplayer (2–4 humans + AI) · Individual
Championship · Team Battle 2v2 · Time Attack · Practice · AI attract/demo.

**Team Battle:** red+blue vs white+yellow; individual 3-2-1-0 points summed per team
(5:1, 4:2, 3:3 per heat); up to 15 heats; fair gate rotation; team and player identity
independent of gates; AI teammates weigh team result over own position.

## 5. Gameplay profiles

One physics engine, one rules infrastructure, one input system. Profiles are
configuration plus targeted rule variations (`config/profiles/*.lua`). Arcade is the
default. Independent of AI difficulty. Separate leaderboards/records per profile.

| | **Arcade** (default) | **Simulation** |
|---|---|---|
| Handling | strong steering/stability assist, forgiving traction loss | less assist, sharper traction loss, more inertia |
| Surface | reduced influence of wear/grooves | full influence |
| Contact/crashes | minor contact = speed/stability loss; falls recover after ~3 s | consequential; serious crashes can stop the heat |
| First false start | warning + restart | warning + restart |
| Repeated false starts | time penalty | exclusion |
| Tape contact | time penalty | exclusion |
| Track cutting | safe repositioning / penalty | exclusion if it gains an unfair advantage |
| Persistent wrong way | repositioning | exclusion |
| Interruptions | avoided (no lengthy restarts) | eligible riders contest restarted heats |

Excluded riders score 0 and take no further part in that heat. Heat exclusion is not
competition disqualification; normal racing incidents never disqualify.

## 6. Start procedure and referee

- Riders lined up behind an animated tape → ready phase → seeded random delay within
  configurable bounds → tape rises. Flag/light signals for start, interruption, last
  lap (yellow) and finish (chequered).
- **Launch with two buttons (implemented in G1):** button B is context dependent. Before
  the tape rises B is the clutch: hold B + A to rev (legal, the bike does not move) and
  release B as the tape rises; reaction time and revs decide the launch (a sweet spot of
  revs gives the full launch, no revs or sitting on the limiter costs up to ~20 % drive for
  the first 1.4 s). While racing B is slide / weight shift, but only after the clutch was
  released and a 0.6 s lockout passed (no accidental slide at the launch). Arcade: holding A
  alone (never touching B) is an automatic clutch with an average launch; Simulation: A alone
  before the tape moves the bike (= false start). Revving is never a false start; creeping
  forward more than 0.12 m before the tape rises is; touching the tape is tape contact.
- **Referee:** one deterministic, testable module; consumes simulation events, emits
  decisions with on-screen explanations: FALSE START, WARNING, TAPE CONTACT, CRASH,
  RACE STOPPED, RESTART, TIME PENALTY, EXCLUDED.
- Collision responsibility from physical evidence (who closed in, impact angle and
  relative speed). Ambiguous incidents = racing incidents, no punitive exclusion.
- Termination guarantees (explicit definitions, G1):
  - **Restarts**: at most 2 per heat; false starts and stoppages share the budget. Warnings,
    penalties and exclusions are kept across restarts of the same heat; excluded riders do not
    line up again.
  - **Restart limit reached**: a false start / tape contact is then punished (time penalty /
    exclusion) but the start goes ahead. A *serious incident* (Simulation) after the second
    restart does not restart the heat: the heat ends there and is **classified by race distance**
    at that moment; eligible riders score 3-2-1-0 in that order, excluded riders 0.
  - **Timeout**: 180 s of racing after the last start. Riders that finished keep their
    places, the others follow by distance. If nobody finished the heat is **void**.
  - **Finish**: after the winner crosses the line the others have 15 s to finish their own four
    laps; anybody still out there is classified by distance behind the finishers.
  - **Too few eligible riders**: with one eligible rider left he rides on and scores (1st)
    if he finishes; with zero eligible riders the heat is **void** (0 points for everybody).
  - A heat is recorded exactly once; a restarted heat never scores twice.
  - Accurate finish timing: sub-tick interpolation of the front axle at the line, for close finishes.
- Time penalties are added to finishing time and re-sort the classification.

## 7. Motorcycle handling (the core)

Custom 2D simcade model (`src/sim/bike.lua`): separate heading and velocity, slip angles
on both tyres, progressive grip loss/recovery, rear friction circle (drive eats side
grip, so throttle swings the rear out), no brakes (engine braking + drag + sideways
scrub), surface-dependent grip, fence/barrier collisions. Digital steering is ramped
inside the simulation (identical for humans and AI). Steering asks for a yaw rate the
tyres can plausibly deliver; the front wheel chases it — opposite lock emerges
naturally. Button B = weight shift: lowers rear grip and asks for more rotation.
Three slide-mode variants (hybrid / natural / assisted) remain switchable for owner
evaluation. All parameters live in `config/handling.lua`.

Crashes (G1): falls and spinouts only from physical conditions (impact speed, relative
velocity, direction, slip angle, grip) — never random; fallen bikes are temporary
obstacles; safe re-entry.

## 8. Tracks and stadiums

- Data-driven definitions in `tracks/*.lua` (format documented in `tracks/classic.lua`):
  convex rounded-polygon inner kerb with per-corner radius and bend width, straight
  width, start line, surface cross-section, visual identity. Asymmetric layouts are
  supported; geometry directly shapes handling and strategy.
- ≥ 4 fictional stadiums in the final release (Classic Speedway, Night Arena, Short
  Track, High Speed Oval), each with its own geometry, surface and look. **One stadium
  until handling is accepted.**
- Track selection before a competition: Fixed, Random, Rotation (between heats).
- Every stadium fully visible at both resolutions (automated test).
- Separate lap/race records per stadium **and** profile; surface evolution kept per
  stadium within a competition.
- Spatial surface grid in track space: inside hard and slick (shortest), outside
  loose "cushion" with drive (longest); later grooves, wear, dirt displacement, tyre
  marks, optional maintenance/grading between heats (short, skippable animation). No
  universally dominant line.

## 9. AI

Same physics, same digital actions, same rules. Starts, line choice, throttle/slide
control, corner anticipation, overtaking/defending, collision avoidance, recovery,
reliable finishing, team awareness. Personalities: inside specialist, outside
specialist, aggressive, consistent technician. Difficulty changes decision quality,
reaction time, consistency and technique — never grip/power. No teleporting, no
rubber-banding.

## 10. Presentation and audio

Premium pixel-art stadiums, detailed top-down bikes with leaning/slide animation,
distinctive helmets, crowd, flags, floodlights, dynamic shadows, dust, tyre marks,
lighting, subtle screen shake; riders always readable (effects never obscure them).
Clear Arcade vs Simulation visual distinction. HUD: heat, lap, position, race time,
standings. Results with lap times, penalties, exclusions. Audio: engine pitch from
simulated RPM/throttle, sliding, impacts, gate, countdown, finish, reactive crowd,
menu feedback; configurable volumes; audio never affects simulation. All
non-interactive sequences short and skippable.

## 11. Arcade experience

Attract/demo → player selection → race → results → rematch or attract. Everything
with joystick + 2 buttons; simultaneous multi-player input; safe handling of
controller disconnects, focus loss and stuck inputs; inactivity timeout to attract;
fast rematch; configurable session length and volumes; local records; no network
services required. Dev tools never reachable in the arcade build
(`config/build.lua: allow_dev = false`).

## 12. Conflict resolutions

1. "Optional crash mechanics" (original) vs "crashes mandatory" (addendum) → **mandatory**, from G1.
2. Original roadmap G2 = visuals → rules/crashes before visuals (owner approved order); 2026-12-08: rules merged into G1, visuals now G2.
3. Working title SPEEDWAY '96 → **Speedway**.
4. "One stadium" (original) vs "≥ 4 stadiums" → one until handling acceptance, then ≥ 4 in G4.
5. Arcade *ruleset* (gameplay addendum) and Arcade *profile* (profiles addendum) are the
   same switch: a profile bundles handling configuration and its ruleset.
6. "Configurable penalties" vs fixed profile tables above → profile tables are defaults;
   values are configurable per profile.
7. Optional polish (crash replays, photo finish, Time Attack ghosts, weather, track
   tools) is evaluated only after the core game is accepted.
8. Online multiplayer, company framework adapter, servers, accounts: out of scope until
   framework requirements exist.
9. "Max 2 restarts (then classify)" vs. "contest restarted heats": a third stoppage ends the heat and
   classifies it by distance (see §6); it never restarts a third time.
10. Arcade "first false start = warning + restart" vs. Arcade "A alone launches": A alone is an
    automatic clutch and can never false-start; a rider who chose the clutch (touched B) can.

## 13. Non-goals

Career, club management, licensing, upgrades, monetization, online accounts, open
world, 3D, custom multiplayer backend, unnecessary menus or progression.

## 14. Roadmap

Revised 2026-12-08 (owner): rules and competition are merged into G1; major graphics move to G2.
This table is the authoritative roadmap; other documents must agree with it.

| Milestone | Scope | Acceptance |
|---|---|---|
| **G0 Handling** ✅ accepted 2026-12-08 as a foundation (tag `g0`; see `docs/G0-ACCEPTANCE.md`) | one bike, Classic stadium (data-driven), physics, profiles, digital input, boundaries, lap/sector timing, telemetry + live tuning, replays, tests, headless sim, browser smoke test | the bike is genuinely enjoyable to ride (final balance still open) |
| **G1 Racing and rules** ✅ implemented 2026-12-08; native macOS gameplay acceptable for this milestone per the owner 2026-12-09, scope and deferred findings in `docs/G1-ACCEPTANCE.md` (PR #1 squash-merged 2026-12-10, closed) | 4 riders, contact + crashes, AI v1 + personalities, tape/start, referee (false start, tape, penalties, exclusions, restarts), positions/scoring, 4-lap heats, multi-heat competitions, gate rotation, Arcade + Simulation rules, local multiplayer input | full competitions vs AI and with 2+ local players; the starting-gate, racing-line and AI balance findings are **explicitly deferred to G4** (not resolved in G1) |
| **G2 Visuals** ✅ closed 2026-12-11: native macOS acceptance by the owner (A1 to A4 PASS, runtime `e80416a`), PR #2 squash-merged (`b6edd78`); record, limitations and the G1 comparison in `docs/G2-ACCEPTANCE.md` | style frame first, then sprites, stadium art, lean/slide animation, dust, marks, shadows, lighting, HUD, flags/lights | approved visual direction |
| **G3 Arcade loop & audio** | attract/demo, player select, modes, countdown, results, podium, rematch, records per stadium × profile, audio, inactivity, full 2-button navigation, disconnect handling | full loop without keyboard/mouse |
| **G4 Content & polish** | 3+ more stadiums, track selection modes, team battle, dynamic surface, AI personalities/team play, balancing (incl. G1's deferred starting-gate, racing-line and AI balance findings, `docs/G1-ACCEPTANCE.md`), performance at both resolutions, optional polish evaluation | stable local release |
| **G5 Framework** | deferred until company requirements exist | — |
