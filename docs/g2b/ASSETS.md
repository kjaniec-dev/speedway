# G2-B asset provenance, regeneration and format

Everything visual in the game is **original and generated**. No third-party images, fonts, sprites, models, code or
sounds were used or added in G2. Sponsor names on boards are fictional.

| Asset | Source | How it is produced |
|---|---|---|
| Bike + rider sprites, lying bike (wreck), fallen / getting-up rider, ground shadows | `tools/art/` (model, palette, renderer, packer) | offline, pure Lua (LuaJIT), deterministic: `luajit tools/art/bake.lua` (about 25 s for both sizes) |
| Stadium (stands, crowd, boards, pits, floodlights, tower ...) | `stadiums/classic.lua` (art spec) + `src/render/stadium*.lua` | procedurally drawn into canvases when the game starts, seeded (`seed` in the spec) |
| Dust, gravel, sparks, tyre marks, wear | `src/render/effects.lua` | runtime particles with their own random generator (`love.math.newRandomGenerator(1234)`); never the simulation RNG |
| Typefaces | `src/render/pixelfont.lua` (5x7 original) and the HUD module's large numerals | glyph bitmaps in code |
| Atlases checked in | `assets/sprites/bike_m_*.png` + `bike_m.lua` (640x512, 17 px/m), `bike_s_*.png` + `bike_s.lua` (512x384, 13 px/m) | generated; never edit by hand |

## Regenerating the sprites

```
luajit tools/art/bake.lua            # both sizes (m and s), writes assets/sprites/
luajit tools/art/bake.lua m          # only the 640x512 atlas
luajit tools/art/preview.lua out.png riding red 6 17 "20,110,200" "3,4"      # contact sheet without baking
luajit tools/art/preview.lua out.png wreck  blue 6 17 "0,60,150,250"          # the lying bike
luajit tools/art/preview.lua out.png figure white 6 17 "0,90,200"             # the fallen rider figures
luajit tools/art/headings_eval.lua 4 17                                       # heading-count evaluation (below)
```

The baker needs only LuaJIT. ImageMagick (`convert`) is used, when present, to recompress the PNG pages losslessly
(the in-repo PNG writer stores uncompressed blocks); the result is identical without it, only larger. Output is
deterministic: the same sources produce the same pixels.

### Pipeline

1. `model.lua` builds a list of signed-distance primitives (capsules, ellipsoids, rounded boxes, tori, discs) in metres:
   an original speedway bike (frame, engine with cooling fins, long exhaust, wheels, forks, bars, team-colour tank and
   mudguard) and a rider rig (jacket, helmet with visor, leathers, boots, steel shoe) driven by a joint table, so the
   same rider is used for riding and for the fallen / getting-up figures.
2. `render.lua` voxelises the primitives at 2 cm, rotates (pitch, lean, heading), projects obliquely (ground plane
   not foreshortened, height shears up the screen), shades with a 6-tone cel ramp per material, resolves each final pixel
   by mode-filtered 4x4 supersampling (palette-exact, no blended colours), denoises dither speckle, adds a
   selective dark edge where one body group (helmet / jacket / arm / legs / wheel / bike) lies in front of another, and a
   1 px outer outline.
3. `bake.lua` packs trimmed frames into 2048 px pages and writes the metadata (`bike_<size>.lua`).

### Atlas contents (per size)

| Set | Frames | Used for |
|---|---|---|
| `body_<team>` (red, blue, white, yellow) | 11 riding poses x 64 headings | bike + rider |
| `front` | 11 poses x 5 steer levels x 64 headings | front wheel, fork and bars (visible steering lock) |
| `shadow` | 11 x 64 | ground shadow of the riding pose |
| `wreck_<team>`, `wreckshadow` | 4 variants x 64 | the lying bike: on the left, on the right, upside down, skidding with bent forks |
| `rider_<team>`, `ridershadow` | 9 figures x 32 headings | the fallen rider: tumble (2), slide on front, slide on back, curled, sprawled, kneeling, standing, running |

Riding poses: straight, entry, corner, corner2, slide, recover (counter-lean out of a slide), counter, **start** (crouch on the
grid), **launch** (clutch launch: flat on the tank, front wheel rising), **lift** (front-lift under hard acceleration),
**remount** (back on the bike after a fall). The renderer picks poses from the simulated lean, steer angle, clutch /
launch timer, longitudinal acceleration, and the ghost phase after a recovery; the hysteresis lives in the render object.

### Heading count: 48 or 64? (`tools/art/headings_eval.lua`, slide pose, 17 px/m)

| Headings | Step | Worst rotation error | Extremity error | Pixels that change per step (avg / max) | Visible "jump" at the tips |
|---|---|---|---|---|---|
| 32 | 11.25 deg | 5.6 deg | 1.9 px | 158 / 182 | 3.8 px |
| 48 (G2-A) | 7.5 deg | 3.8 deg | 1.3 px | 116 / 138 | 2.6 px |
| **64 (G2-B)** | 5.6 deg | 2.8 deg | 1.0 px | 90 / 105 | 1.9 px |
| 96 | 3.75 deg | 1.9 deg | 0.6 px | 62 / 81 | 1.3 px |

64 cuts the visible step by about a quarter against 48 at a cost of one third more atlas; 96 would need about 1.5x the
atlas of 64 for a further quarter. 64 was chosen. The fallen-rider figures use 32 headings: they are small, they rotate
while they tumble (where stepping is invisible) and rest at an arbitrary angle (where 11 degrees is not noticeable).

## Physical vs drawn size

Sprites are baked at 17 / 13 px per metre against a layout of 7.75 / 6.2 px per metre, so riders are drawn about 2.2x /
2.1x their physical size (decision: keep). Collision geometry, gate positions and the simulation are untouched; effects
(dust, marks, gravel) are anchored to the drawn wheels.
