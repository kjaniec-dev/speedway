# G3 stream E: arcade screens

Presentation of the arcade flow: title, records, how to play, join, mode, options, audio, podium, rematch, overlays,
notices and transitions. Pure drawing from the machine view model (`src/arcade/machine.lua`); no state of its own beyond
cached canvases and a few cached strings.

## Files

| File | Role |
| --- | --- |
| `src/render/arcade_screens.lua` | Dispatcher: `AS.prepare`, `AS.draw`, `AS.drawDemoOverlay` |
| `src/render/arcade/common.lua` | Geometry, footer prompts, header, panels, one-call gradient and chequer, time/date formats |
| `src/render/arcade/title.lua` | Animated title: parallax stadium, floodlights, four bikes, SPEEDWAY lockup |
| `src/render/arcade/pages.lua` | Boot, RECORDS, HOW TO PLAY |
| `src/render/arcade/join.lua` | JOIN seat cards |
| `src/render/arcade/menus.lua` | MODE, OPTIONS, AUDIO |
| `src/render/arcade/podium.lua` | PODIUM and REMATCH |
| `src/render/arcade/overlays.lua` | STILL THERE, CONTROLLER LOST, focus lost, seat idle, records unsaved, notices, transitions, demo marquee |
| `tests/screens/` | Tests (LÖVE only, registered in `tests/screens/index.lua`) and the fixtures that drive the real Machine |
| `tools/shots_arcade.sh`, `tools/shots_arcade/` | Screenshot tool: every scene at both resolutions |
| `docs/g3/shots/` | The output (68 PNGs) |

Branding edits outside the stream: `Ui.logo` / `Ui.logoWidth` (SPEEDWAY, no year plate) and the HUD string in
`src/render/raceview.lua`.

## Integration (call sites)

```lua
local AS = require("src.render.arcade_screens")

-- at boot and after every resolution change (Bikes.setResolution(res) must have run first)
AS.prepare(L)

-- every frame, after the race has been drawn for state "race" and for the demo page
local env = {
  time = love.timer.getTime(),     -- continuous clock (also env.anim)
  anim = animClock,
  records = records,               -- anything with records.top(kind, profile) -> list of {ms, colour, players, time}
  settings = settings,
  session = session,               -- the finished Session, for podium / rematch
  podiumRecords = {...},           -- optional, up to 2 banners {kind, rank, ms, colour}
  art = art,
}
local drewScreen = AS.draw(L, m, env) -- true when a full-screen body was drawn (false: race / demo / overlay-only)
```

- Do NOT also call `AS.drawDemoOverlay` when `AS.draw` is used; it is exported for integrators that draw the demo
  marquee on their own.
- Heat, result and standings keep using the existing `Screens.*`; PODIUM and REMATCH come from `AS.draw`.
- `L` needs `w`, `h`, optionally `hudTop`, `hudBottom`.
- JOIN reads the private `m.x.joinAuto` (or `m.joinAuto`) for the automatic-advance countdown.
- Prompts show only A, B and the stick.

## Performance

- Static layers (sky, masts, stands, boards, ground) are canvases built once per resolution in `AS.prepare` (or on the
  first frame); no canvas is created afterwards (test: "draws no canvas after the first frame").
- Gradients are one mesh draw (`C.gradient`), the chequer strips one quad draw on a tiny repeating image.
- Worst measured scene: about 710 draw calls (records with overlay at 640x512); typical 250 to 450; title 417. The test
  bounds it at 900. The chequer wipe uses up to ~320 rects for 0.35 s.
- Animation is closed form from the clock (no RNG, no per-frame state); strings are cached (`Pages.wrapped`, dates).

## Tests

`xvfb-run -a love . --test --filter="arcade screens"`: every scene at both resolutions draws, early animation
instants, missing data, no canvas after frame one, every text inside the canvas (width from the font metrics),
draw-call budget, extreme data, and a real machine driven through the loop for 520 frames. Pure helper tests run in
plain Lua too.

## Weaknesses

- The title track area is sparse between bike passes; the bikes are a 4-bike pack that passes every ~3.5 s.
- JOIN helmets could be larger; HOW TO PLAY step icons are small at 512x384.
- MODE / OPTIONS side panel has spare space at 640x512.
- Everything was checked only in screenshots under xvfb at the two logical sizes; motion, blink rates and the wipe
  need an eye check in a native window.
