# G3 audio

This file has one section per stream. **Content, provenance, regeneration** (below) is stream B: every sound except the
engines, the crowd and music logic, and the numbers measured on the baked files. The section "Engine and runtime"
(mixer, voices, observer, engines) belongs to stream A and is merged here by the integrator.

## Content, provenance, regeneration

### What is shipped

| Group | Files | Bytes | Budget | Baker module |
|---|---|---|---|---|
| sfx | 40 (menu, start procedure, riding loops, contact and crashes, referee and race events) | 1 484 848 | sfx + crowd <= 3 000 000 | `tools/audio/synth/sfx.lua` |
| crowd | 14 (2 beds, anticipation hum, 3 gasp, 3 cheer, 3 roar, swell, applause loop) | 1 500 016 | (together with sfx: 2 984 864) | `tools/audio/synth/crowd.lua` |
| music | 7 (3 loops, 4 jingles) | 4 396 736 | <= 4 500 000 | `tools/audio/synth/music.lua` |

Everything is 16-bit mono 22 050 Hz PCM WAV in `assets/audio/<group>/<id>.wav`, exactly the ids of `Catalog.allFiles()` for
these groups (a test enforces both directions). Loops carry `loop = { first = 1, last = frames }` in the manifest.
Lengths were cut to fit the budget: the plan's 40 s music loops are 29.5 s (16 bars at 130 BPM), the race loop is 12 bars
(22.2 s) and the noise beds are 1.4 to 6 s; the uncompressed-WAV budget is the reason, not taste.

### Level conventions

Files are normalised at bake time, so the runtime buses only have to apply volumes. What was chosen, and measured (tables below):

| Family | Convention | Measured |
|---|---|---|
| One-shot effects | peak -6 dBFS (race events, impacts, crashes, horns, bell); frequent menu sounds lower: `ui_move`/`ui_tick` -12/-14, back/leave -10/-9, confirm -8, join/error -7; `roost`, `recover`, `finish_pass` -8 | RMS -13 to -28 dBFS (crest 3 to 25 dB; the horns, buzzers and the warning blast are dense, the tape whip and fence hits are very peaky) |
| Looped noise layers (`slide`, `gravel`, `scrape`) | peak -6 dBFS, played at low gain per rider | RMS -18 to -24 dBFS |
| Crowd beds, anticipation hum, applause | RMS -18 dBFS (peak -5 to -6) | RMS -18.0 to -18.4 |
| Crowd reactions (gasp, cheer, roar, swell) | peak -6 dBFS | RMS -19 to -25 |
| Music loops | peak -12 dBFS (the plan's menu budget); the runtime plays race music at gain 0.4 (about -20 dBFS) | RMS -22 to -24 |
| Jingles | peak -9 dBFS (they must read over menu sounds) | RMS -19 to -21 |

Headroom: nothing peaks above -5 dBFS (a test enforces peak < -2.5 dBFS and the per-family levels above), so the summed
bus levels of the plan (engines -9, effects -6, crowd -18, music -12) never clip as long as the mixer applies its bus gains
below 1. The crowd files are baked hot on purpose (beds at RMS -18, peaks -5 to -6): to land on the plan's crowd bus peak of -18 dBFS
the crowd bus needs a gain of about 0.25 (everything then peaks at or below -18; the logic's per-layer gains of 0.3 to 0.6 put the beds another 5 to 10 dB lower); stream A owns the bus gains.

### Provenance

No third-party samples, recordings, fonts or melodies. All material is synthesised by the code in this repository from a
seeded generator (`tools/audio/lib/dsp.lua`, Park-Miller); a file's seed is stated below, so a bake is reproducible
(bit-exact on the reference machine, within +-1 LSB across platforms; `luajit tools/audio/bake.lua verify <group>` checks).

| Family (files) | Generator | Seed | Method and parameters |
|---|---|---|---|
| Menu sounds (`ui_move`, `ui_tick`, `ui_confirm`, `ui_back`, `ui_join`, `ui_leave`, `ui_error`, `ui_warn`, `ui_start`) | `sfx.lua` builders `B.ui_*`, helpers in `sfxlib.lua` | `hash(file id) + 101` | band-limited additive tones (triangle/square/saw partial sets, harmonics skipped above 10 kHz), pitch glides, exponential decays, feedback-echo on confirm/join; `ui_start`: rising saw sweep through a swept lowpass plus a noise swell, then a sine thump and a four-note saw chord |
| Start procedure (`start_lamp`, `start_tape_release`, `start_horn`) | `B.start_*` | same rule | lamp: relay-click noise burst + 140 to 70 Hz thump + 1 kHz buzzed beep (60 Hz AM, 4 partials); tape: broadband crack + swept band-pass whoosh (7 kHz down to 700 Hz) + Karplus-style comb "twang" at 196 Hz, soft-clipped; horn: F-A-C saw chord, 5.5 Hz vibrato, lowpass 3 kHz, small reverb |
| Riding loops (`slide_loop`, `gravel_loop`, `scrape_loop`) | `B.slide_loop` etc. | same rule | slide: two band-passes (1.5 kHz, 650 Hz high-pass) on noise + 3.5 kHz grit, 5 Hz scrub modulation; gravel: Poisson impulse grains (1.2 % per sample) through 3.2/1.4/5.2 kHz resonators + 180 Hz rumble; scrape: stick-slip chopper (saw 45 to 900 Hz wandering) on 750/1900 Hz resonant noise + 1.2 kHz whine; each rendered 1.4 s + 0.4 s and cross-faded into its head (`sfxlib.seamless`, equal power) |
| Contact and crashes (`roost` x3, `impact_light` x3, `impact_heavy` x3, `fence_hit` x3, `crash_light` x2, `crash_heavy` x2, `recover`) | `B.roost`, `B.impact_*`, `B.fence_hit`, `B.crash_*`, `B.recover` | same rule; the variant number is part of the id, so every variant has its own stream and its own pitch/timing offsets | pitch-dropping sine thumps (soft-saturated), shaped noise bursts, modal synthesis of struck metal (fence: six inharmonic modes 1 : 1.58 : 2.31 : 3.17 : 4.12 : 5.43 on 410/520/465 Hz bases + chain-link rattle bursts), granular crunch, swept dirt-slide noise, Schroeder reverb (4 combs + 2 all-passes), soft clip before levelling |
| Referee and race events (`red_flag`, `restart_horn`, `warning`, `penalty`, `excluded`, `bell_lastlap`, `finish_pass`, `chequered`) | `B.*` | same rule | `red_flag`: flag flutter + descending low horn; `restart_horn`: two C-E blasts; `warning`: pea-whistle (2.65 kHz, 26 Hz trill, breath noise); `penalty`/`excluded`: descending square/saw buzzers + thump; bell: eight inharmonic modes (ratios 0.5 1 1.19 1.5 2 2.4 3 4.07 on 780 Hz) struck six times at 0.21 s; `chequered`: flag flutter + two brass stabs (G major, C major) |
| Crowd beds, hum, applause | `crowd.lua` | `hash(id) + 202` | "people" = band-limited saw + breath noise through three gliding formant resonators (vowels a e i o u and in-between, Q 6/9/11), own pitch (60 % at 90-150 Hz, 40 % at 170-260 Hz), syllable rhythm and vowel pairs; beds sum 30 and 34 people plus a 300-2600 Hz wash and a 160 Hz rumble, with slow breathing (5.3 s / 7.1 s); hum: 26 sustained "ooh" voices; applause: Poisson claps (135 /s) from eight templates (3.5-5 ms noise bursts high-passed at 700 Hz and band-passed at 1.4-3.7 kHz) + 5 whoops |
| Crowd reactions | `crowd.lua` `reaction()` | same rule | gasp: 22-26 breathy voices rising in formant + 18-22 falling "ooh" voices; cheer: 34-42 voices, pitch bending up 14 %, "yeah/whoo" vowel pairs; roar: 48-56 open-vowel voices with noise, 1.2-1.7 s each; swell: 48 voices under a squared ramp, 2.3 s to the peak |
| Music | `music.lua` -> `tools/audio/music/{render,voices,theory}.lua`; compositions in `title.lua`, `attract.lua`, `race.lua`, `jingles.lua` | `1301`..`1303` (title, attract, race), `1311`..`1314` (result, podium, record, rematch) | composition is data (chord per bar, 16-step patterns, note strings, order strings); voices: PolyBLEP saw/pulse oscillators, two-saw + pulse "guitar" into a rational-tanh saturator and a resonant cabinet low-pass (lead and power-chord "chug", palm-muted or open), saw+sine bass with a filter-envelope pluck, 25 % pulse pluck arp with a dotted-eighth delay, detuned-saw pad, synth brass, FM bell, synthesised kit (sine-sweep kick, noise+tone snare, noise claps, hats, crash, toms, noise riser); kick-keyed ducking of pad and arp; rendered at 44.1 kHz, loops fold their overhang onto bar 1, master soft-saturation, low-passed (3 x biquad at 9.5 kHz) and decimated to 22.05 kHz |

Melodies are original (E minor, 130 BPM; the hook is a rising minor arpeggio E-G-B answered by a syncopated D-B-A-G). No
note sequence was taken from an existing piece; the progressions (i - VI - VII - V and III - IV-ish turnarounds) are generic.

### Regeneration

```
luajit tools/audio/bake.lua sfx        # writes assets/audio/sfx/*.wav (0.5 s on LuaJIT)
luajit tools/audio/bake.lua crowd      # 2 to 5 s
luajit tools/audio/bake.lua music      # about 10 s
luajit tools/audio/bake.lua verify sfx|crowd|music   # rebuild in memory, compare with the files (+-1 LSB) and the manifest
luajit tools/audio/content_report.lua [sfx|crowd|music|all]   # the tables below (peak, RMS, crest, band balance, loop seam)
luajit tools/audio/tempo_check.lua     # onset-envelope autocorrelation of the three loops
luajit tools/audio/make_samples.lua    # rebuilds docs/g3/audio_samples/*.wav from the baked files
luajit tests/run.lua "audio content"   # the content tests (also on lua5.1)
```

The integrator re-bakes `assets/audio/manifest.lua` and `tools/audio/MANIFEST` after merging the streams (they are generated
and were deliberately not committed by stream B to avoid add/add conflicts with the engine group). Each music item carries
`meta = { bpm, bars, beats, kind, seed }`.

To change the sound, edit the generator and re-bake; to change the music, edit the data in `tools/audio/music/*.lua`: the
renderer validates every pattern (16 steps per bar, melody bars add up to 16, one order character per bar) and fails loudly.
Better material can replace any file (same id, same format, loop points in the manifest) without code changes.

### Runtime logic of the crowd and the music (pure Lua, `src/audio/crowd.lua`, `src/audio/music.lua`)

Both modules have their own seeded generator (crowd) or none (music); no `math.random`, no LÖVE, no simulation RNG (a test greps
for it). Stream A's `observe.lua` feeds them and its mixer executes the commands.

**Crowd**: `Crowd.new{ seed = n }`, `crowd:update(dt, state) -> commands`, `crowd:stopAll() -> commands`.

`state` (every field optional):

| Field | Values |
|---|---|
| `mode` | `"silent" "attract" "menu" "race" "result" "podium"` (Audio `ctx.mode`); crowd sound exists in `race`, `result`, `podium` and, quietly, in the attract demo |
| `demo` | true in the attract demo race: beds only (gain x0.6), no reactions, no anticipation layer |
| `phase` | `heat.phase`: `grid ready tape racing finishing stopped done` |
| `tapeState` | `heat.tape.state`: `down rising up` |
| `flag` | `heat.flag`: `red green none yellow chequered` |
| `lastLap` | true while the leader is on the last lap (same predicate as the HUD banner) |
| `paused` | true: all layers fade out, no reactions |
| `events` | list of strings, `{ kind = ..., serious = bool, first = bool }` tables, or raw world events (`type` is read when `kind` is absent, so `world.events` entries `{ type = "fall", serious = ... }` and `{ type = "recover" }` can be passed straight through): `"crash"` or `"fall"` (a rider went down; `serious` = louder gasp), `"lead_change"`, `"finish"` (`first = true` for the winner), `"recover"` (fallen rider back up, small cheer). `contact` and unknown kinds are ignored. `lead_change` and `finish` are not world events: `observe.lua` derives them (`Heat.order` change; a rider's finish). |

Behaviour (plan 5.3): two beds (`crowd_bed_a`, `crowd_bed_b`) with different loop lengths, slow independent level wander and a
slightly different pitch each (0.985 vs 1.012 plus drift), so they never line up; bed level by phase (grid 0.32, ready/tape
0.36, racing 0.55, finishing 0.6, stopped 0.3, +0.15 on the last lap). The anticipation hum (`crowd_tension`) rises through
`ready` (0 to 0.55 over 4 s) and `tape` (to 1.0, pitch 0.92 to 1.15) and is stopped within 0.4 s of the release; at the release
(`tapeState` down to rising, or phase tape to racing) a roar plays. Reactions: gasp (cooldown 2.5 s) on crash/fall and on a red
flag, cheer (4 s) on lead change, small cheer (6 s) on recover, roar (2.5 s; exempt from the global gap when it is a finish or the
release) on finish and on the chequered flag, swell (once per 20 s) on the rising edge of `lastLap`. All reactions are 3 variants
chosen round-robin from a random start, gain x0.9..1.1 and pitch x0.96..1.04 from the module's generator; at least 0.5 s between
two reactions. Podium: roar once on entering, applause loop at 0.8 for the whole mode.

Commands (a new list per call, at most 8 entries):

```
{ cue = "crowd_bed_a", gain = 0..1, pitch = 0.5..2, loop = true }   start, or re-level when already playing (idempotent; sent only when gain moved > 0.02 or pitch > 0.004, at most every 0.1 s per layer)
{ cue = "crowd_bed_a", stop = true }
{ cue = "crowd_cheer_2", gain = 0..1, pitch = 0.5..2 }              one-shot, catalogue file id with the variant chosen
```

**Music**: `Music.new{ manifest = <manifest table, optional>, crossfade = 0.4 }`, `music:update(dt, ctx) -> commands`,
`music:jingle(name)`, `music:stopAll()`.

`ctx` (all optional): `mode` (as above), `page` (attract page: `title demo records howto`), `demo`, `music_in_race` (default off),
`paused`, `events` (`start crash fall finish chequered` request a duck), `jingles` (list of `result podium record rematch`).

Selection: `menu` -> `music_title`; `attract` -> `music_attract` for the demo and the records page, `music_title` for the title and
how-to pages; `race` -> `music_race` (gain 0.4) only with `music_in_race`, nothing otherwise; entering `result` / `podium` plays
`jingle_result` / `jingle_podium` once and stops the loop; `record` and `rematch` are one-shots laid over the running loop
(which is ducked by 8 dB for the length of the sting); the same jingle is not restarted while it plays.

Commands:

```
{ track = "music_title", gain = 1, loop = true, fadeIn = 0.4, loopFirst = 1, loopLast = n, rate = 22050 }   (loop points present when a manifest was given)
{ track = "music_title", stop = true, fadeOut = 0.4 }
{ track = "jingle_result", gain = 1, loop = false }
{ duck = -6, hold = 1.5, release = 0.6 }                                    music-bus duck request; one per 0.8 s at most
```

Integration notes for stream A and the integrator: the catalogue carries `duck = true` on some effect cues, and the music module
emits its own duck requests for the same moments; use one of the two paths, not both. Music crossfades are the mixer's job
(`fadeIn`/`fadeOut` seconds); a track change is a stop command plus a start command in the same list.

### Measured numbers (from `tools/audio/content_report.lua`, baked on the reference machine)

Columns: duration, peak and RMS in dBFS, crest (peak - RMS, dB), spectrum balance as band energy in dB relative to the file's
total (below 200 Hz, 200-800, 0.8-3 k, 3-8 k, above 8 k), loop seam: step ratio (the step across the wrap point divided by
the file's RMS sample-to-sample step: about 1 or below is seamless, a click would be far above) and the level jump across the
wrap in dB (20 ms RMS windows).

```
id                            sec   peak    rms crest |  <200  -800   -3k   -8k   >8k | loop seam (step ratio, level jump dB)
ui_move                      0.09  -12.0  -23.7  11.7 |   -55   -18    -2   -21   -35 | 
ui_confirm                   0.40   -8.0  -19.2  11.2 |   -44    -7    -5   -13   -22 | 
ui_back                      0.40  -10.0  -24.2  14.2 |   -36    -3    -9   -29   -46 | 
ui_join                      0.70   -7.0  -20.9  13.9 |   -38    -6    -5   -17   -59 | 
ui_leave                     0.60   -9.0  -22.9  13.9 |   -37    -3    -9   -29   -45 | 
ui_error                     0.40   -7.0  -15.0   8.0 |    -4    -6   -15   -36   -59 | 
ui_tick                      0.06  -13.9  -28.4  14.5 |   -59   -29    -1   -19   -26 | 
ui_warn                      0.65   -6.0   -8.9   2.9 |   -49    -8    -5   -13   -21 | 
ui_start                     1.02   -6.0  -21.3  15.3 |    -6    -6    -8   -10   -26 | 
start_lamp                   0.60   -6.0  -16.5  10.5 |   -11   -12    -3   -17   -53 | 
start_tape_release           0.75   -6.0  -21.4  15.4 |   -15   -26   -11    -3   -13 | 
start_horn                   1.10   -6.0  -15.7   9.7 |   -26    -3    -8   -20   -52 | 
slide_loop                   1.40   -6.0  -17.6  11.6 |   -50   -17    -3    -8   -14 | 0.89, +1.2
gravel_loop                  1.40   -6.0  -23.9  17.9 |    -2   -15   -14   -12   -29 | 0.04, +1.3
scrape_loop                  1.40   -6.0  -19.8  13.8 |   -30    -8    -4   -14   -31 | 0.35, +0.7
roost_1                      0.40   -8.0  -25.1  17.1 |   -39   -21    -6    -4   -19 | 
roost_2                      0.46   -8.0  -25.2  17.2 |   -38   -20    -5    -5   -20 | 
roost_3                      0.52   -8.0  -26.4  18.4 |   -36   -19    -5    -5   -20 | 
impact_light_1               0.32   -8.2  -24.2  15.9 |    -5   -10    -7   -16   -19 | 
impact_light_2               0.32   -8.0  -25.1  17.1 |    -5   -10    -7   -16   -20 | 
impact_light_3               0.32   -8.0  -24.7  16.7 |    -5   -11    -7   -16   -21 | 
impact_heavy_1               0.60   -6.4  -20.8  14.4 |    -2   -13    -8   -15   -26 | 
impact_heavy_2               0.60   -6.0  -20.3  14.3 |    -2   -14    -8   -15   -24 | 
impact_heavy_3               0.60   -6.0  -21.6  15.6 |    -2   -15    -8   -16   -26 | 
fence_hit_1                  0.80   -6.0  -22.3  16.3 |    -8    -4    -9   -20   -27 | 
fence_hit_2                  0.80   -6.0  -20.2  14.2 |   -10    -4    -8   -22   -30 | 
fence_hit_3                  0.80   -6.0  -19.4  13.4 |   -10    -3    -9   -22   -31 | 
crash_light_1                1.10   -6.0  -20.3  14.3 |    -6   -14    -6    -7   -21 | 
crash_light_2                1.10   -6.0  -20.3  14.3 |    -6   -15    -6    -7   -21 | 
crash_heavy_1                1.70   -6.0  -20.0  14.0 |    -3   -13    -8    -9   -22 | 
crash_heavy_2                1.70   -6.0  -19.9  13.9 |    -3   -13    -8    -9   -22 | 
recover                      0.90   -8.0  -23.2  15.2 |    -7    -7    -6   -17   -32 | 
red_flag                     1.20   -6.0  -16.0  10.0 |    -7    -5   -13   -28   -45 | 
restart_horn                 1.10   -6.0  -17.7  11.7 |   -38    -4    -7   -19   -50 | 
warning                      0.65   -6.0  -17.5  11.5 |   -54   -35    -4    -8   -34 | 
penalty                      0.92   -6.0  -12.8   6.8 |    -6    -6   -15   -34   -78 | 
excluded                     1.40   -6.0  -15.7   9.7 |    -5    -5   -13   -31   -45 | 
bell_lastlap                 2.00   -6.0  -18.6  12.6 |   -32    -6    -5   -31   -43 | 
finish_pass                  0.55   -8.0  -21.7  13.7 |   -46   -23    -3    -8   -26 | 
chequered                    1.80   -6.0  -20.3  14.3 |   -13    -3    -8   -18   -41 | 
crowd_bed_a                  5.00   -6.0  -18.0  12.0 |   -20   -13    -3    -9   -33 | 0.10, +0.5
crowd_bed_b                  6.00   -5.6  -18.0  12.4 |   -22   -13    -3    -9   -32 | 0.75, -0.5
crowd_tension                2.60   -5.0  -18.4  13.4 |    -7    -4   -10   -23   -44 | 1.86, +3.3
crowd_gasp_1                 1.20   -6.0  -23.4  17.4 |   -20    -7    -4   -11   -30 | 
crowd_gasp_2                 1.20   -6.0  -21.6  15.6 |   -19    -6    -4   -11   -30 | 
crowd_gasp_3                 1.20   -6.0  -22.8  16.8 |   -20    -6    -5   -12   -31 | 
crowd_cheer_1                1.50   -6.0  -19.6  13.6 |   -26   -11    -4    -8   -31 | 
crowd_cheer_2                1.50   -6.0  -19.9  13.9 |   -24    -9    -4    -9   -31 | 
crowd_cheer_3                1.50   -6.0  -19.5  13.5 |   -26   -10    -4    -8   -31 | 
crowd_roar_1                 2.10   -6.0  -19.3  13.3 |   -31   -13    -4    -8   -30 | 
crowd_roar_2                 2.10   -6.0  -18.8  12.8 |   -31   -13    -4    -8   -30 | 
crowd_roar_3                 2.10   -6.0  -19.7  13.7 |   -30   -12    -4    -8   -31 | 
crowd_swell                  2.80   -6.0  -25.0  19.0 |   -30   -13    -4    -8   -30 | 
crowd_applause               3.20   -5.6  -18.0  12.4 |   -29   -11    -4    -8   -31 | 0.23, +0.4
music_title                 29.54  -12.0  -21.9   9.9 |    -9    -7    -5   -14   -41 | 1.10, -1.6
music_attract               29.54  -12.0  -23.7  11.7 |    -6    -7    -7   -16   -40 | 0.69, -0.7
music_race                  22.15  -12.0  -23.8  11.8 |    -7    -5    -8   -19   -38 | 0.71, -0.7
jingle_result                3.69   -9.0  -19.4  10.4 |    -8    -7    -6   -15   -34 | 
jingle_podium                9.23   -9.0  -18.9   9.9 |   -10    -6    -5   -14   -34 | 
jingle_record                1.85   -9.0  -20.8  11.8 |    -9    -6    -7   -13   -30 | 
jingle_rematch               3.69   -9.0  -18.9   9.9 |    -7    -9    -5   -14   -40 | 
crowd     1500016 bytes  1.43 MiB
music     4396736 bytes  4.19 MiB
sfx       1484848 bytes  1.42 MiB
```

Music tempo check (`tools/audio/tempo_check.lua`, onset-envelope autocorrelation): the strongest pulse of all three loops is
0.925 s, i.e. 2.00 beats of 130 BPM (0.2 % from a whole number of beats, within the 5 ms analysis hop).

Music octave balance (dB relative to the file's total; bands <100, 100-200, 200-400, 400-800, 0.8-1.6k, 1.6-3.2k, 3.2-6.4k, >6.4k Hz):

```
jingle_podium.wav                        rms  -18.9 | -16.3 -14.0 -12.4  -9.5  -8.4 -11.2 -15.8 -27.2
jingle_record.wav                        rms  -20.8 | -17.5 -11.0  -9.6 -10.6 -10.9 -12.0 -14.5 -22.6
jingle_rematch.wav                       rms  -18.9 | -11.3 -11.7 -13.9 -11.8  -9.2 -10.2 -15.2 -31.8
jingle_result.wav                        rms  -19.4 | -14.5 -11.5 -11.3 -10.5  -8.9 -12.1 -16.2 -27.0
music_attract.wav                        rms  -23.7 | -13.2 -11.4 -12.4 -10.7  -9.4 -10.9 -15.6 -30.3
music_race.wav                           rms  -23.8 | -11.6 -11.6  -9.8  -9.6 -10.5 -13.9 -19.7 -31.9
music_title.wav                          rms  -21.9 | -14.7 -12.8 -13.2 -10.4  -8.8 -10.1 -15.5 -32.1
bands: <100 -200 -400 -800 -1.6k -3.2k -6.4k >6.4k
```

Sizes: sfx 1 484 848 B, crowd 1 500 016 B (sum 2 984 864 B, budget 3 000 000), music 4 396 736 B (budget 4 500 000). The audition set
`docs/g3/audio_samples/` is 5.9 MB.

### Tests (`tests/audio/test_content.lua`, `tests/audio/test_crowd_music.lua`)

27 tests: catalogue vs baker ids for the three groups; format of every file (PCM, 22 050 Hz, mono, 16 bit); not silent, finite,
below -2.5 dBFS; the level conventions above; loop seams (step ratio < 4.5, level jump < 6 dB) for all 10 catalogue loops of these groups; size
budget; music length equal to bars x 4 beats at 130 BPM in frames; manifest agreement when baked (skipped when it is not);
variants differ; crowd beds are band-limited (almost nothing above 8 kHz, energy in the voice range); determinism (two builds
identical, and equal to the checked-in file within one LSB; the crowd and music items run on LuaJIT only, they take seconds
on the plain interpreter); crowd and music logic (start, anticipation, cooldowns, round-robin, last-lap swell, podium applause, pause,
demo, fuzz with bounded output and valid cue ids, determinism, no `math.random`; race music off by default, crossfades,
jingles, ducking). About 1.5 s on LuaJIT and 7 s on Lua 5.1, most of it reading the 8 MB of WAV on the interpreter.

### Known limitations and taste risks

Nothing here was heard by a human (the sandbox has no audio output); everything above is measured, not judged.

- **Music may sound thin or "MIDI-like".** It is subtractive synthesis with a tanh "guitar", no amp or cabinet impulse response, no
  real drum samples and no stereo. The loops sit at a nearly constant level (the master saturator flattens the section
  contrast: bar RMS varies about 1 dB in the title loop, the attract loop opens 4 dB quieter for its four synth bars). Tracks are
  replaceable files if the owner dislikes them; the compositions themselves are 16-bar sketches written without being auditioned.
- **22.05 kHz mono** loses everything above 11 kHz (hats and crash are duller than at 44.1 kHz) and there is no stereo image.
- **Crowd**: formant-voice synthesis reads as "many people" in the spectrum and in its slow syllabic modulation, but a synthesised
  crowd can sound like a choir or a synth pad at some pitches; beds are only 5 and 6 s long (so their repetition is audible
  unless the two beds drift against each other, which the logic does by pitch and level). The applause is claps from noise, not recorded hands.
- **Tape release, fence and crash sounds** are physical-model-ish designs (modal synthesis, filtered noise), not recordings;
  whether the whip "cracks" and the fence "rings" is a matter of ears. Crash and impact weight is deliberately mid-heavy
  (16 to 63 % of their energy is below 200 Hz) so they survive laptop speakers.
- Menu tones (`ui_*`) are plain tones; they are distinct from one another (different pitch contours, lengths and timbres) but are the
  likeliest "test beep" candidates.
- Budget forced short loops: `slide`/`gravel`/`scrape` are 1.4 s, the crowd beds 5 and 6 s, the title loop 29.5 s.
- Level calibration against the engine group is not possible until stream A's loops exist; the numbers above are per-file only.
- The `manifest.lua` / `MANIFEST` files that `bake.lua` writes were not committed (see Regeneration).
