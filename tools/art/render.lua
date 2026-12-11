-- Voxel pre-renderer: paints SDF primitives into a voxel grid, then renders any pose at any
-- heading with an oblique "2.5D" projection, cel-shaded 6-tone ramps, mode-filtered
-- supersampling (crisp, palette-exact pixels) and a 1 px selective outline.
--
-- Oblique projection: ground plane is NOT foreshortened (stadium and sprites share one scale);
-- height z shifts a point up the screen by K * z. Light comes from the upper left.
local Model = require("tools.art.model")
local Palette = require("tools.art.palette")

local floor, sqrt, max, min, cos, sin = math.floor, math.sqrt, math.max, math.min, math.cos, math.sin

local Render = {}

Render.K = 0.34 -- oblique height shear (screen-up per metre of height)
local LX, LY, LZ = -0.36, 0.40, 0.84 -- direction towards the light (screen frame: x right, y up, z up)
do
  local l = sqrt(LX * LX + LY * LY + LZ * LZ)
  LX, LY, LZ = LX / l, LY / l, LZ / l
end
Render.LIGHT = { LX, LY, LZ }
-- half vector for the specular highlight; viewer direction = (0, -K, 1) normalised
local VX, VY, VZ = 0, -Render.K, 1
do
  local l = sqrt(VX * VX + VY * VY + VZ * VZ)
  VX, VY, VZ = VX / l, VY / l, VZ / l
end
local HX, HY, HZ = LX + VX, LY + VY, LZ + VZ
do
  local l = sqrt(HX * HX + HY * HY + HZ * HZ)
  HX, HY, HZ = HX / l, HY / l, HZ / l
end

local GLOSSY = {}
for i, name in ipairs(Model.MATS) do GLOSSY[i] = Palette.MATERIALS[name].glossy or false end

local X0, X1, Y0, Y1, Z0, Z1 = -1.62, 1.62, -1.15, 1.15, 0.0, 1.6

-- Paint the primitives into a grid and extract the shell voxels with normals.
function Render.voxelize(prims, res)
  res = res or 0.02
  local nx = floor((X1 - X0) / res)
  local ny = floor((Y1 - Y0) / res)
  local nz = floor((Z1 - Z0) / res)
  local occ = {}
  local function key(i, j, k) return (k * ny + j) * nx + i + 1 end
  for pi, p in ipairs(prims) do
    local sdf = p.sdf
    local i0 = max(0, floor((p.lo[1] - X0) / res) - 1)
    local i1 = min(nx - 1, floor((p.hi[1] - X0) / res) + 1)
    local j0 = max(0, floor((p.lo[2] - Y0) / res) - 1)
    local j1 = min(ny - 1, floor((p.hi[2] - Y0) / res) + 1)
    local k0 = max(0, floor((p.lo[3] - Z0) / res) - 1)
    local k1 = min(nz - 1, floor((p.hi[3] - Z0) / res) + 1)
    for k = k0, k1 do
      local z = Z0 + (k + 0.5) * res
      for j = j0, j1 do
        local y = Y0 + (j + 0.5) * res
        for i = i0, i1 do
          local x = X0 + (i + 0.5) * res
          if sdf(x, y, z) < 0 then occ[key(i, j, k)] = pi end
        end
      end
    end
  end
  local keys = {}
  for kk in pairs(occ) do keys[#keys + 1] = kk end
  table.sort(keys)
  local vox = { n = 0, x = {}, y = {}, z = {}, nx = {}, ny = {}, nz = {}, mat = {} }
  local eps = res * 0.8
  local n = 0
  for _, kk in ipairs(keys) do
    local idx = kk - 1
    local i = idx % nx
    local rest = (idx - i) / nx
    local j = rest % ny
    local k = (rest - j) / ny
    local surface = (i == 0 or j == 0 or k == 0 or i == nx - 1 or j == ny - 1 or k == nz - 1)
        or not (occ[key(i - 1, j, k)] and occ[key(i + 1, j, k)] and occ[key(i, j - 1, k)]
          and occ[key(i, j + 1, k)] and occ[key(i, j, k - 1)] and occ[key(i, j, k + 1)])
    if surface then
      local p = prims[occ[kk]]
      local x, y, z = X0 + (i + 0.5) * res, Y0 + (j + 0.5) * res, Z0 + (k + 0.5) * res
      local sdf = p.sdf
      local gx = sdf(x + eps, y, z) - sdf(x - eps, y, z)
      local gy = sdf(x, y + eps, z) - sdf(x, y - eps, z)
      local gz = sdf(x, y, z + eps) - sdf(x, y, z - eps)
      local gl = sqrt(gx * gx + gy * gy + gz * gz)
      if gl < 1e-9 then gx, gy, gz, gl = 0, 0, 1, 1 end
      n = n + 1
      vox.x[n], vox.y[n], vox.z[n] = x, y, z
      vox.nx[n], vox.ny[n], vox.nz[n] = gx / gl, gy / gl, gz / gl
      vox.mat[n] = p.mat
    end
  end
  vox.n = n
  vox.res = res
  return vox
end

-- Tone thresholds of the diffuse term.
local function toneOf(d)
  if d < -0.10 then return 1 elseif d < 0.20 then return 2 elseif d < 0.50 then return 3
  elseif d < 0.88 then return 4 else return 5 end
end

-- Render one sprite. opts: lean, heading, S (px/m), ss, cell, vox, layer ("body")
-- Returns { cell, codes = {code per final pixel (mat*8+tone) or 0}, } and a shadow mask.
local depth, code, sdepth = {}, {}, {}

function Render.sprite(vox, opts)
  local S, ss, cell = opts.S, opts.ss or 4, opts.cell
  local B = cell * ss
  local lean, heading = opts.lean or 0, opts.heading or 0
  local cl, sl = cos(lean), sin(lean)
  local ch, sh = cos(heading), sin(heading)
  local pitch = opts.pitch or 0
  local cpt, spt = cos(pitch), sin(pitch)
  local PX = opts.pivotX or -0.62 -- pitch pivot: the rear contact patch
  local offx, offy, offz = opts.ox or 0, opts.oy or 0, opts.oz or 0
  local K = Render.K
  local half = B / 2
  local sc = S * ss
  local n = B * B
  for i = 1, n do depth[i] = -1e9; code[i] = 0 end
  local shadowCell = opts.shadowCell or cell
  local SB = shadowCell * ss
  local shalf = SB / 2
  local wantShadow = opts.shadow
  if wantShadow then for i = 1, SB * SB do sdepth[i] = 0 end end
  local sdx, sdy = -LX / LZ, -LY / LZ -- ground displacement of the shadow per metre of height

  local vx, vy, vz, vnx, vny, vnz, vm = vox.x, vox.y, vox.z, vox.nx, vox.ny, vox.nz, vox.mat
  for i = 1, vox.n do
    local x, y, z = vx[i], vy[i], vz[i]
    local nx_, ny_, nz_ = vnx[i], vny[i], vnz[i]
    -- pitch about the y axis through the rear contact patch (positive raises the front)
    if pitch ~= 0 then
      local dx = x - PX
      x = PX + dx * cpt - z * spt
      z = dx * spt + z * cpt
      local nxp = nx_ * cpt - nz_ * spt
      nz_ = nx_ * spt + nz_ * cpt
      nx_ = nxp
    end
    -- lean about the x axis (positive = top of the bike moves to the rider's left)
    local y1 = y * cl + z * sl + offy
    local z1 = -y * sl + z * cl + offz
    local ny1 = ny_ * cl + nz_ * sl
    local nz1 = -ny_ * sl + nz_ * cl
    x = x + offx
    -- heading about z
    local x2 = x * ch - y1 * sh
    local y2 = x * sh + y1 * ch
    local nx2 = nx_ * ch - ny1 * sh
    local ny2 = nx_ * sh + ny1 * ch
    local d = nx2 * LX + ny2 * LY + nz1 * LZ
    local tone = toneOf(d)
    if z1 < 0.16 and tone > 1 then tone = tone - 1 end
    local m = vm[i]
    if GLOSSY[m] then
      local sp = nx2 * HX + ny2 * HY + nz1 * HZ
      if sp > 0.975 then tone = 6 end
    end
    local px = floor(half + x2 * sc - 0.5)
    local py = floor(half - (y2 + K * z1) * sc - 0.5)
    local c = m * 8 + tone
    if px >= 0 and py >= 0 and px < B - 1 and py < B - 1 then
      local o = py * B + px + 1
      if z1 > depth[o] then depth[o] = z1; code[o] = c end
      o = o + 1
      if z1 > depth[o] then depth[o] = z1; code[o] = c end
      o = o + B
      if z1 > depth[o] then depth[o] = z1; code[o] = c end
      o = o - 1
      if z1 > depth[o] then depth[o] = z1; code[o] = c end
    end
    if wantShadow then
      local gx, gy = x2 + z1 * sdx, y2 + z1 * sdy
      local spx = floor(shalf + gx * sc - 0.5)
      local spy = floor(shalf - gy * sc - 0.5)
      if spx >= 0 and spy >= 0 and spx < SB - 1 and spy < SB - 1 then
        local lvl = (z1 < 0.14) and 2 or 1
        local o = spy * SB + spx + 1
        if lvl > sdepth[o] then sdepth[o] = lvl end
        o = o + 1
        if lvl > sdepth[o] then sdepth[o] = lvl end
        o = o + SB
        if lvl > sdepth[o] then sdepth[o] = lvl end
        o = o - 1
        if lvl > sdepth[o] then sdepth[o] = lvl end
      end
    end
  end

  -- mode filter down to the final resolution
  local out, outDepth = {}, {}
  local cnt, dep = {}, {}
  local need = ss * ss * (opts.coverage or 0.34)
  for oy = 0, cell - 1 do
    for ox = 0, cell - 1 do
      local covered, best, bestn = 0, 0, 0
      local touched = {}
      for dy = 0, ss - 1 do
        local o = (oy * ss + dy) * B + ox * ss + 1
        for dx = 0, ss - 1 do
          local c = code[o + dx]
          if c ~= 0 then
            covered = covered + 1
            local v = (cnt[c] or 0) + 1
            if v == 1 then touched[#touched + 1] = c; dep[c] = depth[o + dx] elseif depth[o + dx] > dep[c] then dep[c] = depth[o + dx] end
            cnt[c] = v
            if v > bestn or (v == bestn and c % 8 > best % 8) then best, bestn = c, v end
          end
        end
      end
      for t = 1, #touched do cnt[touched[t]] = nil end
      out[oy * cell + ox + 1] = (covered >= need) and best or 0
      outDepth[oy * cell + ox + 1] = (covered >= need) and dep[best] or -1e9
    end
  end

  local shadow
  if wantShadow then
    shadow = {}
    local sneed = ss * ss * 0.4
    for oy = 0, shadowCell - 1 do
      for ox = 0, shadowCell - 1 do
        local c1, c2 = 0, 0
        for dy = 0, ss - 1 do
          local o = (oy * ss + dy) * SB + ox * ss + 1
          for dx = 0, ss - 1 do
            local l = sdepth[o + dx]
            if l >= 1 then c1 = c1 + 1 end
            if l >= 2 then c2 = c2 + 1 end
          end
        end
        local v = 0
        if c2 >= ss * ss * 0.5 then v = 2 elseif c1 >= sneed then v = 1 end
        shadow[oy * shadowCell + ox + 1] = v
      end
    end
  end
  return out, shadow, outDepth
end

-- Resolve material/tone codes into RGBA bytes for a team, adding the 1 px outline.
-- Returns rgba (flat, cell*cell*4) and the tight bounding box (x0, y0, x1, y1) or nil.
-- Denoise: a pixel whose tone differs from the (agreeing) majority of its same-material neighbours
-- is a dither artefact of the mode filter, not a detail; specular glints (tone 6) are kept.
function Render.clean(codes, cell)
  local out = {}
  for i = 1, cell * cell do out[i] = codes[i] end
  for y = 1, cell - 2 do
    for x = 1, cell - 2 do
      local i = y * cell + x + 1
      local c = codes[i]
      if c ~= 0 and c % 8 ~= 6 then
        local m, t = floor(c / 8), c % 8
        local n1, n2, n3, n4 = codes[i - 1], codes[i + 1], codes[i - cell], codes[i + cell]
        local same, tone, agree = 0, nil, 0
        for _, n in ipairs({ n1, n2, n3, n4 }) do
          if n ~= 0 and floor(n / 8) == m then
            same = same + 1
            local nt = n % 8
            if tone == nil then tone, agree = nt, 1 elseif nt == tone then agree = agree + 1 end
          end
        end
        if same >= 3 and agree >= 3 and tone ~= t and tone ~= 6 then out[i] = m * 8 + tone end
      end
    end
  end
  return out
end

local GROUPOF = {}
for i, name in ipairs(Model.MATS) do GROUPOF[i] = Palette.GROUP[name] or "bike" end

function Render.colourize(codes, cell, team, depths)
  local rgba = {}
  for i = 1, cell * cell * 4 do rgba[i] = 0 end
  local function put(x, y, r, g, b, a)
    local o = (y * cell + x) * 4
    rgba[o + 1], rgba[o + 2], rgba[o + 3], rgba[o + 4] = r, g, b, a
  end
  local matNames = Model.MATS
  local x0, y0, x1, y1 = cell, cell, -1, -1
  for y = 0, cell - 1 do
    for x = 0, cell - 1 do
      local c = codes[y * cell + x + 1]
      if c ~= 0 then
        local m, tone = floor(c / 8), c % 8
        local col = Palette.colour(matNames[m], team, tone)
        put(x, y, col[1], col[2], col[3], 255)
      end
    end
  end
  -- selective outline: where a different group lies in front, the rear pixel gets a dark edge
  if depths then
    local DARK = 0.42
    local mark = {}
    for y = 0, cell - 1 do
      for x = 0, cell - 1 do
        local i = y * cell + x + 1
        local c = codes[i]
        if c ~= 0 then
          local g, d = GROUPOF[floor(c / 8)], depths[i]
          for _, dd in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
            local nx_, ny_ = x + dd[1], y + dd[2]
            if nx_ >= 0 and ny_ >= 0 and nx_ < cell and ny_ < cell then
              local j = ny_ * cell + nx_ + 1
              local cj = codes[j]
              if cj ~= 0 and GROUPOF[floor(cj / 8)] ~= g and depths[j] > d + 0.07 then mark[i] = true end
            end
          end
        end
      end
    end
    for i in pairs(mark) do
      local o = (i - 1) * 4
      rgba[o + 1], rgba[o + 2], rgba[o + 3] = floor(rgba[o + 1] * DARK), floor(rgba[o + 2] * DARK), floor(rgba[o + 3] * DARK + 3)
    end
  end
  -- outline: transparent pixels touching an opaque one take a dark version of that colour
  local snapshot = {}
  for i = 1, #rgba do snapshot[i] = rgba[i] end
  for y = 0, cell - 1 do
    for x = 0, cell - 1 do
      local o = (y * cell + x) * 4
      if snapshot[o + 4] == 0 then
        local br, bg, bb, found = 0, 0, 0, false
        for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
          local nx_, ny_ = x + d[1], y + d[2]
          if nx_ >= 0 and ny_ >= 0 and nx_ < cell and ny_ < cell then
            local p = (ny_ * cell + nx_) * 4
            if snapshot[p + 4] == 255 then
              local lum = snapshot[p + 1] + snapshot[p + 2] + snapshot[p + 3]
              if not found or lum < br + bg + bb then br, bg, bb = snapshot[p + 1], snapshot[p + 2], snapshot[p + 3] end
              found = true
            end
          end
        end
        if found then put(x, y, floor(br * 0.28 + 6), floor(bg * 0.28 + 5), floor(bb * 0.30 + 12), 255) end
      end
    end
  end
  for y = 0, cell - 1 do
    for x = 0, cell - 1 do
      if rgba[(y * cell + x) * 4 + 4] ~= 0 then
        if x < x0 then x0 = x end
        if y < y0 then y0 = y end
        if x > x1 then x1 = x end
        if y > y1 then y1 = y end
      end
    end
  end
  if x1 < 0 then return rgba, nil end
  return rgba, { x0, y0, x1, y1 }
end

return Render
