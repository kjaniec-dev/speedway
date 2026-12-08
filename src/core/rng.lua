-- Seeded deterministic PRNG (Park–Miller "minimal standard", multiplier 48271).
-- Uses only double arithmetic (exact below 2^53), so it gives identical sequences on
-- LuaJIT, PUC Lua 5.1 and Lua compiled to WebAssembly. State is a plain table.
local M = {}

local MOD = 2147483647
local MUL = 48271

function M.new(seed)
  seed = math.floor(tonumber(seed) or 1) % MOD
  if seed <= 0 then seed = seed + MOD - 1 end
  return { state = seed }
end

-- Uniform float in [0, 1).
function M.next(r)
  r.state = (r.state * MUL) % MOD
  return (r.state - 1) / (MOD - 1)
end

-- Uniform float in [lo, hi).
function M.range(r, lo, hi)
  return lo + (hi - lo) * M.next(r)
end

-- Uniform integer in [lo, hi].
function M.int(r, lo, hi)
  return lo + math.floor(M.next(r) * (hi - lo + 1))
end

return M
