-- Sprite atlas loader for the pre-rendered bike + rider frames (see tools/art/bake.lua).
-- An atlas holds trimmed frames; each frame knows its offset from the bike's ground origin so
-- sprites are placed by the simulated position only. LÖVE-dependent.
local Sprites = {}
Sprites.__index = Sprites

-- size: "m" (640x512 layout) or "s" (512x384 layout)
function Sprites.load(size)
  local self = setmetatable({}, Sprites)
  self.meta = require("assets.sprites.bike_" .. size)
  self.images = {}
  for i, file in ipairs(self.meta.pages) do
    local img = love.graphics.newImage("assets/sprites/" .. file)
    img:setFilter("nearest", "nearest")
    self.images[i] = img
  end
  self.quads = {}
  for name in pairs(self.meta.sets) do self.quads[name] = {} end
  self.n = self.meta.n
  return self
end

-- Draw frame idx (0-based) of a set with the bike origin at screen (sx, sy). Optional sx2, sy2 are not
-- used; extra tint/alpha comes from the current LÖVE colour.
function Sprites:draw(name, idx, sx, sy)
  local set = self.meta.sets[name]
  local o = idx * 7
  local f = set.f
  local w = f[o + 4]
  if w == 0 then return end
  local qs = self.quads[name]
  local q = qs[idx]
  local img = self.images[f[o + 1]]
  if not q then
    local pw, ph = self.meta.pageSize[f[o + 1]][1], self.meta.pageSize[f[o + 1]][2]
    q = love.graphics.newQuad(f[o + 2], f[o + 3], w, f[o + 5], pw, ph)
    qs[idx] = q
  end
  love.graphics.draw(img, q, sx + f[o + 6], sy + f[o + 7])
end

return Sprites
