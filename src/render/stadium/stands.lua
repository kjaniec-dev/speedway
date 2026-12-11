-- Grandstands and advertising boards. Two different buildings: a covered main stand (two tiers,
-- glazed boxes, roof with fascia banner, press box and speakers) above the track and an open
-- standing terrace (crush barriers, one covered corner, a footbridge, the riders' tunnel gate) below.
-- Spectators are static in the base canvas; the active ones also get animated frames (Anim).
local Gfx = require("src.render.stadium.gfx")
local Crowd = require("src.render.stadium.crowd")
local PixelFont = require("src.render.pixelfont")

local Stands = {}

local floor, max, min, abs = math.floor, math.max, math.min, math.abs
local setc, rect, shade, mix = Gfx.setc, Gfx.rect, Gfx.shade, Gfx.mix

local function hexList(list, fn)
  local out = {}
  for i, s in ipairs(list) do out[i] = fn(s) end
  return out
end

-- Depth-space helpers for one band: d = 0 at the front (track side), growing away from the track.
local function mapper(band, top)
  local function Y(d) return top and (band.frontY - d) or (band.frontY + d) end
  local function drect(x, d0, w, d1)
    local ya, yb = Y(d0), Y(d1)
    rect(x, min(ya, yb), w, abs(yb - ya))
  end
  return Y, drect
end

-- Advertising boards ------------------------------------------------------------------------------

local function drawBoard(C, x, y, w, h, s, big)
  local bg, fg = s.bgRGB, s.fgRGB
  setc(bg)
  rect(x, y, w, h)
  if s.style == "stripe" then
    setc(fg, 0.9)
    rect(x, y, w, 1)
    rect(x, y + h - 2, w, 1)
  elseif s.style == "split" then
    setc(shade(fg, 1.0), 1)
    rect(x, y + floor(h / 2) + 1, w, h - floor(h / 2) - 1)
    setc(bg)
    rect(x, y + floor(h / 2) + 1, w, 0)
  end
  setc(shade(bg, 1.3))
  rect(x, y, w, 1)
  setc(shade(bg, 0.55))
  rect(x, y + h - 1, w, 1)
  setc(C.P.fence_shadow, 0.9)
  rect(x + w - 1, y, 1, h)
  local tw = PixelFont.width(s.text)
  if w >= tw + 8 then
    local colour = fg
    if s.style == "split" then colour = bg end
    -- the top half of a split board carries the text on the light half
    local ty = y + floor((h - 7) / 2) + 0
    if s.style == "split" then
      PixelFont.print(s.text, x + floor((w - tw) / 2), y + 1, shade(fg, 0.55), 1, false)
    else
      PixelFont.print(s.text, x + floor((w - tw) / 2), ty, colour, 1, false)
    end
  elseif w >= 12 then
    setc(fg)
    rect(x + floor(w / 2) - 2, y + 2, 4, h - 4)
  end
  if C.night then C.emit(x, y, w - 1, h, bg[1] * 0.30, bg[2] * 0.30, bg[3] * 0.30, 1) end
  if big then
    -- tiny mount posts under the board
    setc(C.P.fence_shadow, 0.55)
    for px = x + 3, x + w - 4, 14 do rect(px, y + h, 1, 1) end
  end
end

Stands.drawBoard = drawBoard

function Stands.drawBoards(C, band, top)
  local P = C.P
  local x, x1 = band.boards.x0, band.boards.x1
  local y = band.boardY
  local h = band.boardH
  local list = C.sponsorsRGB
  -- a shuffled but deterministic sequence; neighbours never repeat
  local order = {}
  for i = 1, #list do order[i] = i end
  for i = #order, 2, -1 do
    local j = C.rnd:random(1, i)
    order[i], order[j] = order[j], order[i]
  end
  local k = 0
  local last
  -- the riders' gate in the boards (in front of the tunnel mouth of the terrace)
  local gate = (not top) and C.tunnel and { C.tunnel.x - 2, C.tunnel.x + C.tunnel.w + 2 } or nil
  while x < x1 do
    if gate and x >= gate[1] - 4 and x < gate[2] then
      -- steel double gate with hazard stripes, leaves half open
      local gw = gate[2] - gate[1]
      setc(P.steel_dark)
      rect(gate[1], y, gw, h)
      for gx = gate[1], gate[2] - 3, 6 do
        setc(P.hi_vis)
        rect(gx, y, 3, h)
        setc(P.fence_shadow)
        rect(gx + 3, y, 3, h)
      end
      setc(P.steel)
      rect(gate[1] + floor(gw / 2), y, 1, h)
      setc(P.hi_vis)
      rect(gate[1] - 1, y - 1, 2, h + 2)
      rect(gate[2] - 1, y - 1, 2, h + 2)
      if C.night then C.emit(gate[1], y, gw, 1, 1, 0.9, 0.5, 0.8) end
      x = gate[2]
    end
    k = k % #order + 1
    local s = list[order[k]]
    if s == last then
      k = k % #order + 1
      s = list[order[k]]
    end
    last = s
    local tw = PixelFont.width(s.text)
    local w = tw + 8 + C.rnd:random(0, C.big and 14 or 8)
    if x1 - x < w + 20 then w = x1 - x end
    drawBoard(C, x, y, w, h, s, C.big)
    x = x + w
  end
  -- shadow of the boards on the ground in front of them, plus the cable run and its crossings
  setc(P.fence_shadow, 0.35)
  rect(band.boards.x0, top and y + h or y - 1, x1 - band.boards.x0, 1)
  setc(P.cable, 0.9)
  local cy = top and band.frontY - 1 or band.frontY - 1
  local _ = cy
end

-- People ---------------------------------------------------------------------------------------------

-- Draw the still crowd; returns finalize(occluders) which registers the animated chunks once the
-- structures that cover parts of the stand (roofs, boxes, bridge, banners) are known: a person under
-- one of them must not be animated on top of it.
local function placeCrowd(C, people, x0, x1, yTop, yBot, rate0, waveRest)
  for _, p in ipairs(people.still) do
    Crowd.person(p, p.x, p.y, 0)
  end
  return function(occ)
    local chunk = C.big and 120 or 96
    local nChunks = max(1, floor((x1 - x0) / chunk))
    local cw = floor((x1 - x0) / nChunks)
    for ci = 0, nChunks - 1 do
      local cx0 = x0 + ci * cw
      local list = {}
      for _, p in ipairs(people.active) do
        if p.x >= cx0 and p.x < cx0 + cw then
          local hidden = false
          for _, o in ipairs(occ) do
            if p.x + 7 >= o[1] and p.x - 2 <= o[3] and p.y + 4 >= o[2] and p.y - 5 <= o[4] then hidden = true; break end
          end
          if not hidden then list[#list + 1] = p end
        end
      end
      -- the wave: a band of raised arms (and a jump behind it) sweeping along the stand, then a rest
      local waveList = {}
      for _, p in ipairs(people.still) do
        if p.x >= cx0 and p.x < cx0 + cw then
          local hidden = false
          for _, o in ipairs(occ) do
            if p.x + 7 >= o[1] and p.x - 2 <= o[3] and p.y + 4 >= o[2] and p.y - 5 <= o[4] then hidden = true; break end
          end
          if not hidden then waveList[#waveList + 1] = p end
        end
      end
      if #waveList > 0 then
        local F = Crowd.FRAMES
        local cycle = nChunks * F + waveRest
        C.anim:add(cx0, yTop - 5, cw, yBot - yTop + 7, 7.0, cycle - ci * F, function(k)
          local band0 = cx0 + (k - 1) * cw / F
          local band1 = cx0 + k * cw / F
          local prev0 = cx0 + (k - 2) * cw / F
          for _, p in ipairs(waveList) do
            if p.x >= band0 and p.x < band1 then Crowd.person(p, p.x, p.y, 1)
            elseif p.x >= prev0 and p.x < band0 then Crowd.person(p, p.x, p.y, 2) end
          end
        end, "base", cycle - F)
      end
      if #list > 0 then
        local rate = rate0 + (ci % 4) * 0.45
        C.anim:add(cx0, yTop - 5, cw, yBot - yTop + 7, rate, C.rnd:random(0, 5), function(k)
          for _, p in ipairs(list) do
            Crowd.person(p, p.x, p.y, Crowd.poseOf(p, k))
          end
        end)
      end
    end
  end
end

-- occluder rectangle from a depth range
local function occRect(occ, Y, x, w, d0, d1)
  local ya, yb = Y(d0), Y(d1)
  occ[#occ + 1] = { x, min(ya, yb), x + w, max(ya, yb) }
end

local function bunting(x0, x1, y, colors)
  -- sagging string of pennants between posts
  local i = 0
  local sag = 2
  for x = x0, x1, 3 do
    local t = ((x - x0) % 36) / 36
    local dy = floor(sag * (1 - (2 * t - 1) ^ 2) + 0.5)
    setc({ 0.2, 0.2, 0.25 }, 0.8)
    rect(x, y + dy, 1, 1)
    local c = colors[i % #colors + 1]
    setc(c)
    rect(x, y + dy + 1, 2, 2)
    i = i + 1
  end
end

-- Main stand (above the track) --------------------------------------------------------------------------

local function drawMainStand(C, band)
  local P, spec = C.P, C.spec
  local cfg = spec.stands.top
  local seg = band.stand
  local x0, x1 = seg.x0, seg.x1
  local Y, drect = mapper(band, true)
  local depth = band.depth
  local big = C.big
  local rowH = big and 5 or 4
  local roofD = max(7, floor(depth * cfg.roofDepth))
  local seatD = depth - roofD
  local rail = 2
  local walk = big and 5 or 3
  local nRows = max(2, floor((seatD - rail - walk) / rowH))
  local nLow = max(1, math.ceil(nRows * 0.6))
  local nUp = nRows - nLow
  local seats = cfg.seatsRGB

  -- structure
  setc(P.concrete_dark)
  drect(x0, 0, x1 - x0, depth)
  -- aisles: positions across the stand
  local aisles = {}
  local nA = floor((x1 - x0) / 78)
  for i = 1, nA do aisles[#aisles + 1] = x0 + floor((i - 0.5) * (x1 - x0) / nA) end

  local rowsList = {}
  local d = rail
  local function tier(n, dStart)
    for r = 0, n - 1 do
      local d0 = dStart + r * rowH
      local depth01 = d0 / seatD
      setc(shade(P.concrete, 1.0 - 0.09 * depth01))
      drect(x0, d0, x1 - x0, d0 + rowH)
      -- plastic seats show between the people: two colours in broad bands
      for sx = x0, x1 - 4, 8 do
        local c = ((floor((sx - x0) / 40) + r) % 2 == 0) and seats[1] or seats[2]
        setc(c, 0.55)
        drect(sx + 2, d0 + 1, 4, d0 + 2)
      end
      setc(P.concrete_light)
      drect(x0, d0 + rowH - 1, x1 - x0, d0 + rowH)
      setc(P.concrete_dark)
      drect(x0, d0, x1 - x0, d0 + 1)
      local ya, yb = Y(d0), Y(d0 + rowH)
      rowsList[#rowsList + 1] = { y = min(ya, yb) + 1, x0 = x0, x1 = x1, depth01 = depth01 }
    end
  end
  tier(nLow, d)
  d = d + nLow * rowH
  -- concourse level between the tiers: rail, vomitory doors, glazed boxes in the middle
  local walkD0 = d
  setc(shade(P.concrete, 0.82))
  drect(x0, walkD0, x1 - x0, walkD0 + walk)
  setc(P.steel_dark)
  drect(x0, walkD0, x1 - x0, walkD0 + 1)
  setc(P.steel)
  drect(x0, walkD0 + 1, x1 - x0, walkD0 + 2)
  for sx = x0 + 6, x1 - 4, 12 do
    setc(P.steel_dark)
    drect(sx, walkD0 + 1, 1, walkD0 + 2)
  end
  d = d + walk
  tier(nUp, d)
  d = d + nUp * rowH

  -- people (before the boxes so the glass covers them)
  local people = Crowd.generate(C.rnd, spec, rowsList, aisles, { x0 = x0, x1 = x1, clubs = 3, active = 0.3, pitch = 4 })
  local yTop = Y(seatD)
  local finalize = placeCrowd(C, people, x0, x1, yTop, Y(0), 6.0, 42)
  local occ = {}

  -- glazed executive boxes in the middle of the stand
  local bx0 = x0 + floor((x1 - x0) * cfg.boxes[1])
  local bx1 = x0 + floor((x1 - x0) * cfg.boxes[2])
  local boxD0 = walkD0
  local boxD1 = max(walkD0 + walk, d)
  occRect(occ, Y, bx0, bx1 - bx0, boxD0, boxD1)
  occRect(occ, Y, x0, x1 - x0, seatD - 12, depth)
  setc(P.concrete_dark)
  drect(bx0, boxD0, bx1 - bx0, boxD1)
  setc(P.steel_dark)
  drect(bx0, boxD0, bx1 - bx0, boxD0 + 1)
  local bw = big and 14 or 11
  local nb = floor((bx1 - bx0) / bw)
  local bwF = floor((bx1 - bx0) / nb)
  for i = 0, nb - 1 do
    local wx = bx0 + i * bwF
    setc(P.glass)
    drect(wx + 1, boxD0 + 1, bwF - 2, boxD1 - 1)
    setc(P.glass_sky, 0.35)
    drect(wx + 1, boxD0 + 1, bwF - 2, boxD0 + 2)
    -- little silhouettes behind the glass
    local ys = Y(boxD1 - 3)
    setc({ 0.07, 0.09, 0.14 })
    rect(wx + 3, ys, 2, 2)
    if i % 2 == 0 then rect(wx + 7, ys, 2, 2) end
    setc(P.steel_dark)
    drect(wx, boxD0, 1, boxD1)
    if C.night then
      local ya, yb = Y(boxD0 + 1), Y(boxD1 - 1)
      C.emit(wx + 1, min(ya, yb), bwF - 2, abs(yb - ya), 1.0, 0.78, 0.4, 0.5)
    end
  end
  setc(P.steel_dark)
  drect(bx1 - 1, boxD0, 1, boxD1)

  -- front barrier and catwalk
  setc(P.concrete_light)
  drect(x0, 0, x1 - x0, 1)
  setc(P.hi_vis)
  for x = x0, x1 - 4, 8 do drect(x, 1, 4, 2) end
  setc(P.concrete_dark)
  for x = x0 + 4, x1 - 4, 8 do drect(x, 1, 4, 2) end

  -- aisle stairs with handrails, and vomitory doors
  for _, ax in ipairs(aisles) do
    setc(P.concrete_light)
    drect(ax - 2, rail, 5, seatD)
    setc(P.concrete_dark, 0.7)
    for dd = rail, seatD, 2 do drect(ax - 2, dd, 5, dd + 1) end
    setc(P.roof_edge, 0.85)
    drect(ax - 2, rail, 1, seatD)
    drect(ax + 2, rail, 1, seatD)
  end

  -- roof: shadow forward, supports, canopy with panels and the lit fascia band
  local lipD = seatD
  setc(P.sky_shadow, 0.40)
  drect(x0, lipD - 7, x1 - x0, lipD)
  setc(P.sky_shadow, 0.22)
  drect(x0, lipD - 12, x1 - x0, lipD - 7)
  setc(P.roof)
  drect(x0, lipD, x1 - x0, depth)
  for x = x0 + 10, x1 - 4, 20 do
    setc(P.roof_dark)
    drect(x, lipD + 1, 1, depth)
    setc(shade(P.roof, 1.06))
    drect(x + 1, lipD + 1, 1, depth)
  end
  -- sky lights
  for x = x0 + 14, x1 - 20, 52 do
    setc(P.glass_sky, 0.55)
    drect(x, lipD + 5 + (big and 3 or 1), 14, depth - 3)
    setc(P.roof_edge, 0.6)
    drect(x, lipD + 5 + (big and 3 or 1), 14, lipD + 6 + (big and 3 or 1))
  end
  setc(P.roof_edge)
  drect(x0, lipD, x1 - x0, lipD + 1)
  setc(P.roof_dark)
  drect(x0, lipD + 1, x1 - x0, lipD + 2)
  local fasD = big and 6 or 4
  setc({ 0.10, 0.15, 0.30 })
  drect(x0, lipD + 2, x1 - x0, lipD + 2 + fasD)
  setc({ 0.9, 0.2, 0.16 })
  drect(x0, lipD + 2 + fasD - 1, x1 - x0, lipD + 2 + fasD)
  for k = 0, 3 do
    setc(P.roof_dark, 0.10 + 0.05 * k)
    drect(x0, depth - 4 + k, x1 - x0, depth - 3 + k)
  end
  -- struts at the lip
  setc(P.steel_dark)
  for x = x0 + 10, x1 - 4, 20 do drect(x - 1, lipD - 3, 3, lipD) end
  -- end walls
  setc(P.concrete_dark)
  drect(x0 - 2, 0, 2, depth)
  drect(x1, 0, 2, depth)

  -- lettering on the fascia: SPEEDWAY '96 on the left of the press box, sponsors on the right
  if big then
    local fy = min(Y(lipD + 2), Y(lipD + 2 + fasD)) - 0
    local gold = C.P.logoGold
    local text = cfg.banner or "SPEEDWAY"
    PixelFont.print(text, x0 + 20, fy + 0, gold, 1, false)
    PixelFont.print("RACE DAY", x1 - 20 - PixelFont.width("RACE DAY"), fy + 0, { 0.9, 0.92, 1 }, 1, false)
  end
  if C.night then
    -- fascia and roof edge strip lights
    local ya = min(Y(lipD + 2), Y(lipD + 2 + fasD))
    C.emit(x0, ya, x1 - x0, 1, 1.0, 0.95, 0.75, 0.9)
    for x = x0 + 4, x1 - 8, 22 do
      C.emit(x, min(Y(lipD - 4), Y(lipD - 2)), 8, 2, 1.0, 0.95, 0.8, 0.8)
    end
  end

  -- press / commentary box on the roof, speakers, antenna and a camera deck
  do
    local pw = cfg.press.w
    local px = x0 + floor((x1 - x0) * cfg.press.at) - floor(pw / 2)
    local roofTop = min(Y(lipD + 3), Y(depth - 2))
    local ph = big and 14 or 10
    local py = roofTop + (big and 4 or 3)
    -- shadow on the roof
    setc(P.sky_shadow, 0.3)
    rect(px + 3, py + ph - 1, pw, 3)
    -- cabin
    setc(P.steel_dark)
    rect(px, py, pw, ph)
    setc({ 0.88, 0.9, 0.95 })
    rect(px, py, pw, 2)
    setc(P.glass)
    rect(px + 2, py + 3, pw - 4, ph - 5)
    setc(P.glass_sky, 0.4)
    rect(px + 2, py + 3, pw - 4, 1)
    for wx = px + 8, px + pw - 10, 12 do
      setc(P.steel_dark)
      rect(wx, py + 3, 1, ph - 5)
    end
    -- commentators with headsets at the desk
    for hx = px + 6, px + pw - 10, 12 do
      setc({ 0.08, 0.1, 0.16 })
      rect(hx, py + ph - 5, 3, 3)
      setc({ 0.9, 0.7, 0.5 })
      rect(hx, py + ph - 6, 3, 2)
      setc({ 0.9, 0.2, 0.2 })
      rect(hx - 1, py + ph - 6, 1, 2)
    end
    setc({ 0.88, 0.9, 0.95 })
    rect(px, py + ph - 2, pw, 2)
    if big then
      PixelFont.print("PRESS", px + floor((pw - 29) / 2), py - 7, { 1, 1, 1 }, 1, true)
    end
    if C.night then C.emit(px + 2, py + 3, pw - 4, ph - 5, 0.9, 0.75, 0.4, 0.7) end
    -- loudspeaker horns on both ends and an antenna mast with a blinking beacon
    for _, sx in ipairs({ px - 5, px + pw + 2 }) do
      setc(P.steel_dark)
      rect(sx + 1, py - 4, 1, ph + 4)
      setc({ 0.12, 0.13, 0.17 })
      rect(sx - 1, py - 6, 5, 4)
      setc({ 0.45, 0.48, 0.55 })
      rect(sx, py - 5, 3, 2)
    end
    setc(P.steel)
    rect(px + pw - 12, py - 10, 1, 10)
    rect(px + pw - 15, py - 8, 7, 1)
    -- tv camera platform (left)
    setc(P.steel_dark)
    rect(px + 10, py - 3, 12, 3)
    setc({ 0.15, 0.16, 0.2 })
    rect(px + 14, py - 6, 5, 4)
    setc({ 0.7, 0.8, 0.95 })
    rect(px + 19, py - 5, 2, 2)
    -- blinking beacon (animated)
    local bxp, byp = px + pw - 12, py - 11
    C.anim:add(bxp - 2, byp - 2, 5, 5, 1.5, 0, function(k)
      if k % 2 == 1 then
        setc({ 1, 0.15, 0.1 })
        rect(bxp, byp, 1, 1)
        setc({ 1, 0.3, 0.2 }, 0.45)
        rect(bxp - 1, byp, 3, 1)
        rect(bxp, byp - 1, 1, 3)
      else
        setc({ 0.5, 0.1, 0.1 })
        rect(bxp, byp, 1, 1)
      end
    end)
    C.anim:add(bxp - 2, byp - 2, 5, 5, 1.5, 0, function(k)
      if k % 2 == 1 then
        setc({ 1, 0.2, 0.1 }, 0.9)
        rect(bxp - 1, byp - 1, 3, 3)
      end
    end, "glow")
    C.press = { x = px, y = py, w = pw, h = ph }
  end

  -- bunting along the roof lip
  if big then bunting(x0 + 6, x1 - 6, Y(lipD - 1) + 1, C.buntColors) end
  finalize(occ)
end

-- Terrace (below the track) ---------------------------------------------------------------------------------

local function drawTerrace(C, band)
  local P, spec = C.P, C.spec
  local cfg = spec.stands.bottom
  local seg = band.stand
  local x0, x1 = seg.x0, seg.x1
  local Y, drect = mapper(band, false)
  local depth = band.depth
  local big = C.big
  local rowH = big and 4 or 3
  local rail = 2
  local backBank = big and 9 or 6 -- grassy bank with trees behind the steps
  local seatD = depth - backBank

  setc(P.concrete_dark)
  drect(x0, 0, x1 - x0, depth)
  -- earth bank and trees at the back
  local bankY0 = min(Y(seatD), Y(depth))
  setc(shade(P.grass[2], 0.8))
  rect(x0 - 2, bankY0, x1 - x0 + 4, backBank + 1)
  local aisles = {}
  local nA = floor((x1 - x0) / 96)
  for i = 1, nA do aisles[#aisles + 1] = x0 + floor((i - 0.5) * (x1 - x0) / nA) end
  -- steps
  local nRows = max(2, floor((seatD - rail) / rowH))
  local rowsList = {}
  for r = 0, nRows - 1 do
    local d0 = rail + r * rowH
    local depth01 = d0 / seatD
    setc(shade(P.concrete, 1.02 - 0.12 * depth01))
    drect(x0, d0, x1 - x0, d0 + rowH)
    setc(P.concrete_light, 0.7)
    drect(x0, d0, x1 - x0, d0 + 1)
    setc(P.concrete_dark, 0.8)
    drect(x0, d0 + rowH - 1, x1 - x0, d0 + rowH)
    local ya, yb = Y(d0), Y(d0 + rowH)
    rowsList[#rowsList + 1] = { y = min(ya, yb) + (big and 0 or 0), x0 = x0, x1 = x1, depth01 = depth01 }
  end
  local people = Crowd.generate(C.rnd, spec, rowsList, aisles,
    { x0 = x0, x1 = x1, clubs = 4, active = 0.3, pitch = 3 })
  local yTop = Y(seatD)
  -- the terrace people are drawn in a denser pitch; each row paints its own
  local finalize = placeCrowd(C, people, x0, x1, min(yTop, Y(0)), max(yTop, Y(0)), 7.0, 30)
  local occ = {}

  -- crush barriers every third row, painted pen dividers
  for r = 2, nRows - 1, 3 do
    local d0 = rail + r * rowH
    setc(P.kerb_b)
    drect(x0, d0, x1 - x0, d0 + 1)
    for x = x0, x1 - 6, 12 do
      setc(P.kerb_a)
      drect(x, d0, 6, d0 + 1)
    end
  end
  for i = 0, floor((x1 - x0) / 84) do
    local ax = x0 + i * 84
    setc(P.steel_dark)
    drect(ax, rail, 1, seatD)
    setc(P.steel, 0.8)
    drect(ax + 1, rail, 1, seatD)
  end
  -- stairs
  for _, ax in ipairs(aisles) do
    setc(P.concrete_light)
    drect(ax - 3, rail, 6, seatD)
    setc(P.concrete_dark, 0.7)
    for dd = rail, seatD, 2 do drect(ax - 3, dd, 6, dd + 1) end
    setc(P.roof_edge, 0.85)
    drect(ax - 3, rail, 1, seatD)
    drect(ax + 2, rail, 1, seatD)
  end

  -- trees on the bank behind the steps
  for tx = x0 + 6, x1 - 4, 15 + 0 do
    local ty = Y(seatD + (big and 4 or 3)) + C.rnd:random(-1, 1)
    local r = (big and 4 or 3) + C.rnd:random(0, 1)
    setc(P.tree_c, 0.9)
    Gfx.disc(tx + 2, ty + 2, r, P.tree_c)
    Gfx.disc(tx, ty, r, (tx % 2 == 0) and P.tree_a or P.tree_b)
    setc(shade(P.tree_b, 1.25), 0.8)
    rect(tx - 2, ty - 2, 2, 1)
  end

  -- front barrier: padded rail with a banner draped over it
  setc(P.concrete_light)
  drect(x0, 0, x1 - x0, 1)
  setc(P.steel_dark)
  drect(x0, 1, x1 - x0, 2)

  -- covered corner: a pitched roof over the rear steps on the left
  for _, rf in ipairs(cfg.roofs or {}) do
    local rx0 = x0 + floor((x1 - x0) * rf[1])
    local rx1 = x0 + floor((x1 - x0) * rf[2])
    local d0 = floor(seatD * 0.60)
    local d1 = depth - (big and 2 or 1)
    occRect(occ, Y, rx0 - 1, rx1 - rx0 + 2, d0 - 9, depth)
    -- roof shadow on the steps in front of it
    setc(P.sky_shadow, 0.38)
    drect(rx0, d0 - 5, rx1 - rx0, d0)
    setc(P.sky_shadow, 0.2)
    drect(rx0, d0 - 9, rx1 - rx0, d0 - 5)
    -- corrugated roof sheets in two tones with a ridge
    local mid = floor((d0 + d1) / 2)
    for sx = rx0, rx1 - 1, 3 do
      setc(((sx - rx0) / 3) % 2 == 0 and P.roof or shade(P.roof, 0.93))
      drect(sx, d0, 3, mid)
      setc(((sx - rx0) / 3) % 2 == 0 and shade(P.roof, 0.82) or shade(P.roof, 0.76))
      drect(sx, mid, 3, d1)
    end
    setc(P.roof_edge)
    drect(rx0, d0, rx1 - rx0, d0 + 1)
    setc(P.roof_dark)
    drect(rx0, d0 + 1, rx1 - rx0, d0 + 2)
    drect(rx0, mid, rx1 - rx0, mid + 1)
    setc(P.steel_dark)
    for sx = rx0 + 6, rx1 - 2, 24 do drect(sx - 1, d0 - 4, 2, d0 + 1) end
    drect(rx0 - 1, d0, 1, d1 - d0)
    drect(rx1, d0, 1, d1 - d0)
    if C.night then C.emit(rx0, min(Y(d0 + 1), Y(d0 + 2)), rx1 - rx0, 1, 1.0, 0.95, 0.75, 0.9) end
  end

  -- footbridge across the terrace (plan view: deck, rails, stair landings and a long shadow)
  if cfg.bridge then
    local bx = x0 + floor((x1 - x0) * cfg.bridge)
    local bw = big and 9 or 7
    occRect(occ, Y, bx - 3, bw + 12, 0, seatD + 2)
    setc(P.fence_shadow, 0.35)
    drect(bx + 5, 0, bw, seatD + 2)
    setc(P.steel_dark)
    drect(bx - 1, 0, bw + 2, seatD + 1)
    setc(P.concrete_light)
    drect(bx, 0, bw, seatD)
    for dd = 1, seatD, 3 do
      setc(P.concrete_dark, 0.5)
      drect(bx, dd, bw, dd + 1)
    end
    setc(P.hi_vis)
    drect(bx, 0, 1, seatD)
    drect(bx + bw - 1, 0, 1, seatD)
    setc(P.steel)
    drect(bx - 2, seatD - 3, bw + 4, seatD + 1)
    -- bridge pylons
    setc(P.steel_dark)
    for dd = 8, seatD - 2, 14 do drect(bx - 2, dd, bw + 4, dd + 1) end
  end

  -- riders' tunnel gate at the front: a dark ramp cut into the terrace, a hazard gate in the boards
  if cfg.tunnel then
    local tx = x0 + floor((x1 - x0) * cfg.tunnel)
    local tw = big and 28 or 22
    local td = floor(seatD * 0.5)
    occRect(occ, Y, tx - 4, tw + 8, 0, td + 12)
    setc(P.concrete_light)
    drect(tx - 2, 0, tw + 4, td + 2)
    setc({ 0.05, 0.06, 0.09 })
    drect(tx, 2, tw, td)
    -- ribbed ceiling shown as arch lines, a lit mouth deep inside
    for dd = 4, td - 2, 4 do
      setc({ 0.12, 0.14, 0.2 })
      drect(tx, dd, tw, dd + 1)
    end
    setc(P.warm, 0.75)
    drect(tx + 3, td - 3, tw - 6, td - 1)
    setc(P.hi_vis)
    for x = tx, tx + tw - 4, 8 do drect(x, 1, 4, 2) end
    setc(P.steel_dark)
    for x = tx, tx + tw - 4, 8 do drect(x + 4, 1, 4, 2) end
    if big then
      local ty = min(Y(td + 3), Y(td + 10))
      setc(P.steel_dark)
      rect(tx - 4, ty, tw + 8, 8)
      setc({ 0.2, 0.7, 0.35 })
      rect(tx - 3, ty + 1, tw + 6, 6)
      PixelFont.print("RIDERS", tx + floor((tw - 35) / 2), ty + 0, { 1, 1, 1 }, 1, false)
    end
    if C.night then C.emit(tx + 3, min(Y(td - 3), Y(td - 1)), tw - 6, 2, 1.0, 0.85, 0.5, 0.9) end
    C.tunnel = { x = tx, w = tw, d = td, bandSign = 1 }
  end

  -- banners hung over the front rail (not across the tunnel or the footbridge)
  local bannerText = { "NORTH END", "SINCE 1948", "GO RIDERS" }
  local bi = 0
  local bh = big and 10 or 7
  local keepOut = {}
  if C.tunnel then keepOut[#keepOut + 1] = { C.tunnel.x - 8, C.tunnel.x + C.tunnel.w + 8 } end
  if cfg.bridge then
    local bxp = x0 + floor((x1 - x0) * cfg.bridge)
    keepOut[#keepOut + 1] = { bxp - 8, bxp + (big and 22 or 18) }
  end
  for bx = x0 + 22, x1 - 80, 112 do
    local w = big and 54 or 38
    local blocked = false
    for _, k in ipairs(keepOut) do if bx + w > k[1] and bx < k[2] then blocked = true end end
    if not blocked then
      bi = bi + 1
      local c = C.crowdClubs[(bi - 1) % #C.crowdClubs + 1]
      occRect(occ, Y, bx, w + 2, 3, 3 + bh + 1)
      setc(P.fence_shadow, 0.3)
      drect(bx + 2, 4, w, 4 + bh)
      setc(c[1])
      drect(bx, 3, w, 3 + bh)
      setc(c[2])
      drect(bx, 3, w, 4)
      drect(bx, 2 + bh, w, 3 + bh)
      if big then
        PixelFont.print(bannerText[(bi - 1) % #bannerText + 1], bx + 3, min(Y(4), Y(11)), c[2], 1, false)
      end
    end
  end
  -- name of the covered corner painted on its roof
  if big then
    for _, rf in ipairs(cfg.roofs or {}) do
      local rx0 = x0 + floor((x1 - x0) * rf[1])
      local d0 = floor(seatD * 0.60)
      PixelFont.print("WEST TERRACE", rx0 + 8, min(Y(d0 + 6), Y(d0 + 13)), { 0.35, 0.38, 0.5 }, 1, false)
    end
  end

  -- stand end walls
  setc(P.concrete_dark)
  drect(x0 - 2, 0, 2, depth)
  drect(x1, 0, 2, depth)
  finalize(occ)
end

function Stands.draw(C, band, top)
  C.crowdClubs = C.crowdClubs or {}
  if top then drawMainStand(C, band) else drawTerrace(C, band) end
end

Stands.hexList = hexList
Stands.mix = mix

return Stands
