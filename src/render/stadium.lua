-- Builds the static stadium image (G0 placeholder art, generated from track data):
-- outfield, simple grandstands with crowd, floodlight masts, textured dirt track with
-- an inside-to-outside colour gradient (readable surface), grass infield, kerb, fence
-- with boards and the start line. Rendered once into a canvas per resolution.
local Track = require("src.sim.track")
local Layout = require("src.render.layout")

local Stadium = {}

local function mix(a, b, t)
  return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t }
end

local function noiseImage(w, h, rnd, lo, hi, speckle)
  local img = love.image.newImageData(w, h)
  img:mapPixel(function()
    local v = lo + (hi - lo) * rnd:random()
    if speckle and rnd:random() < speckle then v = v * 0.8 end
    return v, v, v, 1
  end)
  local tex = love.graphics.newImage(img)
  tex:setFilter("nearest", "nearest")
  tex:setWrap("repeat", "repeat")
  return tex
end

-- Triangle-strip mesh between two offsets (d0 -> d1) along the whole track.
local function bandMesh(tr, L, d0f, d1f, colorAt, tex)
  local verts = {}
  local W, H = L.w, L.h
  local function pt(i, d)
    local x = tr.x[i] + tr.nx[i] * d
    local y = tr.y[i] + tr.ny[i] * d
    return L.ox + x * L.ppm, L.oy - y * L.ppm
  end
  for i = 1, tr.n do
    local j = i % tr.n + 1
    local a0, a1 = d0f(i), d1f(i)
    local b0, b1 = d0f(j), d1f(j)
    local x1, y1 = pt(i, a0)
    local x2, y2 = pt(i, a1)
    local x3, y3 = pt(j, b1)
    local x4, y4 = pt(j, b0)
    local c1, c2 = colorAt(i, 0), colorAt(i, 1)
    local c3, c4 = colorAt(j, 1), colorAt(j, 0)
    local function v(x, y, c) verts[#verts + 1] = { x, y, x / W * 4, y / H * 4, c[1], c[2], c[3], 1 } end
    v(x1, y1, c1); v(x2, y2, c2); v(x3, y3, c3)
    v(x1, y1, c1); v(x3, y3, c3); v(x4, y4, c4)
  end
  local mesh = love.graphics.newMesh(verts, "triangles", "static")
  if tex then mesh:setTexture(tex) end
  return mesh
end

local function polyline(tr, L, dfun)
  local pts = {}
  for i = 1, tr.n + 1 do
    local k = (i - 1) % tr.n + 1
    local d = dfun(k)
    local x = tr.x[k] + tr.nx[k] * d
    local y = tr.y[k] + tr.ny[k] * d
    pts[#pts + 1] = L.ox + x * L.ppm
    pts[#pts + 1] = L.oy - y * L.ppm
  end
  return pts
end

local function drawCrowd(rnd, x, y, w, h, rows)
  -- stand structure
  love.graphics.setColor(0.28, 0.29, 0.33)
  love.graphics.rectangle("fill", x, y, w, h)
  love.graphics.setColor(0.2, 0.21, 0.24)
  local rowH = h / rows
  for r = 0, rows - 1 do
    love.graphics.rectangle("fill", x, y + r * rowH + rowH - 1, w, 1)
  end
  -- spectators: 2x2 blobs with random shirt colours
  local palette = {
    { 0.85, 0.2, 0.2 }, { 0.2, 0.35, 0.85 }, { 0.95, 0.95, 0.9 }, { 0.95, 0.8, 0.2 },
    { 0.3, 0.3, 0.32 }, { 0.15, 0.55, 0.3 }, { 0.6, 0.2, 0.55 }, { 0.9, 0.55, 0.2 },
  }
  for r = 0, rows - 1 do
    local cy = y + r * rowH + 1
    local cx = x + 1 + rnd:random(0, 2)
    while cx < x + w - 3 do
      if rnd:random() < 0.82 then
        local c = palette[rnd:random(1, #palette)]
        love.graphics.setColor(c)
        love.graphics.rectangle("fill", cx, cy + 1, 2, 2)
        love.graphics.setColor(0.93, 0.78, 0.62)
        love.graphics.rectangle("fill", cx, cy, 2, 1)
      end
      cx = cx + 3 + rnd:random(0, 1)
    end
  end
end

function Stadium.build(tr, L)
  local def = tr.def
  local vis = def.visual or {}
  local rnd = love.math.newRandomGenerator(7)
  local canvas = love.graphics.newCanvas(L.w, L.h)
  canvas:setFilter("nearest", "nearest")
  love.graphics.push("all")
  love.graphics.setCanvas({ canvas, stencil = true })
  love.graphics.clear(vis.outfield or { 0.2, 0.22, 0.24 })
  love.graphics.setLineStyle("rough")

  -- outfield texture
  local ground = noiseImage(64, 64, rnd, 0.9, 1.0, 0.05)
  love.graphics.setColor(vis.outfield or { 0.2, 0.22, 0.24 })
  love.graphics.draw(ground, love.graphics.newQuad(0, 0, L.w, L.h, 64, 64), 0, 0)

  -- grandstands above and below the track
  local topH = math.max(0, math.floor(L.trackTop) - L.hudTop - 4)
  local botH = math.max(0, L.h - L.hudBottom - math.floor(L.trackBottom) - 4)
  if topH > 8 then drawCrowd(rnd, 24, L.hudTop + 2, L.w - 48, topH, math.floor(topH / 6)) end
  if botH > 8 then drawCrowd(rnd, 24, math.floor(L.trackBottom) + 2, L.w - 48, botH, math.floor(botH / 6)) end

  -- floodlight masts at the four corners of the outfield
  local b = tr.bounds
  for _, c in ipairs({ { b.minX, b.maxY }, { b.maxX, b.maxY }, { b.minX, b.minY }, { b.maxX, b.minY } }) do
    local sx, sy = Layout.toScreen(L, c[1], c[2])
    sx = sx + (c[1] < 0 and -2 or 2)
    sy = sy + (c[2] > 0 and -2 or 2)
    love.graphics.setColor(0, 0, 0, 0.35)
    love.graphics.rectangle("fill", sx - 2, sy - 1, 6, 6)
    love.graphics.setColor(0.55, 0.57, 0.6)
    love.graphics.rectangle("fill", sx - 3, sy - 3, 6, 6)
    love.graphics.setColor(1, 0.97, 0.8)
    love.graphics.rectangle("fill", sx - 2, sy - 2, 4, 2)
  end

  -- safety zone outside the fence
  local outer = function(i) return tr.w[i] end
  local apron = bandMesh(tr, L, outer, function(i) return tr.w[i] + 1.4 end,
    function() return { 0.32, 0.30, 0.28 } end, ground)
  love.graphics.setColor(1, 1, 1)
  love.graphics.draw(apron)

  -- racing surface: inside compacted/dark -> outside loose/light
  local dirtTex = noiseImage(128, 128, rnd, 0.86, 1.0, 0.08) -- power of two: WebGL1 cannot repeat NPOT textures
  local inside = vis.dirt_inside or { 0.42, 0.27, 0.17 }
  local outside = vis.dirt_outside or { 0.62, 0.44, 0.29 }
  local bands = 6
  for k = 0, bands - 1 do
    local u0, u1 = k / bands, (k + 1) / bands
    local mesh = bandMesh(tr, L,
      function(i) return tr.w[i] * u0 end, function(i) return tr.w[i] * u1 end,
      function(_, side) return mix(inside, outside, (side == 0 and u0 or u1) ^ 1.3) end, dirtTex)
    love.graphics.draw(mesh)
  end

  -- infield grass with mowing stripes
  local grassTex = noiseImage(64, 64, rnd, 0.88, 1.0, 0.04)
  local g1, g2 = vis.grass or { 0.18, 0.42, 0.18 }, vis.grass_dark or { 0.14, 0.34, 0.15 }
  local cx, cy = 0, 0
  for i = 1, tr.n do cx, cy = cx + tr.x[i], cy + tr.y[i] end
  cx, cy = cx / tr.n, cy / tr.n
  local fan = { { L.ox + cx * L.ppm, L.oy - cy * L.ppm, 0, 0, g1[1], g1[2], g1[3], 1 } }
  for i = 1, tr.n + 1 do
    local k = (i - 1) % tr.n + 1
    local x, y = L.ox + tr.x[k] * L.ppm, L.oy - tr.y[k] * L.ppm
    fan[#fan + 1] = { x, y, x / L.w * 4, y / L.h * 4, g1[1], g1[2], g1[3], 1 }
  end
  fan[1][3], fan[1][4] = fan[1][1] / L.w * 4, fan[1][2] / L.h * 4
  local grassMesh = love.graphics.newMesh(fan, "fan", "static")
  grassMesh:setTexture(grassTex)
  love.graphics.draw(grassMesh)
  -- stripes (clipped to the infield with a stencil)
  love.graphics.stencil(function() love.graphics.draw(grassMesh) end, "replace", 1)
  love.graphics.setStencilTest("equal", 1)
  love.graphics.setColor(g2[1], g2[2], g2[3], 0.55)
  local stripe = math.max(6, math.floor(L.ppm * 3))
  for x = 0, L.w, stripe * 2 do love.graphics.rectangle("fill", x, 0, stripe, L.h) end
  love.graphics.setStencilTest()

  -- inner barrier (edge of the grass strip): low hedge line
  love.graphics.setColor(0.10, 0.25, 0.11)
  love.graphics.setLineWidth(2)
  love.graphics.line(polyline(tr, L, function() return -tr.infield end))
  -- white kerb line
  love.graphics.setLineWidth(1)
  love.graphics.setColor(0.95, 0.95, 0.92)
  love.graphics.line(polyline(tr, L, function() return 0 end))

  -- outer fence: boards alternating colour every ~4 m
  local fence = vis.fence or { 0.92, 0.92, 0.88 }
  local accent = vis.fence_accent or { 0.8, 0.16, 0.14 }
  love.graphics.setLineWidth(2)
  local seg = math.max(1, math.floor(4 / (tr.length / tr.n)))
  for i = 1, tr.n, seg do
    local j = math.min(i + seg, tr.n + 1)
    local pts = {}
    for k = i, j do
      local q = (k - 1) % tr.n + 1
      local d = tr.w[q] + 0.35
      pts[#pts + 1] = L.ox + (tr.x[q] + tr.nx[q] * d) * L.ppm
      pts[#pts + 1] = L.oy - (tr.y[q] + tr.ny[q] * d) * L.ppm
    end
    local c = (math.floor(i / seg) % 3 == 0) and accent or fence
    love.graphics.setColor(c)
    if #pts >= 4 then love.graphics.line(pts) end
  end

  -- start / finish line
  love.graphics.setLineWidth(1)
  local x0, y0 = Track.pointAt(tr, 0, 0)
  local x1, y1 = Track.pointAt(tr, 0, tr.w[1])
  local ax, ay = Layout.toScreen(L, x0, y0)
  local bx, by = Layout.toScreen(L, x1, y1)
  love.graphics.setColor(1, 1, 1, 0.9)
  love.graphics.line(ax, ay, bx, by)
  -- starting gate posts
  love.graphics.setColor(0.15, 0.15, 0.17)
  love.graphics.rectangle("fill", ax - 2, ay - 2, 4, 4)
  love.graphics.rectangle("fill", bx - 2, by - 2, 4, 4)
  love.graphics.setColor(0.9, 0.85, 0.3)
  love.graphics.rectangle("fill", ax - 1, ay - 1, 2, 2)
  love.graphics.rectangle("fill", bx - 1, by - 1, 2, 2)

  love.graphics.pop()
  return canvas
end

return Stadium
