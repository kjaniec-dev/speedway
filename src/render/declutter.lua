-- Rider-tag declutter (pure Lua, no LOVE): places one tag per rider so that tags never overlap each
-- other nor any rider body, using offsets with leader lines, and shrinking low-priority tags to a
-- tiny marker when riders are bunched. The human's tag (lowest `prio` number) is placed first and
-- keeps the default spot straight above the rider whenever that spot is free of other riders.
--
--   Declutter.place(items, n, opts, out) -> out
--     items[i] = { x, y (rider centre, screen px), w, h (full tag), mw, mh (mini marker), prio }
--     opts     = { clear (px from the rider centre up to the tag bottom), body (rider half-size; or
--                  bodyW and bodyH for a wider-than-tall body),
--                  gap (px between rects), x0, y0, x1, y1 (bounds the tags must stay inside) }
--     out[i]   = { x, y, w, h (placed rect, top-left), mini, leader, ax, ay (leader end at the rider),
--                  lx, ly (leader start on the tag), moved, forced (no free spot: marker may overlap) }
-- Result tables are reused between calls when `out` is passed back in (no per-frame allocation).
local Declutter = {}

local floor, max, min = math.floor, math.max, math.min

-- Candidate offsets in preference order. Each is { mini (0/1), dxUnits (x tag widths), row }:
-- row 0 is the default spot, 1 and 2 stack further up, -1 is below the rider.
local CANDS = {
  { 0, 0, 0 }, { 0, 1, 0 }, { 0, -1, 0 }, { 0, 0, 1 },
  { 1, 0, 0 }, { 1, 1, 0 }, { 1, -1, 0 },
  { 0, 1, 1 }, { 0, -1, 1 }, { 0, 2, 0 }, { 0, -2, 0 }, { 0, 0, 2 },
  { 1, 0, 1 }, { 1, 1, 1 }, { 1, -1, 1 }, { 1, 2, 0 }, { 1, -2, 0 },
  { 0, 0, -1 }, { 0, 1, -1 }, { 0, -1, -1 },
  { 1, 0, -1 }, { 1, 1, -1 }, { 1, -1, -1 }, { 1, 0, 2 },
}

local order, rects = {}, {} -- scratch, reused

local function overlap(ax, ay, aw, ah, bx, by, bw, bh, gap)
  return ax < bx + bw + gap and bx < ax + aw + gap and ay < by + bh + gap and by < ay + ah + gap
end

function Declutter.overlap(a, b, gap)
  return overlap(a.x, a.y, a.w, a.h, b.x, b.y, b.w, b.h, gap or 0)
end

-- Does the placed tag rect hit any rider body (a square of half-size `body` around each anchor)?
function Declutter.hitsBody(rect, items, n, body, skip)
  for j = 1, n do
    if j ~= skip then
      local it = items[j]
      if overlap(rect.x, rect.y, rect.w, rect.h, it.x - body, it.y - body, 2 * body, 2 * body, 0) then
        return true
      end
    end
  end
  return false
end

function Declutter.place(items, n, opts, out)
  out = out or {}
  opts = opts or {}
  local gap = opts.gap or 1
  local body = opts.body or 10
  local bodyW, bodyH = opts.bodyW or body, opts.bodyH or body
  local x0, y0, x1, y1 = opts.x0 or -1e9, opts.y0 or -1e9, opts.x1 or 1e9, opts.y1 or 1e9
  local clear = opts.clear or (body + 6)

  for i = 1, n do order[i] = i end
  for i = n + 1, #order do order[i] = nil end
  -- stable insertion sort by priority (n <= 4)
  for i = 2, n do
    local v = order[i]
    local j = i - 1
    while j >= 1 and items[order[j]].prio > items[v].prio do
      order[j + 1] = order[j]
      j = j - 1
    end
    order[j + 1] = v
  end

  local placed = 0
  for k = 1, n do
    local i = order[k]
    local it = items[i]
    local o = out[i]
    if not o then o = {}; out[i] = o end
    local chosen = false
    for c = 1, #CANDS do
      local cand = CANDS[c]
      local mini = cand[1] == 1
      local w = mini and it.mw or it.w
      local h = mini and it.mh or it.h
      local row = cand[3]
      local x = floor(it.x - w / 2 + cand[2] * (w + gap + 1) + 0.5)
      local y
      if row >= 0 then
        y = floor(it.y - clear - h - row * (h + gap + 1) + 0.5)
      else
        y = floor(it.y + body + gap + 2 + (-row - 1) * (h + gap + 1) + 0.5)
      end
      x = max(x0, min(x1 - w, x))
      y = max(y0, min(y1 - h, y))
      local ok = true
      -- other riders' bodies and our own
      for j = 1, n do
        local b = items[j]
        if overlap(x, y, w, h, b.x - bodyW, b.y - bodyH, 2 * bodyW, 2 * bodyH, 0) then ok = false; break end
      end
      if ok then
        for p = 1, placed do
          local r = rects[p]
          if overlap(x, y, w, h, r[1], r[2], r[3], r[4], gap) then ok = false; break end
        end
      end
      if ok then
        o.x, o.y, o.w, o.h, o.mini, o.forced = x, y, w, h, mini, false
        o.moved = c ~= 1
        chosen = true
        break
      end
    end
    if not chosen then
      -- nothing was free: a marker in the default spot (overlaps allowed, it is tiny)
      local w, h = it.mw, it.mh
      o.x = max(x0, min(x1 - w, floor(it.x - w / 2 + 0.5)))
      o.y = max(y0, min(y1 - h, floor(it.y - clear - h + 0.5)))
      o.w, o.h, o.mini, o.moved, o.forced = w, h, true, true, true
    end
    placed = placed + 1
    local r = rects[placed]
    if not r then r = {}; rects[placed] = r end
    r[1], r[2], r[3], r[4] = o.x, o.y, o.w, o.h
    -- leader line: from the tag edge nearest the rider to the rider (only when the tag moved aside)
    o.leader = o.moved
    o.ax, o.ay = floor(it.x + 0.5), floor(it.y - body * 0.35 + 0.5)
    if o.leader then
      o.lx = max(o.x, min(o.x + o.w - 1, o.ax))
      o.ly = (o.ay >= o.y + o.h) and (o.y + o.h) or ((o.ay < o.y) and o.y or (o.y + floor(o.h / 2)))
    end
  end
  return out
end

return Declutter
