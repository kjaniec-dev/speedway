# Records, settings and eligibility (G3 stream C)

Code: `src/store/{codec,store,records,settings,migrate,memfs}.lua`, `src/arcade/eligibility.lua`.
Tests: `tests/store/*` (registered in `tests/store/index.lua` only). Design source: `docs/G3-PLAN.md` section 6 and
`docs/g3/CONTRACTS.md` section 4. Everything is pure Lua 5.1: no LÖVE, no `io`/`os`, no `math.random`; the filesystem and the
clock are injected.

## 1. Files and the filesystem interface

| File (save directory of identity `speedway`) | Content |
|---|---|
| `records.dat` | top 5 per stadium, profile and kind |
| `records.dat.bak` | verified copy of the last successful write |
| `records.dat.corrupt` | the first damaged `records.dat` ever seen (kept once, never overwritten) |
| `settings.dat`, `.bak`, `.corrupt` | the same for settings |

The modules never touch `love`. They get a table of four functions:

```lua
fs = { read(path) -> string|nil, write(path, string) -> ok, err, exists(path) -> bool, remove(path) }
```

Every call is made through `pcall`; a filesystem that throws, returns garbage or lies is handled as a failure, never as an error
of the game. `remove` is part of the interface for completeness; the store itself never calls it.

**The LÖVE adapter the integrator writes (`src/store/love_fs.lua`, 15 lines):**

```lua
-- fs adapter over love.filesystem (the save directory; identity set in conf.lua: t.identity = "speedway")
local fs = {}

function fs.read(path)
  local data = love.filesystem.read(path) -- string, or nil + message when missing/unreadable
  return data
end

function fs.write(path, text)
  return love.filesystem.write(path, text) -- true | false, message
end

function fs.exists(path)
  return love.filesystem.getInfo(path, "file") ~= nil
end

function fs.remove(path) return love.filesystem.remove(path) end

return fs
```

Wiring:

```lua
local lfs = require("src.store.love_fs")
local Records, Settings = require("src.store.records"), require("src.store.settings")
local records  = Records.new{ fs = lfs, now = os.time, path = "records.dat" }:load()
local settings = Settings.new{ fs = lfs, now = os.time, path = "settings.dat" }:load()
```

`now` is only used for the `time` stamp of an entry and for the 30 s write backoff. If it is missing or throws, the stamp is 0 and
there is no backoff (a retry on every save; saves are user events, never per frame). Pass a real clock.

Browser (love.js): the same code path; the save directory is mapped to browser storage by love.js. That a record survives a page
reload and what happens when storage is denied is NOT verified here (plan S0); the failure path (section 6) is what protects the game.

## 2. Container format

Plain printable ASCII text, `\n` line ends (`\r\n` is accepted), at most 262144 bytes and 4096 rows.

```
SPEEDWAY-DATA <kind> <version>        kind [a-z]+, version 1..9999
<token> <token> ...                   one row per line, tokens separated by single spaces
crc 4D59BC44                          CRC-32 (IEEE, uppercase hex, 8 digits) of everything above, every line ending in "\n"
```

* The reader only splits strings. Nothing is ever evaluated: no `load`, `loadstring`, `dofile`, `loadfile`, `setfenv`,
  `debug.*`, and every `require` in these modules has a literal module name (a test greps the sources for all of it).
* A file is **corrupt** when: not a string / too big / a byte outside `\n \r 0x20..0x7E` (also rejects a BOM and NUL), header
  missing or malformed, wrong `kind`, checksum missing (cut file) or wrong, more than 4096 rows, or a migration failed.
* A row whose first token is `crc` anywhere but the last line is dropped.
* **Unknown row kinds and unknown trailing `key=value` tokens are ignored** (forward compatibility); a row that fails a validator is
  dropped and counted in `records.dropped`, never repaired.

### records.dat (version 1)

```
SPEEDWAY-DATA records 1
lap classic arcade 13000 blue 2 1000 event=race
lap classic arcade 13620 red 1 1000 event=race
heat classic arcade 56000 blue 2 1000 event=race
crc 4D59BC44
```

Row: `<lap|heat> <stadium> <profile> <ms> <colour> <players> <unixtime> [event=race]`. Written best first inside each list; lists sorted by
stadium, profile, then `lap`, `heat`. Extra tokens after the seventh are ignored except `event=<value>`.

Validators (module constants in `records.lua`):

| Field | Rule |
|---|---|
| stadium, profile | `[a-z0-9_]{1,24}` (ids come from `trackDef.id` and `config/profiles/*.lua`; the code never names `classic` or `arcade`) |
| `ms` | whole number; `lap` 5 000 .. 600 000, `heat` 10 000 .. 600 000 (see deviations: the plan's 20 000 lower bound would reject every real lap, which is about 13.5 s) |
| colour | `red`, `blue`, `white`, `yellow` (the four helmets) |
| players | whole number 1 .. 4 |
| time | whole number 0 .. 99 999 999 999 (unix seconds; 0 = unknown) |
| event | absent or `race`; any other value drops the row (a future mode must not leak into the race table) |

At most 5 entries per list are kept (best first, ties: earlier `time`, then earlier insertion), at most 256 lists in total.
**Difficulty and the number of players do not partition records**; the profile does.

### settings.dat (version 1)

```
SPEEDWAY-DATA settings 1
volume_master 3
volume_engines 8
volume_effects 8
volume_crowd 7
volume_music 7
muted 0
music_in_race 0
look night
setup competition=gp heats=4 profile=arcade difficulty=medium tiebreak=0 look=night
crc C3ABF943
```

| Key | Values | Default |
|---|---|---|
| `volume_master`, `volume_engines`, `volume_effects`, `volume_crowd`, `volume_music` | integer 0..10 | 8, 8, 8, 7, 7 |
| `muted`, `music_in_race` | `0` / `1` (booleans in memory) | false, false |
| `look` | `day` / `night` | day |
| `setup` (last setup, absent until saved) | `competition` quick/mini/gp/championship/custom, `heats` 1..15, `profile` id, `difficulty` easy/medium/hard, `tieBreak` (`tiebreak=0/1`), `look` | mini, 4, arcade, medium, false, day |

An invalid value falls back to its default; inside `setup` each field is validated on its own. `look` and `setup.look` are one
preference and are kept equal by `set`. The seats are not persisted. The profile id is only checked to be an id: validating it
against the profile files is `Setup.validate`'s job (stream D).

## 3. Versions and migration

* `Migrate.CURRENT = { records = 1, settings = 1 }`; `Migrate.STEPS[kind][v]` is a pure function `rows -> rows` that turns version v
  into v+1 (rows are the codec's token lists). Both tables are empty today (v1 is the first version). `Migrate.run` applies the chain;
  a missing or failing step makes the file "corrupt" (falls back to `.bak`, never throws). Saving always writes the current version.
  A fixture test (`test_persistence.lua`, "migrated through the table of pure functions") proves the mechanism with injected steps.
* **Newer version** (`SPEEDWAY-DATA records 7`): read best-effort with the current validators (checksum ignored, unknown rows and
  columns ignored), `notice = "newer_version"`, and the file is **never overwritten**: no write at all, not even `.bak`. Records made
  meanwhile live in memory and `persistFailed()` is true once there is something unsaved (the UI shows RECORDS NOT SAVED).

## 4. Load and failure behaviour (`store.lua`)

`load()` never throws. Order: `records.dat` -> `records.dat.bak` -> empty defaults.

| Situation | Result |
|---|---|
| main missing, no backup | empty, `notice = nil` |
| main missing, backup valid | backup used silently (`recovery = "bak"`, `notice = nil`) |
| main corrupt | main copied once to `.corrupt` (only if that file does not exist yet), backup used, `notice = "corrupt_recovered"`, `recovery = "bak"`; if the backup is no good either: defaults, `recovery = "defaults"` |
| main exists but cannot be read (read returns nil/throws) | backup, `notice = "unreadable"` (defaults if none); a later save may overwrite the file |
| main is a newer version | see section 3 |

Write (`save`), one attempt per call:

1. encode the whole document; 2. write `.bak` and **read it back, compare**; 3. only then write the main file and read it back too.
A torn or short write on the backup stops the sequence with the main file untouched; a torn main file is recoverable from the
backup on the next start (the backup already holds the new data). Any failure (error return, thrown error, mismatch) sets the failed
state, keeps the data in memory and schedules the next attempt at `now() + 30`. Until then `save`/`flush` do **not touch the
filesystem** (no retry storm; a clock that goes backwards cannot postpone it beyond 30 s). The next record after the backoff, or
`flush()`, retries with everything accumulated. `persistFailed()` is true while changes are unsaved.

## 5. API as built

```lua
local Records = require("src.store.records")
local r = Records.new{ fs = fs, now = fn, path = "records.dat", backoff = 30 }   -- backoff is for tests
r:load()                    -- returns r; never throws. r.notice = nil | "corrupt_recovered" | "newer_version" | "unreadable"
                            -- r.recovery = nil | "bak" | "defaults"; r.dropped = number of rows dropped by validators
r:top(stadium, profile, kind, n)              -- kind "lap"|"heat"; copies of { ms, colour, players, time }, best first, n <= 5
r:best(stadium, profile, kind)                -- ms | nil
r:rankFor(stadium, profile, kind, ms)         -- rank 1..5 it would take | nil (nothing written)
r:submit(stadium, profile, kind, { ms=, colour=, players=, time=? }) -> rank | nil, reason   -- persists at once
r:submitMany(stadium, profile, entries)       -- entries[i] = { kind=, ms=, colour=, players= }; one write; -> { rank | false, ... }
r:persistFailed()                             -- true while records could not be saved
r:flush()                                     -- retry a pending write when its backoff has passed; cheap, call it often
Records.validEntry(kind, entry), Records.validId(s), Records.COLOURS, Records.MS_RANGE, Records.TOP, Records.MAX_KEYS

local Settings = require("src.store.settings")
local s = Settings.new{ fs = fs, now = fn, path = "settings.dat" }:load()   -- s.notice as above
s:get(key)  s:set(key, value) -> ok, err   s:save() -> ok   s:flush()   s:persistFailed()
-- keys: volume_master volume_engines volume_effects volume_crowd volume_music muted music_in_race look setup
-- set() is strict (11 for a volume is refused, nothing is clamped); get("setup") returns a copy; Settings.DEFAULTS, VOLUME_KEYS

local Memfs = require("src.store.memfs")           -- fs fake with failure injection
local fs = Memfs.new({ ["records.dat"] = "..." })  -- fs.read/write/exists/remove, fs:get(path), fs:set(path, text), fs.writes
fs:setReadOnly(true)  fs:setCapacity(bytes)  fs:failWritesTo(pattern)  fs:tearWrites(n, silent, pattern)
fs:truncateReads(pattern, n)  fs:failReads(pattern, "nil"|"raise")  fs:failExists(true)  fs:failAfterWrites(n)  fs:heal()
```

`submit` rounds `ms`, takes `time` from `now()` when absent, ignores unknown fields (e.g. `difficulty`) and returns `nil` (never
throws) for an invalid entry or one that does not reach the top 5. An equal time ranks behind the one already there.

## 6. Eligibility (`src/arcade/eligibility.lua`)

```lua
local E = require("src.arcade.eligibility")
local obs = E.observer(slots)        -- slots: list {1,3} or set {[1]=true}; nil = every rider that is human when first seen
obs:onEvents(events, heat)           -- ONCE PER SIMULATION TICK, after Session.step; events = what Session.step returned
                                     -- (nil -> heat.world.events). Never throws.
E.heatRecord(heat, slot, obs, ctx)   -> nil | { kind = "heat", ms, colour, players }
E.lapRecords(heat, slot, obs, ctx)   -> list of { kind = "lap", ms, colour, players, lap }   -- lap = number within the heat (1..laps)
E.collect(heat, obs, ctx)            -> flat list of both for every observed slot, each with slot = n; feed it to r:submitMany
E.check(heat, slot, obs, ctx)        -> true, nil, riderIndex, entry | false, reason
-- ctx = { demo = bool, devUsed = bool, handedOver = { [slot] = true }, players = n, humans = { [slot] = true } }
```

Reasons returned by `E.check` (first match wins): `demo`, `dev`, `handed_over`, `not_finished` (heat not `done`), `no_such_slot`,
`not_human`, `void`, `classified`, `no_entry`, `excluded`, `penalty`.

Rules as implemented:

* **Gate (heat and laps):** `ctx.demo` false; `ctx.devUsed` false; no seat handed over to the AI during this heat (`ctx.handedOver`
  non-empty with any true value, or the observer saw a watched rider stop being human: this voids the heat for **every** human seat,
  as the plan says "any seat"); `heat.phase == "done"`; the rider is human in the heat (`heat.riders[i].human`, and in `ctx.humans`
  when given); `result.outcome == "finished"` (a void **or classified-only** heat creates nothing); the rider's entry is not
  `excluded` and has `penalty == 0` (any time penalty, from any cause, removes the rider's laps as well as the heat time).
* **Heat record:** additionally `entry.finished`; `ms = round(entry.rawTime * 1000)`, i.e. tape rise of the **last** start
  (`Heat.startSequence` resets the clock on every restart; the decision `RESTART` is not a penalty). `colour = entry.color`.
* **Lap records:** laps `1..heat.laps` of the rider's `world.riders[i].laps.lapTimes` (integer ticks, `ms = round(ticks*1000/120)`),
  each only if the observer vouches that during that lap the rider: had no `fall` event and was never in `rider.fall`; had no
  decision with `rider = i` (`CRASH`, `WARNING`, `TIME_PENALTY`, `EXCLUDED`, `CUTTING`, `TAPE_CONTACT`, `FALSE_START`, `WRONG_WAY`,
  `REPOSITION`; decisions without a rider such as `RACING_INCIDENT`/`RACE_STOPPED`/`RESTART` do not count); anything before the
  first line crossing counts for lap 1; lying on the ground across the line taints both laps; a line crossing that gave no lap
  (ridden backwards, `Laps.valid`) voids the lap in progress; a `RESTART` decision discards everything ridden before it (and the
  rebuilt `Laps` object restarts numbering). Laps beyond `heat.laps` (a finished rider rides on) are ignored.
* **players:** `ctx.players` (1..4), else the size of `ctx.humans`, else the number of human riders in the heat.
* An observer that missed a simulation tick during the race (or was created after the race clock started) sets `obs.missed`: no lap
  is vouched for, the heat time is unaffected (it does not depend on the observer).

What the integrator owns (the machine's integrity record): `demo` (attract demo), `devUsed` (`--dev`, tuning overrides, `--fallat`,
time scaling, step mode, `--slide` override, abandonment: anything that could make a time unrepresentative), `handedOver` (slots handed
over **in this heat**). Abandoned sessions never reach `phase == "done"`, so they produce nothing either way.

Known limits and decisions to be aware of:

1. **The closing lap of the last finisher (fixed, `src/arcade/laptail.lua`, `src/arcade/recorder.lua`).** `Laps` closes a lap when
   the bike reference crosses the start line, about 7 ticks (0.06 s) after the finish check (front axle, at the grid distance
   `laps * length`) fires. Riders who finish earlier keep riding in the `finishing` phase and the simulation closes their last lap;
   the last finisher ends the heat on the tick of the flag, so the simulation never closes theirs (3 of 4 `lapTimes`). Nothing
   about the simulation changed. After the heat the recorder copies the rider (the track, rules, parameters and surface are
   read-only and shared) and steps the COPY with `World.step`, feeding it the controls the player really holds, resolved by
   `Heat.resolveInput` as in the finishing phase (a finished rider is a ghost: nobody can touch it), until `Laps.update` closes the
   lap. The lap is the same tick count the unchanged simulation produces if the heat is simply continued (test: copy vs the real
   continuing heat, equal to the tick). It is offered to the records like any other lap, only when it was clean up to the flag (no
   fall, no repositioning, no decision against the rider, after the last restart) and the heat result is eligible (finished, no
   penalty, no exclusion, no demo / developer use / hand-over). A fall, the rider going out, or no crossing within 2 s gives no
   lap. Submission stays ONE `submitMany` per heat, now delayed by those few ticks (7 in practice); anything that would replace the
   heat, observer or session flushes first (`Recorder:flush`), so nothing is lost or submitted twice. Not used: a lap time from
   `finishTime - lapStart` (the finish is not at the line: a different distance), or any extrapolation.
   **What the closing lap is, and is not.** It is a bounded counterfactual continuation: the lap the rider would have ridden had the
   heat simply gone on for those few ticks, with the controls the player holds AFTER the finish (the chequered flag has fallen, the
   result screen is already up). It is not a lap the player visibly completed on the track, and nothing of it is shown in the
   simulation or on screen. It is limited to the rider's own copy (no contact, nobody else moves), to `Tail.LIMIT` ticks, and to
   clean laps. **An early flush can discard it:** if the heat, the observer or the session is replaced before the copy has settled
   (the player leaves the result screen at once, the session ends, a new session starts), `Recorder:flush` submits the heat and laps
   1..n-1 and the unsettled closing lap is dropped, never estimated.
   The observer sees every actual simulation tick, including the terminal heat -> result tick (`App:onStep` observes whenever
   `Session.step` really stepped, not only while the session state is still "heat"), so a lap crossing, fall or decision on that
   last tick counts.
2. A fall, penalty or exclusion elsewhere in the same heat does not affect other riders (except a hand-over, above).
3. A fall does not void the **heat** time (plan: only laps are affected), a time penalty does.

## 7. What the integrator must do

1. Add `src/store/love_fs.lua` (section 1) and construct `Records`/`Settings` once at boot with `now = os.time`; show
   `records.notice`/`settings.notice` as the owner wishes (`corrupt_recovered`, `newer_version`, `unreadable`).
2. Per heat: `obs = E.observer(humanSlots)` when the heat is built (`Session.startHeat`), and after **every** `Session.step`
   (every simulation tick, also the ticks of a frame that runs several) call `obs:onEvents(events, session.heat)`. Calling it once per
   rendered frame makes `obs.missed` true and drops all lap records.
3. When the session state becomes `"result"` (once per heat; `Competition.record` guards the score, nothing guards records):
   `local entries = E.collect(heat, obs, ctx)`; `local ranks = records:submitMany(session.track.def.id, session.profileId, entries)`.
   `ranks[i]` is the rank of `entries[i]` (`false` = not in the top 5): use it for NEW RECORD. Stadium id: `session.track.def.id`
   (equal to `session.trackId`); profile: `session.profileId`.
4. Feed the machine's `records = { saved = not records:persistFailed() }` and call `records:flush()` / `settings:flush()` about once a
   second (or when the podium/records page opens) so a disk that comes back is used again; the call is free during the backoff.
5. Settings: `settings:set(...)` then `settings:save()` on leaving OPTIONS/AUDIO; apply volumes at boot from `settings:get`.
6. **Existing bug found while testing (not in a file I own):** `Session.handOverToAI` during the **race** crashes the next
   `Session.step` (`src/ai/racer.lua:227: attempt to perform arithmetic on field 'u' (a nil value)`): a fresh `Racer` never gets
   `ai.u` unless the rider is still behind the line (`rr.dist < START_HOLD`). Reproduce: human slot 2, 3000 steps, `handOverToAI(s, 2)`,
   `Session.step`. It works before the tape (the tests hand over at the grid). `game.lua:457` (controller lost) can hit it in a real
   race; the fix belongs to the AI/session owner (initialise `ai.u = b.u` when `nil` after the `startHeat` reset).
