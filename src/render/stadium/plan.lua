-- Stadium floor plan: where every large structure sits, in logical screen pixels (pure Lua, no
-- LÖVE, so the layout is unit-testable). The drawing modules paint inside these rectangles; the
-- tests prove that nothing outside the infield footprint list touches the track surface, kerb,
-- fence or run-off apron. Track geometry comes from src/sim/track and is only read.
--
-- Zones: "outside" rectangles must lie beyond the run-off apron, "infield" rectangles inside the
-- grass edge of the track.
local Layout = require("src.render.layout")

local Plan = {}

local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min

Plan.APRON = 1.4 -- metres of run-off asphalt outside the fence (drawn by the surface module)

local DEFAULT_LAYOUT = {
  top = { pits = { 0.006, 0.152 }, stand = { 0.16, 0.845 }, plaza = { 0.853, 0.994 } },
  bottom = { yard = { 0.006, 0.125 }, stand = { 0.135, 0.742 }, plaza = { 0.75, 0.994 } },
}

local function span(W, f) return floor(W * f[1]), floor(W * f[2]) end

local function addRect(list, id, zone, x, y, w, h)
  list[#list + 1] = { id = id, zone = zone, x = x, y = y, w = w, h = h }
end

-- spec: art specification (stadiums/<id>.lua); L: Layout.fit result; tr: built track.
function Plan.compute(_, L, spec)
  local lay = spec.layout or DEFAULT_LAYOUT
  local W, H = L.w, L.h
  local plan = { W = W, H = H, rects = {}, big = W >= 640 }

  -- Bands above and below the track (stands, pits, scoreboard, entrances)
  local boardH = plan.big and 9 or 8
  local topBoardY = floor(L.trackTop) - boardH
  local top = { boardY = topBoardY, boardH = boardH, frontY = topBoardY - 1, backY = L.hudTop + 3 }
  top.depth = top.frontY - top.backY
  local botBoardY = ceil(L.trackBottom) + 1
  local bottom = { boardY = botBoardY, boardH = boardH, frontY = botBoardY + boardH + 1, backY = H - L.hudBottom - 3 }
  bottom.depth = bottom.backY - bottom.frontY
  plan.top, plan.bottom = top, bottom

  local function seg(band, name, f, rectId)
    local x0, x1 = span(W, f)
    local s = { x0 = x0, x1 = x1, w = x1 - x0 }
    band[name] = s
    local y0 = min(band.frontY, band.backY)
    local y1 = max(band.frontY, band.backY)
    if rectId then addRect(plan.rects, rectId, "outside", x0, y0, s.w, y1 - y0 + 1) end
    return s
  end
  seg(top, "pits", lay.top.pits, "top.pits")
  seg(top, "stand", lay.top.stand, "top.stand")
  seg(top, "plaza", lay.top.plaza, "top.plaza")
  seg(bottom, "yard", lay.bottom.yard, "bottom.yard")
  seg(bottom, "stand", lay.bottom.stand, "bottom.stand")
  seg(bottom, "plaza", lay.bottom.plaza, "bottom.plaza")
  -- advertising boards run along the whole straight, in front of everything
  local bx0, bx1 = floor(W * 0.0375), floor(W * 0.9625)
  top.boards = { x0 = bx0, x1 = bx1 }
  bottom.boards = { x0 = bx0, x1 = bx1 }
  addRect(plan.rects, "top.boards", "outside", bx0, top.boardY, bx1 - bx0, boardH)
  addRect(plan.rects, "bottom.boards", "outside", bx0, bottom.boardY, bx1 - bx0, boardH)

  -- Floodlight towers: four pylons beside the bends (masts shear up the screen with height)
  local mastH = plan.big and 34 or 28
  plan.mastH = mastH
  plan.towers = {}
  local half = L.oy - L.trackTop
  local tx = plan.big and 14 or 12
  for _, c in ipairs({ { -1, 1 }, { 1, 1 }, { -1, -1 }, { 1, -1 } }) do
    local x = c[1] < 0 and tx or W - tx
    local y = floor(L.oy - c[2] * half * (c[2] > 0 and 0.62 or 0.80))
    plan.towers[#plan.towers + 1] = { x = x, y = y, sx = c[1], sy = c[2] }
    addRect(plan.rects, "tower" .. #plan.towers, "outside", x - 11, y - mastH - 10, 23, mastH + 14)
  end

  -- Infield: referee tower, timing screen, marshal hut
  local function toS(wx, wy) return Layout.toScreen(L, wx, wy) end
  local rt = spec.tower or { x = 8.5, y = -9.6 }
  local rx, ry = toS(rt.x, rt.y)
  plan.refTower = { x = floor(rx), y = floor(ry) }
  addRect(plan.rects, "refTower", "infield", plan.refTower.x - 10, plan.refTower.y - 28, 22, 34)
  -- low advertising boards on the infield grass, behind the kerb of both straights
  plan.infieldBoards = {}
  local bh = plan.big and 7 or 6
  for _, def in ipairs({ { -17, 17, 9.5 }, { -17, 4, -8.5 } }) do
    local x0w, x1w, yw = def[1], def[2], def[3]
    local sx0, sy0 = toS(x0w, yw)
    local sx1 = toS(x1w, yw)
    local b = { x0 = floor(sx0), x1 = floor(sx1), y = floor(sy0) - (yw > 0 and 0 or bh), h = bh }
    plan.infieldBoards[#plan.infieldBoards + 1] = b
    addRect(plan.rects, "infield.boards" .. #plan.infieldBoards, "infield", b.x0, b.y, b.x1 - b.x0, bh + 1)
  end
  local sb = spec.timing or { x = 22.5, y = 1.5 }
  local sx, sy = toS(sb.x, sb.y)
  plan.timing = { x = floor(sx), y = floor(sy), w = plan.big and 38 or 30, h = plan.big and 24 or 19 }
  addRect(plan.rects, "timing", "infield", plan.timing.x - plan.timing.w / 2, plan.timing.y - plan.timing.h,
    plan.timing.w, plan.timing.h + 6)
  return plan
end

-- Classification of a screen point against the track: "surface" (kerb to apron edge), "infield"
-- or "outside", with the signed distance in metres beyond the relevant edge (positive = clear).
function Plan.classify(tr, L, px, py, project)
  local wx, wy = (px - L.ox) / L.ppm, (L.oy - py) / L.ppm
  local _, d, _, w = project(tr, wx, wy)
  if d < 0 then return "infield", -d - tr.infield end
  return "outside", d - (w + Plan.APRON)
end

-- Check helper for tests: every sampled point of a rect must be on the correct side of the track.
-- Returns the worst clearance found (metres) and the offending id (nil when all good).
function Plan.worstClearance(tr, L, plan, project)
  local worst, who = math.huge, nil
  for _, r in ipairs(plan.rects) do
    local nx, ny = 6, 6
    for i = 0, nx do
      for j = 0, ny do
        local px, py = r.x + r.w * i / nx, r.y + r.h * j / ny
        local zone, clear = Plan.classify(tr, L, px, py, project)
        if zone ~= r.zone then clear = -9 end
        if clear < worst then worst, who = clear, r.id end
      end
    end
  end
  return worst, who
end

return Plan
