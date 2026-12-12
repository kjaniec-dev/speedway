-- Local records (top 5 per stadium, profile and kind), persisted through the Store. Pure Lua 5.1.
--
-- Keys come from the caller: records[stadiumId][profileId][kind]. Nothing here names a stadium or a
-- profile; ids only have to look like `[a-z0-9_]{1,24}`. Kinds: "lap" (best lap) and "heat" (best
-- heat time). Difficulty and the number of players do not partition the table. Every entry carries
-- the reserved field event = "race" (future modes get their own event value).
--
-- File rows (format version 1):
--   lap  <stadium> <profile> <ms> <colour> <players> <unixtime> event=race
--   heat <stadium> <profile> <ms> <colour> <players> <unixtime> event=race
-- Extra trailing tokens are ignored (forward compatibility); a row that fails any validator is
-- dropped, never repaired.
local Store = require("src.store.store")

local Records = {}
Records.__index = Records

Records.VERSION = 1
Records.TOP = 5
Records.KINDS = { "lap", "heat" }
Records.COLOURS = { red = true, blue = true, white = true, yellow = true }
Records.MS_RANGE = { lap = { 5000, 600000 }, heat = { 10000, 600000 } }
Records.PLAYERS_MAX = 4
Records.TIME_MAX = 99999999999
Records.MAX_KEYS = 256 -- distinct stadium/profile/kind lists kept

local floor = math.floor

-- validators ---------------------------------------------------------------------------------------

function Records.validId(s)
  return type(s) == "string" and #s >= 1 and #s <= 24 and s:find("^[a-z0-9_]+$") ~= nil
end

local function isInt(v) return type(v) == "number" and v == v and v == floor(v) and v > -1e15 and v < 1e15 end

-- Entry fields as numbers/strings (not tokens). Returns true or false, reason.
function Records.validEntry(kind, e)
  local range = Records.MS_RANGE[kind]
  if not range then return false, "kind" end
  if type(e) ~= "table" then return false, "entry" end
  if not isInt(e.ms) or e.ms < range[1] or e.ms > range[2] then return false, "ms" end
  if type(e.colour) ~= "string" or not Records.COLOURS[e.colour] then return false, "colour" end
  if not isInt(e.players) or e.players < 1 or e.players > Records.PLAYERS_MAX then return false, "players" end
  if not isInt(e.time) or e.time < 0 or e.time > Records.TIME_MAX then return false, "time" end
  if e.event ~= nil and e.event ~= "race" then return false, "event" end
  return true
end

local function uint(tok, maxDigits)
  if #tok > maxDigits or not tok:find("^%d+$") then return nil end
  return tonumber(tok)
end

-- tokens -> key, entry | nil
local function parseRow(tok)
  local kind = tok[1]
  if not Records.MS_RANGE[kind] then return nil end -- unknown row kinds are ignored, not an error
  if #tok < 7 then return nil, true end
  if not Records.validId(tok[2]) or not Records.validId(tok[3]) then return nil, true end
  local e = { ms = uint(tok[4], 7), colour = tok[5], players = uint(tok[6], 1), time = uint(tok[7], 11),
    event = "race" }
  for i = 8, #tok do
    local k, v = tok[i]:match("^([a-z_]+)=(%S*)$")
    if k == "event" then e.event = v end
  end
  if not Records.validEntry(kind, e) then return nil, true end
  return kind, e
end

local function lessEntry(a, b)
  if a.ms ~= b.ms then return a.ms < b.ms end
  if a.time ~= b.time then return a.time < b.time end
  return a.seq < b.seq
end

-- data = { [stadium] = { [profile] = { lap = {entries}, heat = {entries} } } }
local function parse(rows)
  local data, dropped, seq, keys = {}, 0, 0, 0
  for _, tok in ipairs(rows) do
    local kind, e = parseRow(tok)
    if kind then
      local byProfile = data[tok[2]]
      local byKind = byProfile and byProfile[tok[3]]
      local list = byKind and byKind[kind]
      if not list and keys >= Records.MAX_KEYS then
        dropped = dropped + 1
      else
        if not list then
          keys = keys + 1
          byProfile = byProfile or {}
          data[tok[2]] = byProfile
          byKind = byKind or {}
          byProfile[tok[3]] = byKind
          list = {}
          byKind[kind] = list
        end
        seq = seq + 1
        e.seq = seq
        list[#list + 1] = e
      end
    elseif e then
      dropped = dropped + 1
    end
  end
  for _, byProfile in pairs(data) do
    for _, byKind in pairs(byProfile) do
      for _, list in pairs(byKind) do
        table.sort(list, lessEntry)
        for i = Records.TOP + 1, #list do list[i] = nil end
      end
    end
  end
  return data, dropped
end

local function sortedKeys(t)
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = k end
  table.sort(keys)
  return keys
end

local function serialize(data)
  local rows = {}
  for _, stadium in ipairs(sortedKeys(data)) do
    for _, profile in ipairs(sortedKeys(data[stadium])) do
      for _, kind in ipairs(Records.KINDS) do
        for _, e in ipairs(data[stadium][profile][kind] or {}) do
          rows[#rows + 1] = { kind, stadium, profile, e.ms, e.colour, e.players, e.time, "event=" .. e.event }
        end
      end
    end
  end
  return rows
end

-- API --------------------------------------------------------------------------------------------------

-- opts = { fs = <fs interface>, now = fn -> unix seconds, path = "records.dat", backoff = 30 (tests) }
function Records.new(opts)
  local r = setmetatable({}, Records)
  r.store = Store.new({ fs = opts.fs, now = opts.now, path = opts.path or "records.dat", kind = "records",
    version = Records.VERSION, parse = parse, serialize = serialize, backoff = opts.backoff, steps = opts.steps })
  r.data = {}
  r.seq = 0
  r.notice = nil
  r.dropped = 0
  return r
end

-- Never throws. Sets r.notice = nil | "corrupt_recovered" | "newer_version" | "unreadable";
-- r.recovery = nil | "bak" | "defaults" says what the notice was recovered from.
function Records:load()
  local data, info = self.store:load()
  self.data = data or {}
  self.notice, self.recovery, self.dropped = info.notice, info.recovery, info.dropped
  self.source = info.source
  for _, byProfile in pairs(self.data) do
    for _, byKind in pairs(byProfile) do
      for _, list in pairs(byKind) do
        for _, e in ipairs(list) do self.seq = math.max(self.seq, e.seq or 0) end
      end
    end
  end
  return self
end

local function listFor(self, stadium, profile, kind, create)
  if not Records.validId(stadium) or not Records.validId(profile) or not Records.MS_RANGE[kind] then return nil end
  local byProfile = self.data[stadium]
  if not byProfile then
    if not create then return nil end
    byProfile = {}
    self.data[stadium] = byProfile
  end
  local byKind = byProfile[profile]
  if not byKind then
    if not create then return nil end
    byKind = {}
    byProfile[profile] = byKind
  end
  local list = byKind[kind]
  if not list and create then
    list = {}
    byKind[kind] = list
  end
  return list
end

local function countKeys(self)
  local n = 0
  for _, byProfile in pairs(self.data) do
    for _, byKind in pairs(byProfile) do
      for _ in pairs(byKind) do n = n + 1 end
    end
  end
  return n
end

-- Best first, at most n (default and maximum 5): fresh copies { ms, colour, players, time }.
function Records:top(stadium, profile, kind, n)
  local list = listFor(self, stadium, profile, kind, false)
  local out = {}
  if not list then return out end
  n = math.min(type(n) == "number" and floor(n) or Records.TOP, Records.TOP)
  for i = 1, math.min(n, #list) do
    local e = list[i]
    out[i] = { ms = e.ms, colour = e.colour, players = e.players, time = e.time }
  end
  return out
end

function Records:best(stadium, profile, kind)
  local list = listFor(self, stadium, profile, kind, false)
  return list and list[1] and list[1].ms or nil
end

-- What rank would `ms` get (1..5), or nil: for showing NEW RECORD before anything is written.
function Records:rankFor(stadium, profile, kind, ms)
  local list = listFor(self, stadium, profile, kind, false) or {}
  if type(ms) ~= "number" or ms ~= ms then return nil end
  local rank = 1
  for _, e in ipairs(list) do
    if e.ms <= ms then rank = rank + 1 end
  end
  if rank > Records.TOP then return nil end
  return rank
end

-- Insert in memory. Returns rank (1..5) | nil, reason. Does not write.
function Records:insert(stadium, profile, kind, entry)
  if type(entry) ~= "table" then return nil, "entry" end
  local e = { ms = entry.ms, colour = entry.colour, players = entry.players, event = entry.event or "race" }
  if type(e.ms) == "number" and e.ms == e.ms then e.ms = floor(e.ms + 0.5) end
  local t = entry.time
  if t == nil then t = self.store:now() end
  if type(t) == "number" and t == t then t = floor(t) end
  e.time = t
  if not Records.validId(stadium) or not Records.validId(profile) then return nil, "id" end
  local okE, why = Records.validEntry(kind, e)
  if not okE then return nil, why end
  local list = listFor(self, stadium, profile, kind, false)
  if not list and countKeys(self) >= Records.MAX_KEYS then return nil, "too many keys" end
  list = listFor(self, stadium, profile, kind, true)
  self.seq = self.seq + 1
  e.seq = self.seq
  list[#list + 1] = e
  table.sort(list, lessEntry)
  local rank
  for i, x in ipairs(list) do if x == e then rank = i end end
  for i = Records.TOP + 1, #list do list[i] = nil end
  if rank > Records.TOP then return nil, "not in top" end
  return rank
end

-- Insert one entry and persist at once. Returns its rank or nil (not good enough / invalid).
function Records:submit(stadium, profile, kind, entry)
  local rank, why = self:insert(stadium, profile, kind, entry)
  if not rank then return nil, why end
  self.store:save(self.data)
  return rank
end

-- Insert several entries of one stadium/profile with a single write. entries[i].kind is "lap"|"heat".
-- Returns a list of ranks (false where an entry did not make the top 5).
function Records:submitMany(stadium, profile, entries)
  local ranks, any = {}, false
  for i, e in ipairs(entries or {}) do
    local rank = self:insert(stadium, profile, e.kind, e)
    ranks[i] = rank or false
    if rank then any = true end
  end
  if any then self.store:save(self.data) end
  return ranks
end

-- true while records could not be written (read-only disk, full disk, newer file protected...)
function Records:persistFailed()
  return self.store:failed()
end

-- Retry a pending write when its backoff has passed; cheap to call often.
function Records:flush()
  return self.store:flush()
end

return Records
