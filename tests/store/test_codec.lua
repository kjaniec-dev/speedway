local Codec = require("src.store.codec")
local Migrate = require("src.store.migrate")

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("store codec", function()
    it("crc32 matches the standard check values", function()
      expect.eq(Codec.crcHex("123456789"), "CBF43926")
      expect.eq(Codec.crcHex(""), "00000000")
      expect.eq(Codec.crcHex("a"), "E8B7BE43")
    end)

    it("round trips rows exactly and ends with a crc line", function()
      local rows = { { "lap", "classic", "arcade", 13620, "red", 1, 1700000000, "event=race" }, { "x", "y" } }
      local text = assert(Codec.encode("records", 1, rows))
      expect.truthy(text:find("^SPEEDWAY%-DATA records 1\n"))
      expect.truthy(text:find("\ncrc %x%x%x%x%x%x%x%x\n$"))
      local doc = assert(Codec.decode(text))
      expect.eq(doc.kind, "records")
      expect.eq(doc.version, 1)
      expect.eq(doc.crc, "ok")
      expect.eq(#doc.rows, 2)
      expect.eq(doc.rows[1][4], "13620")
      expect.eq(doc.rows[1][8], "event=race")
      expect.eq(doc.rows[2][2], "y")
    end)

    it("encode refuses what could not be read back", function()
      expect.eq(Codec.encode("records", 1, { { "a b" } }), nil)    -- space inside a token
      expect.eq(Codec.encode("records", 1, { { "a\n" } }), nil)    -- control character
      expect.eq(Codec.encode("records", 1, { { "é" } }), nil)      -- not ASCII
      expect.eq(Codec.encode("records", 1, { { "crc", "1" } }), nil) -- would look like the checksum
      expect.eq(Codec.encode("records", 1, { { 1.5 } }), nil)
      expect.eq(Codec.encode("Records", 1, {}), nil)
      expect.eq(Codec.encode("records", 0, {}), nil)
    end)

    it("reports a changed byte as a bad checksum, a cut file as missing", function()
      local text = assert(Codec.encode("records", 1, { { "lap", "classic", "arcade", 13620, "red", 1, 5 } }))
      local changed = text:gsub("13620", "13621")
      expect.eq(assert(Codec.decode(changed)).crc, "bad")
      expect.eq(assert(Codec.decode(text:sub(1, #text - 12))).crc, "missing")
      expect.eq(assert(Codec.decode(text:sub(1, #text - 3))).crc, "bad") -- crc line cut in the middle
      local lower = text:gsub("crc (%x+)", function(h) return "crc " .. h:lower() end)
      expect.eq(assert(Codec.decode(lower)).crc, "bad")
    end)

    it("accepts CRLF line endings and a missing final newline", function()
      local text = assert(Codec.encode("records", 1, { { "a", "b" } }))
      expect.eq(assert(Codec.decode((text:gsub("\n", "\r\n")))).crc, "ok")
      expect.eq(assert(Codec.decode(text:sub(1, #text - 1))).crc, "ok")
    end)

    it("rejects what is not a container, without throwing", function()
      local junk = { "", "\n\n", "hello", "SPEEDWAY-DATA", "SPEEDWAY-DATA records", "SPEEDWAY-DATA records x",
        "SPEEDWAY-DATA records 0\ncrc 00000000\n", "SPEEDWAY-DATA records 99999\n", "speedway-data records 1\n",
        "SPEEDWAY-DATA Records 1\n", "SPEEDWAY-DATA records 1 extra\n", "\0\1\2", "\255\254", (("x"):rep(300000)),
        "SPEEDWAY-DATA records 1\n" .. ("a\n"):rep(5000) }
      for _, text in ipairs(junk) do
        local doc, why = Codec.decode(text)
        expect.eq(doc, nil, "should be rejected: " .. text:sub(1, 30))
        expect.truthy(type(why) == "string")
      end
      for _, v in ipairs({ 1, true, false, {}, print }) do expect.eq(Codec.decode(v), nil) end
      expect.eq(Codec.decode(nil), nil)
    end)

    it("rejects non-printable bytes anywhere in the file", function()
      local text = assert(Codec.encode("records", 1, { { "a", "b" } }))
      expect.eq(Codec.decode(text .. "\0"), nil)
      expect.eq(Codec.decode((text:gsub("a b", "a\tb"))), nil)
      expect.eq(Codec.decode("\239\187\191" .. text), nil) -- BOM
    end)

    it("drops a stray crc row in the middle and keeps unknown rows for the caller to ignore", function()
      local text = "SPEEDWAY-DATA settings 3\nfoo 1\ncrc 00000000\nbar 2\n"
      local doc = assert(Codec.decode(text))
      expect.eq(doc.crc, "missing")
      expect.eq(#doc.rows, 2)
    end)
  end)

  describe("store migrate", function()
    it("applies the steps in order from the file version to the current one", function()
      local steps = {
        [1] = function(rows) local o = {} for i, r in ipairs(rows) do o[i] = { r[1], r[2], "x" } end return o end,
        [2] = function(rows) local o = {} for i, r in ipairs(rows) do o[i] = { r[1], r[2], r[3], "y" } end return o end,
      }
      local out = assert(Migrate.run(steps, { { "a", "b" } }, 1, 3))
      expect.eq(table.concat(out[1], ","), "a,b,x,y")
      out = assert(Migrate.run(steps, { { "a", "b", "x" } }, 2, 3))
      expect.eq(table.concat(out[1], ","), "a,b,x,y")
      out = assert(Migrate.run(steps, { { "q" } }, 3, 3))
      expect.eq(out[1][1], "q")
    end)

    it("fails cleanly: missing step, throwing step, bad result, newer file", function()
      expect.eq(Migrate.run({}, {}, 1, 2), nil)
      expect.eq(Migrate.run({ [1] = function() error("boom") end }, {}, 1, 2), nil)
      expect.eq(Migrate.run({ [1] = function() return "no" end }, {}, 1, 2), nil)
      local _, why = Migrate.run({}, {}, 5, 2)
      expect.eq(why, "newer")
    end)

    it("version 1 is the first: nothing to migrate yet", function()
      expect.eq(Migrate.CURRENT.records, 1)
      expect.eq(Migrate.CURRENT.settings, 1)
      expect.eq(next(Migrate.STEPS.records), nil)
      expect.eq(next(Migrate.STEPS.settings), nil)
    end)
  end)
end
