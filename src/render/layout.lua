-- Fits a track into a logical resolution (pure math, testable without LÖVE).
-- World: metres, y up. Screen: logical pixels, y down.
local Layout = {}

Layout.RESOLUTIONS = {
  ["640x512"] = { w = 640, h = 512, hudTop = 30, hudBottom = 22, side = 10 },
  ["512x384"] = { w = 512, h = 384, hudTop = 24, hudBottom = 18, side = 8 },
}

-- Minimum pixels per metre for a track to count as "fully visible and readable".
Layout.MIN_PPM = 5.5

-- Returns { ppm, ox, oy, w, h, ... }; world (x, y) -> screen (ox + x*ppm, oy - y*ppm).
function Layout.fit(bounds, resId, margin)
  local r = assert(Layout.RESOLUTIONS[resId], "unknown resolution " .. tostring(resId))
  margin = margin or 1.5 -- metres of fence/barrier drawn outside the racing surface
  local ww = (bounds.maxX - bounds.minX) + 2 * margin
  local wh = (bounds.maxY - bounds.minY) + 2 * margin
  local availW = r.w - 2 * r.side
  local availH = r.h - r.hudTop - r.hudBottom
  local ppm = math.min(availW / ww, availH / wh)
  local cx = (bounds.minX + bounds.maxX) / 2
  local cy = (bounds.minY + bounds.maxY) / 2
  local ox = math.floor(r.w / 2 - cx * ppm + 0.5)
  local oy = math.floor(r.hudTop + availH / 2 + cy * ppm + 0.5)
  return {
    ppm = ppm, ox = ox, oy = oy, w = r.w, h = r.h, res = resId,
    hudTop = r.hudTop, hudBottom = r.hudBottom,
    trackTop = oy - (bounds.maxY + margin) * ppm,
    trackBottom = oy - (bounds.minY - margin) * ppm,
  }
end

function Layout.toScreen(L, x, y)
  return L.ox + x * L.ppm, L.oy - y * L.ppm
end

return Layout
