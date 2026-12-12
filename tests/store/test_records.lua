local Records = require("src.store.records")
local Codec = require("src.store.codec")
local Memfs = require("src.store.memfs")

local function clock(t0)
  local c = { t = t0 or 1700000000 }
  c.now = function() return c.t end
  return c
end

local function new(fs, c, extra)
  local opts = { fs = fs, now = c.now, path = "records.dat" }
  for k, v in pairs(extra or {}) do opts[k] = v end
  return Records.new(opts):load()
end

local function lap(ms, colour, players) return { ms = ms, colour = colour or "red", players = players or 1 } end

local function fileWith(rows, version)
  return assert(Codec.encode("records", version or 1, rows))
end

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("records", function()
    it("a fresh store is empty and healthy", function()
      local fs, c = Memfs.new(), clock()
      local r = new(fs, c)
      expect.eq(r.notice, nil)
      expect.eq(#r:top("classic", "arcade", "lap"), 0)
      expect.eq(r:best("classic", "arcade", "lap"), nil)
      expect.eq(r:persistFailed(), false)
      expect.eq(fs.writes, 0)
    end)

    it("keeps the five best, best first, and says which rank an entry took", function()
      local fs, c = Memfs.new(), clock()
      local r = new(fs, c)
      expect.eq(r:submit("classic", "arcade", "lap", lap(14000)), 1)
      expect.eq(r:submit("classic", "arcade", "lap", lap(13000, "blue")), 1)
      expect.eq(r:submit("classic", "arcade", "lap", lap(13500, "white", 3)), 2)
      expect.eq(r:submit("classic", "arcade", "lap", lap(15000)), 4)
      expect.eq(r:submit("classic", "arcade", "lap", lap(16000)), 5)
      expect.eq(r:submit("classic", "arcade", "lap", lap(17000)), nil, "sixth best is not kept")
      expect.eq(r:submit("classic", "arcade", "lap", lap(12000, "yellow")), 1)
      local top = r:top("classic", "arcade", "lap")
      expect.eq(#top, 5)
      local ms = {}
      for i, e in ipairs(top) do ms[i] = e.ms end
      expect.eq(table.concat(ms, ","), "12000,13000,13500,14000,15000")
      expect.eq(top[1].colour, "yellow")
      expect.eq(top[3].players, 3)
      expect.eq(top[1].time, 1700000000)
      expect.eq(r:best("classic", "arcade", "lap"), 12000)
      expect.eq(#r:top("classic", "arcade", "lap", 2), 2)
      expect.eq(#r:top("classic", "arcade", "lap", 99), 5)
    end)

    it("an equal time ranks behind the one already there", function()
      local fs, c = Memfs.new(), clock()
      local r = new(fs, c)
      expect.eq(r:submit("classic", "arcade", "heat", { ms = 60000, colour = "red", players = 1 }), 1)
      c.t = c.t + 10
      expect.eq(r:submit("classic", "arcade", "heat", { ms = 60000, colour = "blue", players = 2 }), 2)
      local top = r:top("classic", "arcade", "heat")
      expect.eq(top[1].colour, "red")
      expect.eq(top[2].colour, "blue")
      -- and the order survives a reload
      local r2 = new(fs, c)
      expect.eq(r2:top("classic", "arcade", "heat")[1].colour, "red")
    end)

    it("top() returns copies: changing them does not change the records", function()
      local r = new(Memfs.new(), clock())
      r:submit("classic", "arcade", "lap", lap(13000))
      local top = r:top("classic", "arcade", "lap")
      top[1].ms = 1
      top[2] = { ms = 2 }
      expect.eq(r:best("classic", "arcade", "lap"), 13000)
      expect.eq(#r:top("classic", "arcade", "lap"), 1)
    end)

    it("kinds, stadiums and profiles are separate; nothing is hard-coded to classic or arcade", function()
      local fs, c = Memfs.new(), clock()
      local r = new(fs, c)
      expect.eq(r:submit("classic", "arcade", "lap", lap(13000)), 1)
      expect.eq(r:submit("moonbase_7", "arcade", "lap", lap(21000, "blue")), 1)
      expect.eq(r:submit("classic", "drift_pro", "lap", lap(14000, "white")), 1)
      expect.eq(r:submit("classic", "arcade", "heat", { ms = 52000, colour = "red", players = 1 }), 1)
      expect.eq(r:best("classic", "arcade", "lap"), 13000)
      expect.eq(r:best("moonbase_7", "arcade", "lap"), 21000)
      expect.eq(r:best("classic", "drift_pro", "lap"), 14000)
      expect.eq(r:best("moonbase_7", "drift_pro", "lap"), nil)
      expect.eq(r:best("moonbase_7", "arcade", "heat"), nil)
      expect.eq(r:best("classic", "arcade", "heat"), 52000)
      -- a record in one stadium does not displace entries in another
      for i = 1, 6 do r:submit("moonbase_7", "arcade", "lap", lap(20000 - i * 10)) end
      expect.eq(#r:top("classic", "arcade", "lap"), 1)
      expect.eq(#r:top("moonbase_7", "arcade", "lap"), 5)
      -- and it all survives a reload with the keys intact
      local r2 = new(fs, c)
      expect.eq(r2:best("moonbase_7", "arcade", "lap"), 19940)
      expect.eq(r2:best("classic", "drift_pro", "lap"), 14000)
      expect.eq(r2:best("classic", "arcade", "lap"), 13000)
      expect.eq(r2:best("classic", "arcade", "heat"), 52000)
      expect.eq(r2:best("classic", "moonbase_7", "lap"), nil)
    end)

    it("difficulty does not partition records and is not part of the key", function()
      local r = new(Memfs.new(), clock())
      r:submit("classic", "arcade", "lap", { ms = 13000, colour = "red", players = 1, difficulty = "easy" })
      r:submit("classic", "arcade", "lap", { ms = 12500, colour = "red", players = 1, difficulty = "hard" })
      expect.eq(#r:top("classic", "arcade", "lap"), 2)
      expect.eq(r:top("classic", "arcade", "lap")[1].difficulty, nil)
    end)

    it("refuses invalid submissions without throwing and without writing", function()
      local fs, c = Memfs.new(), clock()
      local r = new(fs, c)
      local bad = {
        { "classic", "arcade", "lap", lap(100) },                       -- too fast
        { "classic", "arcade", "lap", lap(700000) },                    -- too slow
        { "classic", "arcade", "lap", lap(0 / 0) },
        { "classic", "arcade", "lap", lap(math.huge) },
        { "classic", "arcade", "lap", lap("13000") },
        { "classic", "arcade", "lap", lap(13000, "green") },            -- not a helmet
        { "classic", "arcade", "lap", lap(13000, "red", 0) },
        { "classic", "arcade", "lap", lap(13000, "red", 5) },
        { "classic", "arcade", "lap", lap(13000, "red", 1.5) },
        { "classic", "arcade", "lap", { ms = 13000, colour = "red", players = 1, event = "practice" } },
        { "classic", "arcade", "lap", { ms = 13000, colour = "red", players = 1, time = -5 } },
        { "classic", "arcade", "lap", { ms = 13000, colour = "red", players = 1, time = "x" } },
        { "classic", "arcade", "best", lap(13000) },
        { "Classic", "arcade", "lap", lap(13000) },
        { "classic", "ar cade", "lap", lap(13000) },
        { "classic", "", "lap", lap(13000) },
        { ("a"):rep(25), "arcade", "lap", lap(13000) },
        { "classic", "arcade", "lap", "13000" },
        { "classic", "arcade", "lap", nil },
        { nil, nil, nil, nil },
        { 5, {}, true, {} },
      }
      for i, a in ipairs(bad) do
        local rank = r:submit(a[1], a[2], a[3], a[4])
        expect.eq(rank, nil, "case " .. i)
      end
      expect.eq(fs.writes, 0)
      expect.eq(r:persistFailed(), false)
      -- reads with strange keys never throw either
      expect.eq(#r:top(nil, nil, nil), 0)
      expect.eq(#r:top({}, 5, "lap"), 0)
      expect.eq(r:best("classic", "arcade", "nope"), nil)
    end)

    it("heat times accept the real range of a heat and laps accept short laps", function()
      local r = new(Memfs.new(), clock())
      expect.eq(r:submit("classic", "arcade", "lap", lap(13500)), 1) -- a real lap is shorter than 20 s
      expect.eq(r:submit("classic", "arcade", "heat", { ms = 56177, colour = "red", players = 1 }), 1)
      expect.eq(r:submit("classic", "arcade", "heat", { ms = 5000, colour = "red", players = 1 }), nil)
      expect.eq(r:submit("classic", "arcade", "lap", lap(56177.4)), 2) -- rounded to a whole millisecond
    end)

    it("submit(...) persists at once; submitMany writes once for several entries", function()
      local fs, c = Memfs.new(), clock()
      local r = new(fs, c)
      r:submit("classic", "arcade", "lap", lap(13000))
      expect.eq(fs.writes, 2) -- .bak then main
      expect.truthy(fs:get("records.dat"))
      expect.eq(fs:get("records.dat"), fs:get("records.dat.bak"))
      local w = fs.writes
      local ranks = r:submitMany("classic", "arcade", {
        { kind = "lap", ms = 12000, colour = "red", players = 1 },
        { kind = "lap", ms = 12500, colour = "red", players = 1 },
        { kind = "heat", ms = 50000, colour = "red", players = 1 },
        { kind = "lap", ms = 100, colour = "red", players = 1 },
      })
      expect.eq(fs.writes, w + 2)
      expect.eq(ranks[1], 1)
      expect.eq(ranks[2], 2)
      expect.eq(ranks[3], 1)
      expect.eq(ranks[4], false)
      -- nothing qualified: nothing written
      w = fs.writes
      r:submitMany("classic", "arcade", { { kind = "lap", ms = 100, colour = "red", players = 1 },
        { kind = "nope", ms = 13000, colour = "red", players = 1 } })
      expect.eq(fs.writes, w)
    end)

    it("the saved file is the documented text format", function()
      local fs, c = Memfs.new(), clock(1765000000)
      local r = new(fs, c)
      r:submit("classic", "arcade", "heat", { ms = 56177, colour = "red", players = 2 })
      r:submit("classic", "arcade", "lap", lap(13620, "blue"))
      local text = fs:get("records.dat")
      local lines = {}
      for l in text:gmatch("[^\n]+") do lines[#lines + 1] = l end
      expect.eq(lines[1], "SPEEDWAY-DATA records 1")
      expect.eq(lines[2], "lap classic arcade 13620 blue 1 1765000000 event=race")
      expect.eq(lines[3], "heat classic arcade 56177 red 2 1765000000 event=race")
      expect.eq(lines[4], "crc " .. Codec.crcHex(table.concat(lines, "\n", 1, 3) .. "\n"))
    end)

    it("load keeps valid rows only, ignores unknown keys and extra columns, never repairs", function()
      local rows = {
        { "lap", "classic", "arcade", "13000", "red", "1", "1700000000", "event=race" },
        { "lap", "classic", "arcade", "13100", "blue", "2", "1700000001", "event=race", "future=1", "more" },
        { "lap", "classic", "arcade", "13200", "white", "3", "1700000002" },                -- event omitted: race
        { "lap", "classic", "arcade", "13300", "red", "1", "1700000003", "event=practice" },  -- other event: dropped
        { "lap", "classic", "arcade", "999", "red", "1", "1700000004", "event=race" },        -- too fast
        { "lap", "classic", "arcade", "13400", "green", "1", "1700000005", "event=race" },    -- bad colour
        { "lap", "classic", "arcade", "13500", "red", "9", "1700000006", "event=race" },      -- bad players
        { "lap", "classic", "arcade", "13500", "red", "1", "-1", "event=race" },              -- bad time
        { "lap", "classic", "arcade", "13500", "red", "1" },                                  -- too short
        { "lap", "Classic", "arcade", "13500", "red", "1", "1", "event=race" },               -- bad id
        { "lap", "classic", "arcade", "13e3", "red", "1", "1", "event=race" },
        { "lap", "classic", "arcade", "-13000", "red", "1", "1", "event=race" },
        { "lap", "classic", "arcade", "0x3000", "red", "1", "1", "event=race" },
        { "lap", "classic", "arcade", "13000.5", "red", "1", "1", "event=race" },
        { "rating", "classic", "arcade", "5" },                                                -- unknown row kind
        { "heat", "classic", "arcade", "55000", "yellow", "4", "1700000009", "event=race" },
      }
      local fs, c = Memfs.new({ ["records.dat"] = fileWith(rows) }), clock()
      local r = new(fs, c)
      expect.eq(r.notice, nil)
      local top = r:top("classic", "arcade", "lap")
      expect.eq(#top, 3)
      expect.eq(top[1].ms, 13000)
      expect.eq(top[2].ms, 13100)
      expect.eq(top[3].ms, 13200)
      expect.eq(r:best("classic", "arcade", "heat"), 55000)
      expect.eq(r.dropped, 11)
    end)

    it("load trims a file with more than five entries per list to the best five", function()
      local rows = {}
      for i = 1, 12 do
        rows[#rows + 1] = { "lap", "classic", "arcade", tostring(20000 - i * 100), "red", "1", tostring(1700000000 + i),
          "event=race" }
      end
      local r = new(Memfs.new({ ["records.dat"] = fileWith(rows) }), clock())
      local top = r:top("classic", "arcade", "lap")
      expect.eq(#top, 5)
      expect.eq(top[1].ms, 18800)
      expect.eq(top[5].ms, 19200)
    end)

    it("bounds the number of lists it will hold", function()
      local rows = {}
      for i = 1, Records.MAX_KEYS + 20 do
        rows[#rows + 1] = { "lap", "s" .. i, "arcade", "13000", "red", "1", "1", "event=race" }
      end
      local r = new(Memfs.new({ ["records.dat"] = fileWith(rows) }), clock())
      expect.eq(r.dropped, 20)
      expect.eq(r:submit("one_more", "arcade", "lap", lap(13000)), nil)
    end)

    it("settings-style data in a records file is not accepted", function()
      local fs = Memfs.new({ ["records.dat"] = assert(Codec.encode("settings", 1, { { "muted", "1" } })) })
      local r = new(fs, clock())
      expect.eq(r.notice, "corrupt_recovered")
      expect.eq(#r:top("classic", "arcade", "lap"), 0)
    end)
  end)
end
