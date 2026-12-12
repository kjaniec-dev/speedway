-- Minimal dependency-free test runner (LuaJIT, Lua 5.1, or inside LÖVE via --test).
-- Usage: luajit tests/run.lua [filter]
package.path = "./?.lua;./?/init.lua;" .. package.path

local T = { passed = 0, failed = 0, failures = {} }

local currentGroup = ""

function T.describe(name, fn)
  local prev = currentGroup
  currentGroup = prev == "" and name or (prev .. " > " .. name)
  fn()
  currentGroup = prev
end

function T.it(name, fn)
  local full = currentGroup .. " > " .. name
  if T.filter and not full:find(T.filter, 1, true) then return end
  local ok, err = xpcall(fn, debug.traceback)
  if ok then
    T.passed = T.passed + 1
    io.write(".")
  else
    T.failed = T.failed + 1
    T.failures[#T.failures + 1] = { name = full, err = err }
    io.write("F")
  end
  io.flush()
end

local function fmt(v)
  if type(v) == "number" then return string.format("%.6g", v) end
  return tostring(v)
end

local expect = {}
T.expect = expect

function expect.truthy(v, msg)
  if not v then error(msg or "expected truthy value", 2) end
end
function expect.eq(a, b, msg)
  if a ~= b then error((msg and msg .. ": " or "") .. "expected " .. fmt(b) .. ", got " .. fmt(a), 2) end
end
function expect.near(a, b, tol, msg)
  if math.abs(a - b) > tol then
    error((msg and msg .. ": " or "") .. "expected " .. fmt(b) .. " ±" .. fmt(tol) .. ", got " .. fmt(a), 2)
  end
end
function expect.lt(a, b, msg)
  if not (a < b) then error((msg and msg .. ": " or "") .. "expected " .. fmt(a) .. " < " .. fmt(b), 2) end
end
function expect.gt(a, b, msg)
  if not (a > b) then error((msg and msg .. ": " or "") .. "expected " .. fmt(a) .. " > " .. fmt(b), 2) end
end
function expect.between(a, lo, hi, msg)
  if not (a >= lo and a <= hi) then
    error((msg and msg .. ": " or "") .. "expected " .. fmt(a) .. " in [" .. fmt(lo) .. ", " .. fmt(hi) .. "]", 2)
  end
end
function expect.errors(fn, pattern)
  local ok, err = pcall(fn)
  if ok then error("expected an error", 2) end
  if pattern and not tostring(err):find(pattern, 1, true) then
    error("error '" .. tostring(err) .. "' does not contain '" .. pattern .. "'", 2)
  end
end
function expect.finite(v, msg)
  if v ~= v or v == math.huge or v == -math.huge then error((msg or "value") .. " is not finite", 2) end
end

local FILES = {
  "tests.test_core",
  "tests.test_track",
  "tests.test_bike",
  "tests.test_laps",
  "tests.test_input",
  "tests.test_router",
  "tests.test_sim",
  "tests.test_contact",
  "tests.test_heat",
  "tests.test_referee",
  "tests.test_competition",
  "tests.test_session",
  "tests.test_lifecycle",
  "tests.test_carryover",
  "tests.test_baseline",
  "tests.test_assets",
  "tests.test_fallen",
  "tests.test_screen",
  "tests.test_stadium",
  "tests.test_hud",
  "tests.g3.test_launch",
  "tests.g3.test_handover",
  "tests.g3.test_audio_safety",
  "tests.g3.test_laptail",
}

-- G3: every stream registers its own test modules in its own index file (tests/<area>/index.lua returns a list
-- of module names), so parallel work never edits the same lines here.
local INDEXES = { "tests.audio.index", "tests.store.index", "tests.arcade.index", "tests.screens.index" }

function T.run(filter)
  T.filter = filter
  local t0 = os.clock()
  local all = {}
  for _, mod in ipairs(FILES) do all[#all + 1] = mod end
  for _, index in ipairs(INDEXES) do
    package.loaded[index] = nil
    for _, mod in ipairs(require(index)) do all[#all + 1] = mod end
  end
  for _, mod in ipairs(all) do
    package.loaded[mod] = nil
    local fn = require(mod)
    fn(T)
  end
  io.write("\n")
  for _, f in ipairs(T.failures) do
    io.write("\nFAIL: ", f.name, "\n", f.err, "\n")
  end
  io.write(string.format("\n%d passed, %d failed (%.2fs, %s)\n", T.passed, T.failed, os.clock() - t0,
    jit and jit.version or _VERSION))
  return T.failed == 0
end

-- Run directly from the command line (not when required from LÖVE).
if not love then
  local ok = T.run(arg and arg[1])
  os.exit(ok and 0 or 1)
end

return T
