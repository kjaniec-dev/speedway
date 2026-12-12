local Records = require("src.store.records")
local Settings = require("src.store.settings")
local Store = require("src.store.store")
local Codec = require("src.store.codec")
local Memfs = require("src.store.memfs")

local function clock(t0)
  local c = { t = t0 or 1700000000 }
  c.now = function() return c.t end
  return c
end

local function new(fs, c)
  return Records.new({ fs = fs, now = c.now, path = "records.dat" }):load()
end

local function seeded(fs, c)
  local r = new(fs, c)
  r:submit("classic", "arcade", "lap", { ms = 13000, colour = "red", players = 1 })
  r:submit("classic", "arcade", "lap", { ms = 13500, colour = "blue", players = 2 })
  r:submit("classic", "arcade", "heat", { ms = 56000, colour = "white", players = 3 })
  return r
end

local function summary(r)
  local out = {}
  for _, kind in ipairs({ "lap", "heat" }) do
    for _, e in ipairs(r:top("classic", "arcade", kind)) do
      out[#out + 1] = kind .. ":" .. e.ms .. ":" .. e.colour .. ":" .. e.players .. ":" .. e.time
    end
  end
  return table.concat(out, "|")
end

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("store: write path", function()
    it("round trips through the file", function()
      local fs, c = Memfs.new(), clock()
      local r = seeded(fs, c)
      local r2 = new(fs, c)
      expect.eq(r2.notice, nil)
      expect.eq(summary(r2), summary(r))
      expect.eq(summary(r2), "lap:13000:red:1:1700000000|lap:13500:blue:2:1700000000|heat:56000:white:3:1700000000")
    end)

    it("writes the backup first and verifies it by reading back; a bad backup stops the write", function()
      local fs, c = Memfs.new(), clock()
      local r = seeded(fs, c)
      local before = fs:get("records.dat")
      -- the backup write is silently torn: read-back differs, main must not be touched
      fs:tearWrites(20, true, "%.bak$")
      expect.eq(r:submit("classic", "arcade", "lap", { ms = 12000, colour = "red", players = 1 }), 1)
      expect.eq(fs:get("records.dat"), before, "main file untouched after a failed backup")
      expect.eq(r:persistFailed(), true)
      fs:heal()
      c.t = c.t + 31
      expect.eq(r:flush(), true)
      expect.eq(r:persistFailed(), false)
      expect.eq(new(fs, c):best("classic", "arcade", "lap"), 12000)
    end)

    it("a torn main file is detected, reported, and recovered from the verified backup", function()
      local fs, c = Memfs.new(), clock()
      local r = seeded(fs, c)
      fs:tearWrites(40, false, "^records%.dat$") -- main torn, loudly
      r:submit("classic", "arcade", "lap", { ms = 12000, colour = "red", players = 1 })
      expect.eq(r:persistFailed(), true)
      fs:heal()
      local r2 = new(fs, c)
      expect.eq(r2.notice, "corrupt_recovered")
      expect.eq(r2.recovery, "bak")
      expect.eq(r2:best("classic", "arcade", "lap"), 12000, "the backup already had the new record")
      expect.truthy(fs:get("records.dat.corrupt"), "the damaged file was kept once")
    end)

    it("a silently torn main write is caught by the read-back", function()
      local fs, c = Memfs.new(), clock()
      local r = seeded(fs, c)
      fs:tearWrites(40, true, "^records%.dat$")
      r:submit("classic", "arcade", "lap", { ms = 12000, colour = "red", players = 1 })
      expect.eq(r:persistFailed(), true)
    end)

    it("an unwritable directory: records stay in memory, persistFailed is true, nothing throws", function()
      local fs, c = Memfs.new(), clock()
      local r = new(fs, c)
      fs:setReadOnly(true)
      expect.eq(r:submit("classic", "arcade", "lap", { ms = 13000, colour = "red", players = 1 }), 1)
      expect.eq(r:persistFailed(), true)
      expect.eq(r:best("classic", "arcade", "lap"), 13000)
      expect.eq(fs:get("records.dat"), nil)
      fs:heal()
      c.t = c.t + 30
      expect.eq(r:flush(), true)
      expect.eq(r:persistFailed(), false)
      expect.eq(new(fs, c):best("classic", "arcade", "lap"), 13000)
    end)

    it("a full disk behaves the same way", function()
      local fs, c = Memfs.new(), clock()
      local r = new(fs, c)
      fs:setCapacity(50)
      expect.eq(r:submit("classic", "arcade", "lap", { ms = 13000, colour = "red", players = 1 }), 1)
      expect.eq(r:persistFailed(), true)
      fs:setCapacity(nil)
      c.t = c.t + 31
      r:submit("classic", "arcade", "lap", { ms = 13100, colour = "red", players = 1 })
      expect.eq(r:persistFailed(), false)
      expect.eq(#new(fs, c):top("classic", "arcade", "lap"), 2, "the earlier record was not lost")
    end)

    it("no retry storm: one attempt per 30 s however many records arrive", function()
      local fs, c = Memfs.new(), clock()
      local r = new(fs, c)
      fs:setReadOnly(true)
      r:submit("classic", "arcade", "lap", { ms = 20000, colour = "red", players = 1 })
      local attempts = fs.writes
      expect.truthy(attempts >= 1 and attempts <= 2)
      for i = 1, 100 do
        c.t = c.t + 0.1
        r:submit("classic", "arcade", "lap", { ms = 19000 - i, colour = "red", players = 1 })
        r:flush()
      end
      expect.eq(fs.writes, attempts, "nothing written during the 30 s backoff")
      c.t = c.t + 15
      r:flush()
      expect.eq(fs.writes, attempts, "still inside the backoff window")
      c.t = c.t + 5.1
      r:flush()
      expect.eq(fs.writes, attempts * 2, "exactly one more attempt after 30 s")
      for _ = 1, 50 do r:flush() end
      expect.eq(fs.writes, attempts * 2)
      expect.eq(r:persistFailed(), true)
      fs:heal()
      c.t = c.t + 30
      expect.eq(r:flush(), true)
      expect.eq(r:persistFailed(), false)
      expect.eq(#new(fs, c):top("classic", "arcade", "lap"), 5)
    end)

    it("a clock that goes backwards cannot freeze the retries", function()
      local fs, c = Memfs.new(), clock(5000000)
      local r = new(fs, c)
      fs:setReadOnly(true)
      r:submit("classic", "arcade", "lap", { ms = 20000, colour = "red", players = 1 })
      c.t = 100 -- wall clock set back by hand
      r:flush()
      c.t = 131
      fs:heal()
      expect.eq(r:flush(), true)
    end)

    it("a filesystem that throws or lies never crashes the game", function()
      local c = clock()
      local boom = { read = function() error("x") end, write = function() error("y") end,
        exists = function() error("z") end, remove = function() error("w") end }
      local r = Records.new({ fs = boom, now = c.now }):load()
      expect.eq(r.notice, "unreadable")
      expect.eq(r:submit("classic", "arcade", "lap", { ms = 13000, colour = "red", players = 1 }), 1)
      expect.eq(r:persistFailed(), true)
      local liar = { read = function() return 42 end, write = function() return nil end,
        exists = function() return true end }
      r = Records.new({ fs = liar, now = c.now }):load()
      expect.eq(r.notice, "unreadable")
      expect.eq(r:submit("classic", "arcade", "lap", { ms = 13000, colour = "red", players = 1 }), 1)
      expect.eq(r:persistFailed(), true)
      local nothing = Records.new({ fs = {}, now = c.now }):load()
      expect.eq(nothing:submit("classic", "arcade", "lap", { ms = 13000, colour = "red", players = 1 }), 1)
      expect.eq(nothing:persistFailed(), true)
    end)

    it("a missing or broken clock only affects the stored time", function()
      local fs = Memfs.new()
      local r = Records.new({ fs = fs, now = function() error("no clock") end }):load()
      expect.eq(r:submit("classic", "arcade", "lap", { ms = 13000, colour = "red", players = 1 }), 1)
      expect.eq(r:top("classic", "arcade", "lap")[1].time, 0)
      local fs2 = Memfs.new()
      local r2 = Records.new({ fs = fs2 }):load()
      expect.eq(r2:submit("classic", "arcade", "lap", { ms = 13000, colour = "red", players = 1 }), 1)
      -- without a usable clock there is no backoff, so a disk that comes back is used again at the next save
      fs2:setReadOnly(true)
      r2:submit("classic", "arcade", "lap", { ms = 12000, colour = "red", players = 1 })
      expect.eq(r2:persistFailed(), true)
      fs2:heal()
      expect.eq(r2:flush(), true)
      expect.eq(r2:persistFailed(), false)
    end)
  end)

  describe("store: loading damaged files", function()
    local function flipOne(text)
      return (text:gsub("13000", "13001", 1))
    end

    it("a bad checksum falls back to the backup and keeps one copy of the bad file", function()
      local fs, c = Memfs.new(), clock()
      local r = seeded(fs, c)
      local good = fs:get("records.dat")
      fs:set("records.dat", flipOne(good))
      local r2 = new(fs, c)
      expect.eq(r2.notice, "corrupt_recovered")
      expect.eq(r2.recovery, "bak")
      expect.eq(summary(r2), summary(r))
      expect.eq(fs:get("records.dat.corrupt"), flipOne(good))
      -- the corrupt copy is made once: a second corruption does not overwrite the first evidence
      fs:set("records.dat", "garbage")
      new(fs, c)
      expect.eq(fs:get("records.dat.corrupt"), flipOne(good))
    end)

    it("truncated files (every cut length) never crash and never give a partial entry", function()
      local fs, c = Memfs.new(), clock()
      local r = seeded(fs, c)
      local good = fs:get("records.dat")
      fs:set("records.dat.bak", nil)
      for n = 0, #good - 2 do
        fs:set("records.dat", good:sub(1, n))
        local r2 = new(fs, c)
        expect.eq(#r2:top("classic", "arcade", "lap"), 0, "cut at " .. n)
        expect.eq(#r2:top("classic", "arcade", "heat"), 0, "cut at " .. n)
      end
      expect.eq(summary(r) ~= "", true)
    end)

    it("reads that come back truncated are treated like a truncated file", function()
      local fs, c = Memfs.new(), clock()
      seeded(fs, c)
      fs:truncateReads("^records%.dat$", 60)
      local r2 = new(fs, c)
      expect.eq(r2.notice, "corrupt_recovered")
      expect.eq(r2.recovery, "bak")
      expect.eq(#r2:top("classic", "arcade", "lap"), 2)
    end)

    it("an unreadable main file falls back to the backup, notice 'unreadable'", function()
      local fs, c = Memfs.new(), clock()
      seeded(fs, c)
      fs:failReads("^records%.dat$")
      local r2 = new(fs, c)
      expect.eq(r2.notice, "unreadable")
      expect.eq(#r2:top("classic", "arcade", "lap"), 2)
      fs:failReads("^records%.dat$", "raise")
      r2 = new(fs, c)
      expect.eq(r2.notice, "unreadable")
      expect.eq(#r2:top("classic", "arcade", "lap"), 2)
    end)

    it("both copies bad: defaults, a notice, and the next record is saved normally", function()
      local fs, c = Memfs.new(), clock()
      seeded(fs, c)
      fs:set("records.dat", "x")
      fs:set("records.dat.bak", "SPEEDWAY-DATA records 1\nlap classic arcade 13000 red 1 5\ncrc 00000000\n")
      local r2 = new(fs, c)
      expect.eq(r2.notice, "corrupt_recovered")
      expect.eq(r2.recovery, "defaults")
      expect.eq(#r2:top("classic", "arcade", "lap"), 0)
      expect.eq(r2:submit("classic", "arcade", "lap", { ms = 14000, colour = "red", players = 1 }), 1)
      expect.eq(r2:persistFailed(), false)
      local r3 = new(fs, c)
      expect.eq(r3.notice, nil)
      expect.eq(r3:best("classic", "arcade", "lap"), 14000)
    end)

    it("main missing but a backup present: the backup is used quietly", function()
      local fs, c = Memfs.new(), clock()
      seeded(fs, c)
      fs:set("records.dat", nil)
      local r2 = new(fs, c)
      expect.eq(r2.notice, nil)
      expect.eq(r2.recovery, "bak")
      expect.eq(#r2:top("classic", "arcade", "lap"), 2)
    end)

    it("a file of the wrong kind or with the wrong magic is corrupt, not data", function()
      for _, text in ipairs({ "SPEEDWAY-DATA settings 1\ncrc 00000000\n", "return { lap = {} }", "{}", "\0\0\0" }) do
        local fs, c = Memfs.new({ ["records.dat"] = text }), clock()
        local r = new(fs, c)
        expect.eq(r.notice, "corrupt_recovered")
        expect.eq(r:best("classic", "arcade", "lap"), nil)
      end
    end)

    it("saved data is never executed: code in a file is only text", function()
      _G.SPEEDWAY_PWNED = nil
      local text = "SPEEDWAY-DATA records 1\nlap classic arcade 13000 red 1 1 event=race\n"
        .. "lap x y 1 z 2 3 SPEEDWAY_PWNED=true\n"
      local fs = Memfs.new({ ["records.dat"] = text .. "crc " .. Codec.crcHex(text) .. "\n",
        ["settings.dat"] = "SPEEDWAY_PWNED = true\n" })
      local r = new(fs, clock())
      Settings.new({ fs = fs }):load()
      expect.eq(_G.SPEEDWAY_PWNED, nil)
      expect.eq(r:best("classic", "arcade", "lap"), 13000)
    end)
  end)

  describe("store: versions", function()
    local function newerFile()
      local rows = {
        { "lap", "classic", "arcade", "13000", "red", "1", "1700000000", "event=race", "ghost=7" },
        { "heat", "classic", "arcade", "56000", "blue", "2", "1700000001", "event=race" },
        { "lap", "classic", "arcade", "5", "blue", "2", "1700000001", "event=race" },      -- invalid: dropped
        { "weather", "classic", "rain" },                                                    -- unknown row: ignored
      }
      local text = assert(Codec.encode("records", 7, rows))
      return (text:gsub("crc %x+", "crc 00000000")) -- a v7 checksum may mean something else: not checked
    end

    it("a newer version is read best-effort and never overwritten", function()
      local text = newerFile()
      local fs, c = Memfs.new({ ["records.dat"] = text }), clock()
      local r = new(fs, c)
      expect.eq(r.notice, "newer_version")
      expect.eq(r:best("classic", "arcade", "lap"), 13000)
      expect.eq(r:best("classic", "arcade", "heat"), 56000)
      expect.eq(#r:top("classic", "arcade", "lap"), 1)
      expect.eq(r:persistFailed(), false, "nothing to save yet")
      -- the game keeps working with the records in memory...
      expect.eq(r:submit("classic", "arcade", "lap", { ms = 12000, colour = "white", players = 1 }), 1)
      expect.eq(r:best("classic", "arcade", "lap"), 12000)
      -- ...tells the UI they are not saved, and leaves the file and the disk alone
      expect.eq(r:persistFailed(), true)
      expect.eq(fs:get("records.dat"), text)
      expect.eq(fs.writes, 0)
      expect.eq(fs:get("records.dat.bak"), nil)
      r:flush()
      expect.eq(fs.writes, 0)
    end)

    it("a newer settings file is protected the same way", function()
      local text = assert(Codec.encode("settings", 3, { { "volume_master", "4" }, { "hologram", "on" } }))
      local fs = Memfs.new({ ["settings.dat"] = text })
      local s = Settings.new({ fs = fs, now = clock().now }):load()
      expect.eq(s.notice, "newer_version")
      expect.eq(s:get("volume_master"), 4)
      expect.eq(s:set("volume_master", 9), true)
      expect.eq(s:save(), false)
      expect.eq(s:persistFailed(), true)
      expect.eq(fs:get("settings.dat"), text)
      expect.eq(fs.writes, 0)
    end)

    it("an older version is migrated through the table of pure functions (fixture)", function()
      -- pretend the format is at version 3 and fixtures exist for versions 1 and 2
      local v1 = assert(Codec.encode("records", 1, { { "lap", "classic", "13000", "red" } }))
      local v2 = assert(Codec.encode("records", 2, { { "lap", "classic", "arcade", "13000", "red" } }))
      local steps = {
        [1] = function(rows) -- v1 had no profile column
          local out = {}
          for i, r in ipairs(rows) do out[i] = { r[1], r[2], "arcade", r[3], r[4] } end
          return out
        end,
        [2] = function(rows) -- v2 -> v3: players and time columns appear
          local out = {}
          for i, r in ipairs(rows) do out[i] = { r[1], r[2], r[3], r[4], r[5], "1", "0" } end
          return out
        end,
      }
      local function parse(rows) local n = {} for i, r in ipairs(rows) do n[i] = table.concat(r, ",") end return n end
      local function open(text)
        local fs = Memfs.new({ ["d.dat"] = text })
        local st = Store.new({ fs = fs, now = clock().now, path = "d.dat", kind = "records", version = 3,
          parse = parse, serialize = function(d) local o = {} for i, l in ipairs(d) do o[i] = { l } end return o end,
          steps = steps })
        return st, fs
      end
      local st = open(v1)
      local data, info = st:load()
      expect.eq(info.notice, nil)
      expect.eq(data[1], "lap,classic,arcade,13000,red,1,0")
      st = open(v2)
      data = st:load()
      expect.eq(data[1], "lap,classic,arcade,13000,red,1,0")
      -- saving writes the current version
      local st3, fs3 = open(v1)
      st3:load()
      expect.eq(st3:save({ "lap,classic" }), true)
      expect.eq(fs3:get("d.dat"):match("^SPEEDWAY%-DATA records (%d+)"), "3")
      -- a failing migration is a corrupt file (falls back to defaults), not a crash
      local bad = Store.new({ fs = Memfs.new({ ["d.dat"] = v1 }), path = "d.dat", kind = "records", version = 3,
        parse = parse, serialize = function() return {} end, steps = { [1] = function() error("bug") end, [2] = steps[2] } })
      local _, binfo = bad:load()
      expect.eq(binfo.notice, "corrupt_recovered")
    end)
  end)

  describe("settings", function()
    it("has the documented defaults", function()
      local s = Settings.new({ fs = Memfs.new(), now = clock().now }):load()
      for _, k in ipairs(Settings.VOLUME_KEYS) do
        expect.between(s:get(k), 0, 10)
      end
      expect.eq(s:get("muted"), false)
      expect.eq(s:get("music_in_race"), false)
      expect.eq(s:get("look"), "day")
      expect.eq(s:get("setup"), nil)
      expect.eq(s:get("nonsense"), nil)
    end)

    it("round trips volumes, mute, music_in_race, look and the last setup", function()
      local fs, c = Memfs.new(), clock()
      local s = Settings.new({ fs = fs, now = c.now }):load()
      expect.eq(s:set("volume_master", 3), true)
      expect.eq(s:set("volume_engines", 0), true)
      expect.eq(s:set("volume_music", 10), true)
      expect.eq(s:set("muted", true), true)
      expect.eq(s:set("music_in_race", true), true)
      expect.eq(s:set("setup", { competition = "custom", heats = 7, profile = "simulation", difficulty = "hard",
        tieBreak = true, look = "night" }), true)
      expect.eq(s:save(), true)
      local s2 = Settings.new({ fs = fs, now = c.now }):load()
      expect.eq(s2.notice, nil)
      expect.eq(s2:get("volume_master"), 3)
      expect.eq(s2:get("volume_engines"), 0)
      expect.eq(s2:get("volume_music"), 10)
      expect.eq(s2:get("muted"), true)
      expect.eq(s2:get("music_in_race"), true)
      expect.eq(s2:get("look"), "night")
      local su = s2:get("setup")
      expect.eq(su.competition, "custom")
      expect.eq(su.heats, 7)
      expect.eq(su.profile, "simulation")
      expect.eq(su.difficulty, "hard")
      expect.eq(su.tieBreak, true)
      expect.eq(su.look, "night")
      -- get() hands out copies
      su.heats = 99
      expect.eq(s2:get("setup").heats, 7)
    end)

    it("the saved file is the documented text format", function()
      local fs = Memfs.new()
      local s = Settings.new({ fs = fs, now = clock().now }):load()
      s:set("setup", { competition = "gp", profile = "arcade" })
      s:save()
      local text = fs:get("settings.dat")
      expect.truthy(text:find("^SPEEDWAY%-DATA settings 1\n"))
      expect.truthy(text:find("\nvolume_master 10\n"))
      expect.truthy(text:find("\nmuted 0\n"))
      expect.truthy(text:find("\nmusic_in_race 0\n"))
      expect.truthy(text:find("\nsetup competition=gp heats=4 profile=arcade difficulty=medium tiebreak=0 look=day\n"))
    end)

    it("set() validates strictly and leaves the old value on error", function()
      local s = Settings.new({ fs = Memfs.new(), now = clock().now }):load()
      local bad = { { "volume_master", 11 }, { "volume_master", -1 }, { "volume_master", 2.5 }, { "volume_master", "5" },
        { "volume_master", 0 / 0 }, { "muted", 1 }, { "music_in_race", "yes" }, { "look", "dusk" }, { "look", 1 },
        { "bogus", 1 }, { "setup", "x" }, { "setup", { competition = "marathon" } }, { "setup", { heats = 16 } },
        { "setup", { heats = 0 } }, { "setup", { profile = "Bad Id" } }, { "setup", { difficulty = "insane" } },
        { "setup", { tieBreak = "yes" } }, { "setup", { look = "dawn" } } }
      for i, b in ipairs(bad) do
        local ok, why = s:set(b[1], b[2])
        expect.eq(ok, false, "case " .. i)
        expect.truthy(type(why) == "string")
      end
      expect.eq(s:get("volume_master"), 10)
      expect.eq(s:get("setup"), nil)
    end)

    it("invalid values in the file fall back to defaults field by field; unknown keys are ignored", function()
      local rows = {
        { "volume_master", "11" }, { "volume_engines", "x" }, { "volume_effects", "3" }, { "volume_crowd", "-2" },
        { "muted", "yes" }, { "music_in_race", "1" }, { "look", "dusk" }, { "color_scheme", "pink" },
        { "setup", "competition=gp", "heats=99", "profile=Bad", "difficulty=hard", "tiebreak=1", "look=night", "zzz=1" },
      }
      local fs = Memfs.new({ ["settings.dat"] = assert(Codec.encode("settings", 1, rows)) })
      local s = Settings.new({ fs = fs, now = clock().now }):load()
      expect.eq(s.notice, nil)
      expect.eq(s:get("volume_master"), 10)
      expect.eq(s:get("volume_engines"), 9)
      expect.eq(s:get("volume_effects"), 3)
      expect.eq(s:get("volume_crowd"), 7)
      expect.eq(s:get("muted"), false)
      expect.eq(s:get("music_in_race"), true)
      local su = s:get("setup")
      expect.eq(su.competition, "gp")
      expect.eq(su.heats, 4, "bad heats -> default")
      expect.eq(su.profile, "arcade", "bad profile -> default")
      expect.eq(su.difficulty, "hard")
      expect.eq(su.tieBreak, true)
      expect.eq(su.look, "night")
      expect.eq(s:get("look"), "night", "standalone look follows the setup when it has no row of its own")
    end)

    it("look and setup.look stay one preference", function()
      local s = Settings.new({ fs = Memfs.new(), now = clock().now }):load()
      s:set("setup", { competition = "mini", look = "day" })
      s:set("look", "night")
      expect.eq(s:get("setup").look, "night")
      s:set("setup", { competition = "mini", look = "day" })
      expect.eq(s:get("look"), "day")
    end)

    it("corrupt settings recover from the backup, and a failed save is reported", function()
      local fs, c = Memfs.new(), clock()
      local s = Settings.new({ fs = fs, now = c.now }):load()
      s:set("volume_master", 2)
      s:save()
      fs:set("settings.dat", "garbage")
      local s2 = Settings.new({ fs = fs, now = c.now }):load()
      expect.eq(s2.notice, "corrupt_recovered")
      expect.eq(s2:get("volume_master"), 2)
      fs:setReadOnly(true)
      s2:set("volume_master", 5)
      expect.eq(s2:save(), false)
      expect.eq(s2:persistFailed(), true)
      expect.eq(s2:get("volume_master"), 5)
    end)

    it("records and settings share the codec but not the file", function()
      local fs, c = Memfs.new(), clock()
      seeded(fs, c)
      local s = Settings.new({ fs = fs, now = c.now }):load()
      s:save()
      expect.truthy(fs:get("records.dat"):find("^SPEEDWAY%-DATA records 1"))
      expect.truthy(fs:get("settings.dat"):find("^SPEEDWAY%-DATA settings 1"))
    end)
  end)
end
