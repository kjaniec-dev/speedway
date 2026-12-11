-- Version migration of saved data: a table of pure functions per kind. Pure Lua 5.1.
--
-- STEPS[kind][v] converts the rows of a version v file into the rows of version v + 1. Rows are the
-- token lists produced by the codec (never code). `run` applies the steps from the file's version up
-- to the current one. Both formats are at version 1 today, so the tables are empty: v1 is the first
-- version. The mechanism itself is proven by a fixture test that injects steps (tests/store).
local Migrate = {}

Migrate.CURRENT = { records = 1, settings = 1 }

-- Example of an entry, kept as documentation (version 2 does not exist yet):
--   Migrate.STEPS.records[1] = function(rows) ... return newRows end
Migrate.STEPS = { records = {}, settings = {} }

-- Returns the rows converted to `current`, or nil, reason. Never throws: a failing step is a
-- reason (the caller treats the file as unusable and falls back to the backup).
function Migrate.run(steps, rows, from, current)
  if from > current then return nil, "newer" end
  local cur = rows
  for v = from, current - 1 do
    local step = steps and steps[v]
    if type(step) ~= "function" then return nil, "no migration from version " .. v end
    local ok, out = pcall(step, cur)
    if not ok or type(out) ~= "table" then return nil, "migration from version " .. v .. " failed" end
    cur = out
  end
  return cur
end

return Migrate
