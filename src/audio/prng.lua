-- The audio layer's own small seeded generator (Park-Miller, exact in doubles). Audio never draws from the
-- simulation's generator: a test greps src/audio for that, and another one hashes a whole Session with and without
-- audio attached. Pure Lua 5.1.
local Prng = {}
Prng.__index = Prng

local floor, abs = math.floor, math.abs

function Prng.new(seed)
  local s = floor(abs(seed or 1)) % 2147483646 + 1
  local r = setmetatable({ s = s }, Prng)
  for _ = 1, 4 do r:next() end
  return r
end

function Prng:next() -- uniform in (0, 1)
  self.s = (self.s * 16807) % 2147483647
  return self.s / 2147483647
end

function Prng:noise() return self:next() * 2 - 1 end -- (-1, 1)
function Prng:range(a, b) return a + (b - a) * self:next() end
function Prng:int(a, b) return a + floor(self:next() * (b - a + 1)) end

return Prng
