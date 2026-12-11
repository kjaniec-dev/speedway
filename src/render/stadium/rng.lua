-- Tiny deterministic pseudo random generator (pure Lua, identical on every platform and runtime).
-- Visual randomness only; the simulation has its own generator in src/core.
local Rng = {}
Rng.__index = Rng

local MOD = 4294967296

function Rng.new(seed)
  return setmetatable({ s = ((seed or 1) * 2654435761 + 12345) % MOD }, Rng)
end

-- random() -> [0,1); random(n) -> 1..n; random(m, n) -> m..n
function Rng:random(m, n)
  self.s = (self.s * 1664525 + 1013904223) % MOD
  local r = self.s / MOD
  if not m then return r end
  if not n then m, n = 1, m end
  return m + math.floor(r * (n - m + 1))
end

return Rng
