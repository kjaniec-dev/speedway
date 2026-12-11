# G2-B: HUD, race presentation and result screens

Track owner: `src/render/raceview.lua`, `screens.lua`, `ui.lua`, `pixelfont.lua`, `hud.lua` and the new
render modules below. Nothing under `src/sim`, `src/ai`, `src/comp`, `src/input`, `config/`, `tracks/` was
touched; everything here only *reads* the heat, session and competition. The look is a late-1990s arcade sports
presentation (chunky bevelled gradient panels, slanted plates, chevrons, scrolling hazard borders, big italic
numerals, a "SPEEDWAY '96" logo lockup) in the helmet colours (red / blue / white / yellow) over the navy base.

## What was built

| Area | Result |
|---|---|
| Typography | A second typeface, `bigfont.lua` (below). The 5x7 font stays for labels. |
| Top bar | Left: heat number and the **race clock in big numerals** (freezes gold at the chequered flag). Centre: four **position cards** ordered by race position. Right: profile chip (Arcade / Simulation) and the restart counter. |
| Cards | Big position numeral on the helmet-colour chip, name, `LAP n/N`, cumulative points, time penalty (`+3S`), warning pips, race progress strip with a tick per lap, `FINISHED` / `DOWN` / `EXCLUDED` states. The leader has a gold top edge. |
| Human riders | Gold pulsing frame and a gold **`YOU`** (one human) or **`P1`..`P4`** badge (several humans) on the card, on the track tag (badge + position chip, bobbing yellow marker arrow) and on every result row and podium. The badge and frame work for 1 to 4 humans; AI riders show their colour name. |
| Track tags | One tag per rider placed by the pure `declutter.lua`: the human's tag is placed first and keeps the spot above the rider; others slide sideways or stack (leader line to the rider) and shrink to a tiny marker when riders are bunched. Tags never overlap each other nor another rider's body (unit-tested); inside the playfield bounds. |
| Infield | Start gantry with real lamps, a **lap board** (`LAP 2/4`, big numerals, flashes yellow on the last lap), a status line (GRID / READY / GO! / FINAL LAP / FINISH / RACE STOPPED), waving flags (yellow flag + bell on the last lap, chequered at the finish, red when stopped), the main referee banner, compact decision lines and the wrapped pre-start hints. |
| Race events | Flashing **GO!** (green flag, `>>>` chevrons), **FINAL LAP** banner (bell, yellow flag, flashing board), **chequered flag sequence** (banner, winner line with helmet, scrolling chequer strip, flag, clock freezes). All derived from the heat state, so they are right after a fast-forward too. |
| Referee | A deliberate presentation for every decision code (table below), stacking rules, screen flash on arrival. |
| Pause | `PAUSED`, `PAUSED - PRESS A TO RESUME` (focus lost) and `CONTROLLER LOST` banners, playfield dimmed. |
| Result screens | Heat result, standings, final in one arcade language: header with logo, sliding title, chequer strip, rows sliding in (4th first, winner last, shimmer), points counting up, penalty/excluded/DNF lines, referee notes, next-heat gate grid, podium with helmets, trophy, `WINNER` banner and bounded confetti. All reveals finish in about 1.5 s on the game's screen time; pressing a button still advances exactly as before (`MIN_SCREEN_TIME` gate and `Devices.requireRelease` untouched). |
| Practice HUD | `hud.lua` keeps its content; it uses the new gradient bars and big lap/time numerals. |

Both logical resolutions work: 640x512 (30 px top bar, cards 24 px high, big lap board) and 512x384 (24 px top bar,
cards 18 px high, compact lap board). The zones in the infield (`zones()` in `raceview.lua`) scale with the track's
pixels per metre, so the gantry, banner and decision lines stay inside the green at both sizes.

## Fonts and API

`src/render/pixelfont.lua` (unchanged): 5x7 uppercase font, `print`, `outlined`, `width`.

`src/render/bigfont.lua`: original, generated at load, baked lazily into LÖVE image fonts (a fill layer with a
vertical bevel gradient tinted by the draw colour, and a dilated outline layer; no font files).

| Face | Cell | Characters | Use |
|---|---|---|---|
| `num` | 7x11 chunky numerals | `0-9 : . / + - = ' ! P X` and space | clock, positions, points, lap board |
| `numi` | the same sheared (italic) | same | lap board, points, scores |
| `caps` | 10x14: the 5x7 capitals smoothed 2x (Scale2x) | every glyph of the 5x7 font | banners, names, titles |
| `capsi` | italic caps | same | logo, `GO!`, `WINNER`, screen titles |

```lua
Bigfont.print(kind, text, x, y, color, { outline = color|false, shadow = bool, scale = int })
Bigfont.printCentered / printRight(kind, text, cx|rx, y, color, opts)
Bigfont.width(kind, text, scale)  Bigfont.height(kind, scale)   -- pure, no LÖVE needed
```

Other modules (all new unless noted):

| Module | Pure? | Role |
|---|---|---|
| `ui.lua` (extended) | no | gradients, bevelled panels, slanted plates, helmet/number chips, badges, hazard stripes, chevrons, the logo lockup, the cached screen backdrop |
| `icons.lua` | bitmaps pure, baking LÖVE | 18 pixel icons (flags, bell, tape, stopwatch, warning triangle, no-entry, U-turn, trophy, star ...) with auto outline, plus a procedural helmet |
| `tween.lua` | yes | easing (`outCubic`, `outBack`, `inOutQuad`), `stagger`, `countUp`, `envelope`, `blink`, deterministic `hash` for decoration |
| `format.lua` | yes | race clock, result times, gaps, ordinals, `fit` (ellipsis to a pixel width), `wrap` |
| `declutter.lua` | yes | rider-tag placement (see above); reuses its output tables, no per-frame allocation |
| `banners.lua` | yes | decision spec table, stacking, GO / last lap / chequered status |
| `present.lua` | yes | result rows, referee notes, standings with movement arrows and heat-by-heat points, podium layout, next gates, `YOU`/`P1` labels |
| `src/dev/hudfake.lua` | dev only | puts decisions / pauses on the HUD for captures (below) |

## Referee decisions: banner table

Source of truth: `Banners.SPEC` in `src/render/banners.lua`; `tests/test_hud.lua` scans `src/sim/referee.lua` and
`src/sim/heat.lua` for every `code = "..."` and fails if one has no spec (or a spec has no code). Main banner =
highest priority active decision (newest wins a tie); everything else active is a compact line below it (newest
first, max 3, 2 at 512x384); `compact` codes never take the main banner; `hold` codes stay up while the heat is
red-flagged until the restart; an identical decision (code, rider, title) within a second is shown once.

| Code | Icon | Colour | Headline | Sub line | Shown | Prio | Notes |
|---|---|---|---|---|---|---|---|
| `RACE_STOPPED` | red flag | red, hazard border | `RACE STOPPED` | referee detail | 5 s, held while stopped | 100 | red flag waves by the gantry, red lamp blinks, `RACE STOPPED` status |
| `RESTART` | circular arrow | cyan | `RESTART 1/2` | reason | 3.5 s | 95 | takes over from the held red-flag banners |
| `EXCLUDED` | no-entry | red, hazard | `EXCLUDED` | detail | 6 s, held | 90 | card turns `EXCLUDED`, rider leaves the order |
| `WRONG_WAY` | U-turn | red, hazard | `WRONG WAY` | `EXCLUDED - ...` | 6 s, held | 85 | |
| `FALSE_START` | red flag | red, hazard | `FALSE START` | detail (warning and restart / +3S) | 5 s, held | 80 | |
| `TAPE_CONTACT` | striped tape | red, hazard | `TAPE CONTACT` | detail | 5 s, held | 75 | |
| `TIME_PENALTY` | stopwatch | yellow, hazard | `TIME PENALTY +3S` | detail | 5 s | 60 | `+3S` appears on the card |
| `CUTTING` | grass | yellow, hazard | `CORNER CUT` | `TIME PENALTY +3S - ...` or `EXCLUDED - ...` | 5 s | 55 | |
| `REPOSITION` | up arrow | cyan | `REPOSITIONED` | detail | 3.5 s | 45 | |
| `WARNING` | triangle | yellow, hazard | `WARNING` | detail | 4 s | 40 | warning pips on the card |
| `CRASH` | burst | orange | compact line | `CRASH - NAME DOWN (CAUSE)` | 2.6 s | 20 | rider also gets a blinking `!` over the tag and `DOWN` on the card |
| `RACING_INCIDENT` | info | grey-blue | compact line | `RACING INCIDENT - NO PENALTY - ...` | 3.2 s | 10 | |
| unknown code | info | white | decision title | detail | 4 s | 30 | generic fallback |

Main banners grow in over 0.2 s (overshoot), flash white for the first 0.7 s, fade over the last 0.8 s, and a
tinted flash crosses the playfield when a decision lands (red ones strongest). A banner shows the rider's helmet
colour when the decision names a rider. Long text is wrapped to two lines (`Format.wrap`) or fitted with `..`.

Race status banners (no referee decision, derived from the heat): `GO!` (first 1.6 s of racing), `FINAL LAP`
(first 95 m of the leader's last lap), `CHEQUERED FLAG` (5 s after the first finisher, with `WINNER - NAME`).
A referee main banner takes the slot first; the board status line and flags always show.

## Screen flow

`heat` (race) -> `result` -> `standings` -> next `heat` ... -> `final` (then a new competition on a press).

* **Heat result** (`Screens.heatResult`): rows in classification order: position plate (gold/silver/bronze),
  helmet, name (human = gold `YOU`/`P1`), gate, total time (big), raw time + penalty or gap, penalty icon,
  laps, points with count-up. DNF and excluded rows (reason spelled out), `HEAT VOID` / `CLASSIFIED` notice,
  referee notes with icons (penalties, warnings, exclusions, stoppages), restart count.
* **Standings** (`Screens.standings`): rows start in the previous order and slide to the new one, movement
  arrows (up / down / equal), wins, heat-by-heat points chips (latest highlighted, last N columns that fit),
  total counting up from the previous total with the gain shown, then the **next-heat gate grid** (gate 1 is the
  inside) and the tie rule.
* **Final** (`Screens.final`, reached through `Screens.standings(..., true)`): `WINNER` / `SHARED WIN` banner with
  trophies, podium 2-1-3 with the 4th rider beside it (shared places share a step), helmets bouncing on the
  winner, bounded confetti (46 / 30 pieces, closed-form motion from the screen time), places table.
* Timing: everything runs on `session screen time` (`self.screenTime` in `game.lua`), prompt lights at
  `Screens.PROMPT_AT` (= `MIN_SCREEN_TIME`). No part of the reveal blocks input.

## Developer tools added

* `SPEEDWAY_HUD_FAKE="CODE[:slot][@age],..."` (with `--dev`): shows referee decisions with the referee's wording,
  e.g. `TIME_PENALTY:2@1.0,CRASH:1@0.5`; also `PHASE=stopped`, `HUMAN=2` (shows rider 2 as a human, display only),
  `PAUSE=dev|focus|controller`. See `src/dev/hudfake.lua`.
* `SPEEDWAY_SCREENTIME=3` (with `--dev --stop=...`): the result screen starts 3 s in (finished animation) for
  captures; in `--seq` captures the screen time advances with the simulated ticks per frame.
* `--stop=standings@3` stops at the third time the state is reached (e.g. the standings after heat 3).

Example: `SPEEDWAY_SCREENTIME=3 sh tools/capture.sh shot x.png --res=640x512 --heats=4 --ffwd=9999999 --stop=standings@3 --humans=1`.

## Evidence (`docs/g2b/hud/`, real in-engine captures, 192-colour PNGs)

Names end in `-640` (640x512) or `-512` (512x384). Referee banners are cropped to the top bar plus the infield.

* Race: `race-grid`, `race-go`, `race-mid`, `race-lastlap`, `race-chequered`, `race-human-single`
  (one human: `YOU`), `race-close-multi-human` (four tags close together, two humans `P1`/`P3`).
* Referee: `banner-false-start`, `banner-tape-contact`, `banner-excluded`, `banner-time-penalty` (with a crash
  line), `banner-warning`, `banner-crash` (compact lines), `banner-race-stopped`, `banner-restart`,
  `banner-cutting`, `banner-wrong-way`, `banner-reposition`.
* Pause: `pause-dev`, `pause-focus`, `pause-controller`.
* Screens: `screen-result` (clean heat), `screen-result-penalties` (DNF and exclusions, restarts),
  `screen-standings`, `screen-standings-multi` (two humans), `screen-final`, `screen-final-shared-multi`
  (shared win, two humans).
* Animations: `reveal-result-640.gif`, `reveal-standings-640.gif` (frames every 18 ticks).

## Tests and checks

`tests/test_hud.lua` (registered in `tests/run.lua`): glyph tables and metrics, Scale2x, easing and count-up,
envelope, hashing, clock/time formatting, `fit` and `wrap`, declutter (isolated tags stay put without leader lines,
four bunched tags never overlap each other or a rider body, human keeps the default spot even when listed last,
bounds, leader lines, table reuse, determinism), banner spec completeness against the simulation source, stacking
rules, expiry and red-flag hold, duplicate collapse, compact cap, status derivation, result rows, standings
ordering, per-heat points sums, movement arrows, podium arrangement, gates, referee notes, icon bitmaps.

## Known limits

* The infield zones assume the classic oval (centre line at world y = 0, infield about +-9.4 m). A very different
  track would need `zones()` adapted (the other tracks arrive in G4).
* With four riders stacked at one point (the grid) tags fall back to markers; riders' bodies are approximated by
  a box, so a tag can touch the tip of a bike at some headings.
* The badge colour is the same gold for every human; players are told apart by the `P1`..`P4` text and the helmet
  chip next to it (colour per player would clash with the helmet colours).
* Result screens use the per-screen reveal times stated above; they are not skippable by a separate "skip" press,
  but a normal press advances at any time after the 0.9 s gate as before.
* Frame time was not measured on real hardware (only the software-GL Xvfb sandbox is available here). The HUD
  issues a few hundred rectangle/text draws per frame, allocates no per-frame tables in the hot paths (declutter
  and banner collection reuse their buffers; the helmet and icon draws are plain rectangles/images), and confetti is
  capped at 46 pieces.
* No audio. The game has no sounds yet, so the bell and flags are visual only.
* Browser build: only rectangles, polygons, `ImageFont`s and canvases are used (no shaders); the browser run itself
  was not performed here.
