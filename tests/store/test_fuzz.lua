local Records = require("src.store.records")
local Settings = require("src.store.settings")
local Codec = require("src.store.codec")
local Memfs = require("src.store.memfs")

-- deterministic generator (the tests must not depend on math.random)
local function lcg(seed)
  local x = seed
  return function(n)
    x = (x * 16807) % 2147483647 -- Park-Miller: the product stays exact in a double
    return x % math.max(1, n) + 1
  end
end

local function validFile()
  local fs, t = Memfs.new(), 1700000000
  local r = Records.new({ fs = fs, now = function() return t end }):load()
  for i = 1, 5 do
    r:submit("classic", "arcade", "lap", { ms = 13000 + i * 100, colour = "red", players = 1 })
    r:submit("classic", "simulation", "heat", { ms = 55000 + i * 100, colour = "blue", players = 2 })
    r:submit("moon_base", "arcade", "lap", { ms = 21000 + i * 100, colour = "white", players = 3 })
  end
  return fs:get("records.dat")
end

local ODD = { "", "0", "-1", "99999999999999999999", "1e9", "0x10", "nan", "inf", "13000.5", "red;", "%s%s%s",
  ("9"):rep(400), "event=practice", "event=race", "\"", "'", "[[", "]]", "--", "return", "classic arcade" }

local function mutate(text, rnd)
  local kind = rnd(9)
  local n = #text
  if kind == 1 then -- flip a byte
    local p = rnd(n)
    return text:sub(1, p - 1) .. string.char(rnd(256) - 1) .. text:sub(p + 1)
  elseif kind == 2 then -- delete a range
    local a = rnd(n)
    return text:sub(1, a - 1) .. text:sub(a + rnd(40))
  elseif kind == 3 then -- truncate
    return text:sub(1, rnd(n))
  elseif kind == 4 then -- insert random printable junk
    local p, junk = rnd(n), {}
    for i = 1, rnd(30) do junk[i] = string.char(31 + rnd(95)) end
    return text:sub(1, p) .. table.concat(junk) .. text:sub(p + 1)
  elseif kind == 5 then -- replace a token by an odd value
    local toks, i = {}, 0
    for tok in text:gmatch("%S+") do toks[#toks + 1] = tok end
    local target = rnd(#toks)
    local out = text:gsub("%S+", function(tok)
      i = i + 1
      if i == target then return ODD[rnd(#ODD)] end
      return tok
    end)
    return out
  elseif kind == 6 then -- duplicate or drop a line
    local lines = {}
    for l in text:gmatch("[^\n]*\n") do lines[#lines + 1] = l end
    local p = rnd(#lines)
    if rnd(2) == 1 then table.insert(lines, p, lines[rnd(#lines)]) else table.remove(lines, p) end
    return table.concat(lines)
  elseif kind == 7 then -- swap two lines
    local lines = {}
    for l in text:gmatch("[^\n]*\n") do lines[#lines + 1] = l end
    local a, b = rnd(#lines), rnd(#lines)
    lines[a], lines[b] = lines[b], lines[a]
    return table.concat(lines)
  elseif kind == 8 then -- append junk after the checksum
    return text .. ODD[rnd(#ODD)] .. "\n"
  end
  return text:gsub("records 1", "records " .. (rnd(2) == 1 and "2" or "9"), 1) -- newer version
end

-- re-seal the checksum so the body mutation reaches the validators
local function reseal(text)
  local body = text:gsub("crc %x+\n?$", "")
  if body:sub(-1) ~= "\n" then body = body .. "\n" end
  return body .. "crc " .. Codec.crcHex(body) .. "\n"
end

local function checkRecords(r, expect)
  local lists = 0
  for stadium, byProfile in pairs(r.data) do
    expect.truthy(Records.validId(stadium), "stadium id")
    for profile, byKind in pairs(byProfile) do
      expect.truthy(Records.validId(profile), "profile id")
      for kind, list in pairs(byKind) do
        expect.truthy(Records.MS_RANGE[kind], "kind")
        expect.truthy(#list <= Records.TOP, "at most five")
        lists = lists + 1
        local last
        for _, e in ipairs(list) do
          local ok, why = Records.validEntry(kind, e)
          expect.truthy(ok, "invalid entry survived: " .. tostring(why))
          if last then expect.truthy(last <= e.ms, "sorted") end
          last = e.ms
        end
        local top = r:top(stadium, profile, kind)
        expect.eq(#top, #list)
      end
    end
  end
  return lists
end

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("store fuzz", function()
    it("mutated record files never throw and never yield an invalid entry", function()
      local good = validFile()
      local rnd = lcg(12345)
      local resealed, recovered, loaded = 0, 0, 0
      for i = 1, 1500 do
        local text = good
        for _ = 1, rnd(3) do text = mutate(text, rnd) end
        if rnd(2) == 1 then
          text = reseal(text)
          resealed = resealed + 1
        end
        local fs = Memfs.new({ ["records.dat"] = text })
        local ok, r = pcall(function()
          return Records.new({ fs = fs, now = function() return 1 end }):load()
        end)
        expect.truthy(ok, "load threw on mutation " .. i .. ": " .. tostring(r))
        checkRecords(r, expect)
        if r.notice == "corrupt_recovered" then recovered = recovered + 1 else loaded = loaded + 1 end
        -- the loaded object must stay usable
        local ok2, rank = pcall(r.submit, r, "classic", "arcade", "lap", { ms = 14000, colour = "red", players = 1 })
        expect.truthy(ok2, "submit threw after mutation " .. i .. ": " .. tostring(rank))
        checkRecords(r, expect)
      end
      expect.truthy(resealed > 500)
      expect.truthy(recovered > 100, "the corrupt path is exercised")
      expect.truthy(loaded > 100, "the accepted path is exercised")
    end)

    it("codec.decode never throws on random bytes and random mutations", function()
      local rnd = lcg(777)
      local good = validFile()
      for _ = 1, 400 do
        local junk = {}
        for i = 1, rnd(200) do junk[i] = string.char(rnd(256) - 1) end
        local ok = pcall(Codec.decode, table.concat(junk))
        expect.truthy(ok)
        ok = pcall(Codec.decode, mutate(good, rnd))
        expect.truthy(ok)
      end
    end)

    it("mutated settings files never throw and always give valid settings", function()
      local fs0 = Memfs.new()
      local s0 = Settings.new({ fs = fs0, now = function() return 1 end }):load()
      s0:set("setup", { competition = "custom", heats = 6, profile = "arcade", difficulty = "easy", tieBreak = true,
        look = "night" })
      s0:set("volume_music", 2)
      s0:save()
      local good = fs0:get("settings.dat")
      local rnd = lcg(4242)
      for i = 1, 600 do
        local text = good
        for _ = 1, rnd(3) do text = mutate(text, rnd) end
        text = text:gsub("records [29]", "settings 2")
        if rnd(2) == 1 then text = reseal(text) end
        local fs = Memfs.new({ ["settings.dat"] = text })
        local ok, s = pcall(function() return Settings.new({ fs = fs }):load() end)
        expect.truthy(ok, "settings load threw on mutation " .. i)
        for _, k in ipairs(Settings.VOLUME_KEYS) do
          local v = s:get(k)
          expect.truthy(v == math.floor(v) and v >= 0 and v <= 10, k)
        end
        expect.eq(type(s:get("muted")), "boolean")
        expect.eq(type(s:get("music_in_race")), "boolean")
        expect.truthy(Settings.LOOKS[s:get("look")])
        local su = s:get("setup")
        if su then
          expect.truthy(Settings.COMPETITIONS[su.competition])
          expect.between(su.heats, 1, 15)
          expect.truthy(Settings.DIFFICULTIES[su.difficulty])
          expect.eq(type(su.tieBreak), "boolean")
          expect.truthy(Settings.LOOKS[su.look])
          expect.truthy(Records.validId(su.profile))
        end
      end
    end)
  end)

  describe("store source hygiene", function()
    local FILES = { "src/store/codec.lua", "src/store/store.lua", "src/store/records.lua", "src/store/settings.lua",
      "src/store/migrate.lua", "src/store/memfs.lua", "src/arcade/eligibility.lua" }

    local function source(path)
      local f = io.open(path, "r")
      if not f then return nil end
      local text = f:read("*a")
      f:close()
      -- strip comments and string literals so a word in a comment cannot trip or hide anything
      text = text:gsub("%-%-%[%[.-%]%]", "")
      local out, rawCode = {}, {}
      for line in (text .. "\n"):gmatch("([^\n]*)\n") do
        if not line:find("^%s*%-%-") then rawCode[#rawCode + 1] = line end
        line = line:gsub('"[^"]*"', '""'):gsub("'[^']*'", "''"):gsub("%-%-.*$", "")
        out[#out + 1] = line
      end
      return table.concat(out, "\n"), table.concat(rawCode, "\n")
    end

    it("no load, loadstring, dofile, loadfile, setfenv or dynamic require on anything", function()
      local seen = 0
      for _, path in ipairs(FILES) do
        local code, raw = source(path)
        if code then
          seen = seen + 1
          for _, bad in ipairs({ "loadstring", "dofile", "loadfile", "setfenv", "getfenv", "string%.dump", "debug%." }) do
            expect.eq(code:find(bad), nil, path .. " uses " .. bad)
          end
          -- (a method called load, as in store:load(), is ours and fine; the global function is not)
          expect.eq((" " .. code):find("[^%w_:%.]load%s*%("), nil, path .. " calls load(")
          expect.eq((" " .. code):find("[^%w_:%.]load%s*[\"'{]"), nil, path .. " calls load")
          -- every require names a module with a literal string
          for arg in raw:gmatch("%f[%w_]require%s*(%b())") do
            expect.truthy(arg:find('^%("src%.[%w_%.]+"%)$'), path .. " has a non-literal require " .. arg)
          end
          expect.eq(raw:find("%f[%w_]require%s*[^%s%(]"), nil, path .. " requires without parentheses")
        end
      end
      if not love then expect.eq(seen, #FILES, "source files were found") end
    end)

    it("the pure modules touch neither LÖVE, the real filesystem, the clock nor random numbers", function()
      for _, path in ipairs(FILES) do
        local code = source(path)
        if code then
          expect.eq(code:find("%f[%w_]love%."), nil, path .. " uses love")
          expect.eq(code:find("%f[%w_]io%."), nil, path .. " uses io")
          expect.eq(code:find("%f[%w_]os%."), nil, path .. " uses os")
          expect.eq(code:find("math%.random"), nil, path .. " uses math.random")
          expect.eq(code:find("src%.core%.rng"), nil, path .. " uses the simulation rng")
          expect.eq(code:find("%f[%w_]goto%f[%W]"), nil, path .. " uses goto (not Lua 5.1)")
        end
      end
    end)
  end)
end
