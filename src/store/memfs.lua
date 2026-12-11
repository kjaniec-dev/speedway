-- In-memory filesystem implementing the store's fs interface, with failure injection for tests
-- (and for a developer who wants to see "RECORDS NOT SAVED"). Pure Lua 5.1, no LÖVE.
--
--   local fs = Memfs.new()
--   fs.read(path) -> string | nil        fs.write(path, s) -> ok, err
--   fs.exists(path) -> bool              fs.remove(path) -> bool
-- (plain functions, so they can be handed over as a table of callbacks)
--
-- Injection (all reversible with fs:heal()):
--   fs:setReadOnly(true)            every write fails ("read-only")
--   fs:setCapacity(bytes)           a write that would take the total above this fails ("disk full")
--   fs:failWritesTo(pattern)        writes to paths matching the Lua pattern fail
--   fs:tearWrites(n, silent, pat)   writes (to paths matching pat, default all) keep only the first n bytes;
--                                   silent=true still reports success
--   fs:truncateReads(pattern, n)    reads of matching paths return only the first n bytes
--   fs:failReads(pattern, mode)     reads of matching paths: mode "nil" (default) returns nil although
--                                   the file exists, "raise" throws
--   fs:failExists(true)             exists() throws
--   fs:failAfterWrites(n)           the n+1th and later writes fail
-- Counters: fs.writes, fs.reads, fs.log (list of "write path ok|fail" strings).
local Memfs = {}
Memfs.__index = Memfs

function Memfs.new(initial)
  local fs = setmetatable({ files = {}, writes = 0, reads = 0, log = {} }, Memfs)
  for k, v in pairs(initial or {}) do fs.files[k] = v end
  -- plain functions (no self) so the table works as the injected interface
  fs.read = function(path) return Memfs.doRead(fs, path) end
  fs.write = function(path, text) return Memfs.doWrite(fs, path, text) end
  fs.exists = function(path) return Memfs.doExists(fs, path) end
  fs.remove = function(path) return Memfs.doRemove(fs, path) end
  return fs
end

function Memfs:heal()
  self.readOnly, self.capacity, self.failPattern, self.tear = nil, nil, nil, nil
  self.truncPattern, self.truncBytes, self.readFail, self.existsFails, self.okWrites = nil, nil, nil, nil, nil
end

function Memfs:setReadOnly(on) self.readOnly = on and true or nil end
function Memfs:setCapacity(bytes) self.capacity = bytes end
function Memfs:failWritesTo(pattern) self.failPattern = pattern end
function Memfs:tearWrites(n, silent, pattern)
  self.tear = n and { n = n, silent = silent and true or false, pattern = pattern } or nil
end
function Memfs:truncateReads(pattern, n) self.truncPattern, self.truncBytes = pattern, n end
function Memfs:failReads(pattern, mode)
  self.readFail = pattern and { pattern = pattern, mode = mode or "nil" } or nil
end
function Memfs:failExists(on) self.existsFails = on and true or nil end
function Memfs:failAfterWrites(n) self.okWrites = n end

function Memfs:total(except)
  local n = 0
  for p, s in pairs(self.files) do
    if p ~= except then n = n + #s end
  end
  return n
end

local function note(fs, what, path, ok)
  fs.log[#fs.log + 1] = what .. " " .. path .. (ok and " ok" or " fail")
end

function Memfs.doExists(fs, path)
  if fs.existsFails then error("exists failed (injected)") end
  return fs.files[path] ~= nil
end

function Memfs.doRead(fs, path)
  fs.reads = fs.reads + 1
  local text = fs.files[path]
  if text == nil then return nil, "not found" end
  local rf = fs.readFail
  if rf and path:find(rf.pattern) then
    if rf.mode == "raise" then error("read failed (injected)") end
    return nil, "unreadable (injected)"
  end
  if fs.truncPattern and path:find(fs.truncPattern) then return text:sub(1, fs.truncBytes) end
  return text
end

function Memfs.doWrite(fs, path, text)
  fs.writes = fs.writes + 1
  if type(text) ~= "string" then
    note(fs, "write", path, false)
    return false, "not a string"
  end
  local why
  if fs.readOnly then
    why = "read-only"
  elseif fs.failPattern and path:find(fs.failPattern) then
    why = "write refused (injected)"
  elseif fs.okWrites and fs.writes > fs.okWrites then
    why = "write refused (injected, after n writes)"
  elseif fs.capacity and fs:total(path) + #text > fs.capacity then
    why = "disk full"
  end
  if why then
    note(fs, "write", path, false)
    return false, why
  end
  local tear = fs.tear
  if tear and (not tear.pattern or path:find(tear.pattern)) then
    fs.files[path] = text:sub(1, tear.n)
    note(fs, "write", path, tear.silent)
    if tear.silent then return true end
    return false, "torn write (injected)"
  end
  fs.files[path] = text
  note(fs, "write", path, true)
  return true
end

function Memfs.doRemove(fs, path)
  local had = fs.files[path] ~= nil
  fs.files[path] = nil
  return had
end

-- test helpers
function Memfs:set(path, text) self.files[path] = text end
function Memfs:get(path) return self.files[path] end

return Memfs
