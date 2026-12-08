# G0 acceptance record

Date: 2026-12-08 · Commit: tag `g0` (+ baseline lock commit) · Branch: `g0-driving`

## Owner decision

**Approved as a sufficient foundation for further development.** The game launches and
is playable on macOS; the current visual presentation is acceptable for G0.

This is *not* final physics balancing, complete controller acceptance or final visual
acceptance. Those stay open.

## Native test evidence (owner, macOS)

Reported by the owner: launches, playable, visuals acceptable for G0.

Not recorded (so not claimed): macOS/LÖVE version, hardware, input devices used
(keyboard vs gamepad), resolution, profile and slide mode played, lap times, any
specific handling observations. Add them here if the owner supplies them.

## Automated evidence (Linux aarch64 sandbox, headless — not a feel test)

- `make check`: luacheck 0 warnings; 56 tests pass on LuaJIT 2.1 and Lua 5.1.
- Test driver, 4 laps, Classic, seed 1 (also pinned in `tests/test_baseline.lua`):

| profile | inside (u .18) | middle (u .45) | outside (u .75) |
|---|---|---|---|
| arcade | 60.3 s | 57.2 s | 58.8 s |
| simulation | 68.1 s | 63.0 s | 64.0 s |

## Open items carried into G1

- **Racing-line balance.** With the test driver the middle line is fastest in both
  profiles (2-lap line spread 4.3 % arcade, 7.7 % simulation) and the inside line
  spends much of the lap on grass. Whether that is track/surface balance or just the
  prototype bot's line is unresolved. Decide it with competitive races (4 AI riders,
  many heats), not by tuning the test driver.
- Gamepad / arcade-encoder input is untested natively.
- Final physics balance, final visuals: open.

## Baseline preserved

- Git tag `g0` marks the accepted prototype.
- Physics + tuning baseline = `config/handling.lua`, `config/profiles/*.lua`. No saved
  `config/tuning_*.lua` overrides existed at commit time (they are gitignored).
- `tests/test_baseline.lua` fails if solo 4-lap times drift by more than 0.05 s. Change
  handling on purpose → update its table in the same commit and say why.
- Controls: throttle = Z / LCtrl / **Space**, slide = X / LAlt / **LShift** (Space and
  LShift added alongside the existing keys; `tests/test_input.lua` pins all of them).
