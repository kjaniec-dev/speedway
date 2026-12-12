-- One saved document on an injected filesystem: load with recovery, write with a verified backup,
-- no crash and no retry storm when the disk misbehaves. Pure Lua 5.1, no LÖVE.
--
-- fs interface (see docs/g3/RECORDS.md): read(path) -> string|nil, write(path, s) -> ok, err,
-- exists(path) -> bool. Every fs call is wrapped in pcall: a throwing or lying filesystem is a
-- failure to handle, never an error for the game.
--
--   local st = Store.new{ fs = fs, now = fn, path = "records.dat", kind = "records", version = 1,
--                         parse = function(rows, version, newer) -> data, droppedCount,
--                         serialize = function(data) -> rows, steps = { [v] = fn } (optional) }
--   local data, info = st:load()   -- info = { notice, recovery, source, dropped, newer }
--   st:save(data) -> ok            -- may be skipped (backoff / newer file); st:failed() tells the UI
local Codec = require("src.store.codec")
local Migrate = require("src.store.migrate")

local Store = {}
Store.__index = Store

Store.BACKOFF = 30 -- seconds between write attempts after a failure

function Store.new(opts)
  local s = setmetatable({}, Store)
  s.fs = opts.fs
  s.nowFn = opts.now
  s.path = opts.path
  s.bakPath = opts.path .. ".bak"
  s.corruptPath = opts.path .. ".corrupt"
  s.kind, s.version = opts.kind, opts.version
  s.parse, s.serialize = opts.parse, opts.serialize
  s.steps = opts.steps or Migrate.STEPS[opts.kind] or {}
  s.backoff = opts.backoff or Store.BACKOFF
  s.newer = false      -- the file on disk is from a newer game: read best-effort, never written
  s.dirty = false      -- memory has changes the disk does not
  s.failedFlag = false -- the last write attempt failed
  s.retryAt = nil
  s.lastError = nil
  s.attempts, s.successes = 0, 0
  return s
end

-- Seconds from the injected clock, or nil when there is none / it fails (then there is no write backoff:
-- a broken clock must not lock saving out for good).
function Store:clock()
  if not self.nowFn then return nil end
  local ok, t = pcall(self.nowFn)
  if ok and type(t) == "number" and t == t then return t end
  return nil
end

-- the same for time stamps: 0 = unknown
function Store:now()
  return self:clock() or 0
end

-- fs wrappers -------------------------------------------------------------------------------------

-- text | nil, "missing" | "unreadable"
local function readFile(fs, path)
  local okE, there = pcall(fs.exists, path)
  if okE and not there then return nil, "missing" end
  local okR, text = pcall(fs.read, path)
  if okR and type(text) == "string" then return text end
  -- exists() itself failed and read finds nothing: the file is simply not there
  if not okE and okR and text == nil then return nil, "missing" end
  return nil, "unreadable"
end

-- write and verify by reading back
local function put(fs, path, text)
  local ok, res, err = pcall(fs.write, path, text)
  if not ok then return false, "write raised: " .. tostring(res) end
  if not res then return false, tostring(err or "write failed") end
  local ok2, back = pcall(fs.read, path)
  if not ok2 or back ~= text then return false, "verify failed for " .. path end
  return true
end

-- loading -------------------------------------------------------------------------------------------

-- Interpret one file's text. Returns "ok", data, dropped, newer | "corrupt", reason.
function Store:interpret(text)
  local doc, why = Codec.decode(text)
  if not doc then return "corrupt", why end
  if doc.kind ~= self.kind then return "corrupt", "wrong kind " .. doc.kind end
  if doc.version > self.version then
    -- a newer game wrote it: best effort (known rows, validators, no checksum), and never overwrite
    local ok, data, dropped = pcall(self.parse, doc.rows, doc.version, true)
    if not ok then return "corrupt", "parse failed" end
    return "ok", data, dropped or 0, true
  end
  if doc.crc ~= "ok" then return "corrupt", "checksum " .. doc.crc end
  local rows, merr = Migrate.run(self.steps, doc.rows, doc.version, self.version)
  if not rows then return "corrupt", merr end
  local ok, data, dropped = pcall(self.parse, rows, self.version, false)
  if not ok then return "corrupt", "parse failed" end
  return "ok", data, dropped or 0, false
end

local function copyCorrupt(self, text)
  local ok, there = pcall(self.fs.exists, self.corruptPath)
  if ok and there then return end -- the first evidence is kept, no repeated writes
  pcall(self.fs.write, self.corruptPath, text:sub(1, Codec.MAX_BYTES))
end

-- Never throws. Returns data (from main, else .bak, else defaults = self.parse({})) and an info table.
function Store:load()
  local info = { notice = nil, recovery = nil, source = "none", dropped = 0, newer = false }
  local data
  local text, status = readFile(self.fs, self.path)
  local main
  if text then
    local res, a, b, c = self:interpret(text)
    if res == "ok" then
      data, info.dropped, info.newer = a, b, c
      info.source = "main"
      main = "ok"
    else
      main = "corrupt"
      copyCorrupt(self, text)
    end
  else
    main = status
  end
  if main ~= "ok" then
    local btext = readFile(self.fs, self.bakPath)
    if btext then
      local res, a, b, c = self:interpret(btext)
      if res == "ok" then
        data, info.dropped, info.newer = a, b, c
        info.source, info.recovery = "bak", "bak"
      end
    end
    if main == "corrupt" then info.notice = "corrupt_recovered" end
    if main == "unreadable" then info.notice = "unreadable" end
    if not data then
      info.recovery = (main ~= "missing") and "defaults" or nil
      local _, d = pcall(self.parse, {}, self.version, false)
      data = d
    end
  end
  if info.newer then
    self.newer = true
    info.notice = "newer_version"
  end
  self.data = data
  self.info = info
  return data, info
end

-- saving ----------------------------------------------------------------------------------------------

function Store:fail(reason)
  self.failedFlag = true
  self.lastError = reason
  local t = self:clock()
  self.retryAt = t and (t + self.backoff) or nil
  return false
end

-- Write now: .bak first (verified), then the main file (verified). One attempt per call.
function Store:write()
  self.attempts = self.attempts + 1
  local okS, rows = pcall(self.serialize, self.data)
  if not okS then return self:fail("serialize failed") end
  local text, err = Codec.encode(self.kind, self.version, rows)
  if not text then return self:fail("encode failed: " .. tostring(err)) end
  local ok, why = put(self.fs, self.bakPath, text)
  if not ok then return self:fail(why) end
  ok, why = put(self.fs, self.path, text)
  if not ok then return self:fail(why) end
  self.dirty, self.failedFlag, self.retryAt, self.lastError = false, false, nil, nil
  self.successes = self.successes + 1
  return true
end

-- Remember `data` as current and try to persist it. Returns true when it is on disk.
-- Skipped (false) while a newer file is protected or during the backoff after a failure.
function Store:save(data)
  self.data = data
  self.dirty = true
  return self:flush()
end

-- Retry a pending write if one is due; harmless to call every frame.
function Store:flush()
  if not self.dirty then return true end
  if self.newer then self.lastError = "newer_version"; return false end
  if self.retryAt then
    local t = self:clock()
    if t and t < self.retryAt then
      if self.retryAt - t > self.backoff then self.retryAt = t + self.backoff end -- clock went backwards
      return false
    end
  end
  return self:write()
end

-- true while changes exist that could not be saved (UI: RECORDS NOT SAVED)
function Store:failed()
  return self.dirty and (self.failedFlag or self.newer) or false
end

return Store
