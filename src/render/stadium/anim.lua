-- Animated stadium pieces (spectators, flags, blinking lamps, mechanics) as a tiny sprite atlas.
-- Every item is a rectangle of the stadium that has a few pre-drawn frames; at run time each item
-- costs one quad draw from one shared canvas (LÖVE batches those), nothing is allocated per frame.
--
--   local A = Anim.new(frames)
--   A:add(x, y, w, h, rate, phase, drawFn, layer, idle)   -- drawFn(frame) paints in screen coordinates
--   A:bake()                                         -- renders all frames into one canvas
--   A:draw(time, layer)                              -- layer "base" (default) or "glow" (additive)
-- Frame choice = floor(time * rate + phase) % frames, so items of one set stay out of step.
local Anim = {}
Anim.__index = Anim

local floor = math.floor

function Anim.new(frames)
  return setmetatable({ frames = frames or 6, items = {}, canvas = nil, cost = 0 }, Anim)
end

-- idle = number of extra "empty" frames after the real ones (the item rests for idle/rate seconds)
function Anim:add(x, y, w, h, rate, phase, drawFn, layer, idle)
  local it = { x = floor(x), y = floor(y), w = floor(w), h = floor(h), rate = rate, phase = phase or 0, draw = drawFn,
    layer = layer or "base", idle = idle or 0 }
  self.items[#self.items + 1] = it
  return it
end

-- Atlas width (power of two so it is friendly to every GPU).
local ATLAS_W = 1024

function Anim:bake()
  local F = self.frames
  -- shelf packing: each item is one row block of w * F pixels
  local px, py, rowH = 0, 0, 0
  for _, it in ipairs(self.items) do
    local bw = it.w * F
    if bw > ATLAS_W then error("animated item too wide: " .. it.w) end
    if px + bw > ATLAS_W then px, py, rowH = 0, py + rowH, 0 end
    it.ax, it.ay = px, py
    px = px + bw
    if it.h > rowH then rowH = it.h end
  end
  local H = py + rowH
  self.height = H
  if #self.items == 0 then return end
  local cv = love.graphics.newCanvas(ATLAS_W, H)
  cv:setFilter("nearest", "nearest")
  love.graphics.push("all")
  love.graphics.setCanvas(cv)
  love.graphics.clear(0, 0, 0, 0)
  love.graphics.setBlendMode("alpha")
  for _, it in ipairs(self.items) do
    it.quads = {}
    for k = 1, F do
      local ax = it.ax + (k - 1) * it.w
      love.graphics.push()
      love.graphics.setScissor(ax, it.ay, it.w, it.h)
      love.graphics.translate(ax - it.x, it.ay - it.y)
      love.graphics.setColor(1, 1, 1, 1)
      it.draw(k)
      love.graphics.pop()
      love.graphics.setScissor()
      it.quads[k] = love.graphics.newQuad(ax, it.ay, it.w, it.h, ATLAS_W, H)
    end
  end
  love.graphics.pop()
  self.canvas = cv
end

function Anim:draw(time, layer)
  local cv = self.canvas
  if not cv then return end
  local F = self.frames
  layer = layer or "base"
  love.graphics.setColor(1, 1, 1, 1)
  -- the atlas was painted onto a transparent canvas, so its colours are premultiplied
  love.graphics.setBlendMode(layer == "glow" and "add" or "alpha", "premultiplied")
  local items = self.items
  for i = 1, #items do
    local it = items[i]
    if it.layer == layer then
      local k = floor(time * it.rate + it.phase) % (F + it.idle) + 1
      if k <= F then love.graphics.draw(cv, it.quads[k], it.x, it.y) end
    end
  end
  love.graphics.setBlendMode("alpha")
end

return Anim
