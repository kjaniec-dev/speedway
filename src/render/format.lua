-- Text and number formatting for the presentation layer (pure Lua, no LOVE).
local PixelFont = require("src.render.pixelfont")

local Format = {}

local floor = math.floor

-- Race clock: 0:05.3, 1:05.3 (tenths).
function Format.clock(seconds)
  if not seconds then return "-:--.-" end
  if seconds < 0 then seconds = 0 end
  local m = floor(seconds / 60)
  return string.format("%d:%04.1f", m, seconds - m * 60)
end

-- Result time with hundredths: 62.35 (seconds), or "--" when missing.
function Format.time(seconds)
  if not seconds then return "--" end
  return string.format("%.2f", seconds)
end

-- Gap to the winner: +1.23, or "" when there is no time.
function Format.gap(total, winnerTotal)
  if not total or not winnerTotal then return "" end
  return string.format("+%.2f", total - winnerTotal)
end

-- Position text: "1", "=2" for a shared place, "-" for none.
function Format.place(pos, tied)
  if not pos then return "-" end
  return (tied and "=" or "") .. pos
end

function Format.ordinal(n)
  local suffix = "TH"
  if n % 100 < 11 or n % 100 > 13 then
    local d = n % 10
    suffix = (d == 1 and "ST") or (d == 2 and "ND") or (d == 3 and "RD") or "TH"
  end
  return n .. suffix
end

-- Fit `text` into `maxPx` pixels at the 5x7 font `scale`, replacing the tail with ".." when it is
-- too long (never returns text wider than maxPx; "" when even ".." does not fit).
function Format.fit(text, maxPx, scale)
  text = tostring(text)
  if PixelFont.width(text, scale) <= maxPx then return text end
  local n = #text
  while n > 0 do
    local t = text:sub(1, n) .. ".."
    if PixelFont.width(t, scale) <= maxPx then return t end
    n = n - 1
  end
  if PixelFont.width("..", scale) <= maxPx then return ".." end
  return ""
end

-- Wrap text into lines of at most maxPx pixels at `scale` (words kept whole; a single over-long word
-- is truncated with ".."). At most `maxLines` lines; the last one is truncated when text remains.
function Format.wrap(text, maxPx, scale, maxLines)
  local lines, cur = {}, nil
  for word in tostring(text):gmatch("%S+") do
    local try = cur and (cur .. " " .. word) or word
    if PixelFont.width(try, scale) <= maxPx then
      cur = try
    else
      if cur then lines[#lines + 1] = cur end
      cur = Format.fit(word, maxPx, scale)
    end
  end
  if cur then lines[#lines + 1] = cur end
  if maxLines and #lines > maxLines then
    local rest = table.concat(lines, " ", maxLines)
    for i = #lines, maxLines + 1, -1 do lines[i] = nil end
    lines[maxLines] = Format.fit(rest, maxPx, scale)
  end
  return lines
end

return Format
