-- Fast WAV scanner for the content tests (not a test module): reads a 16-bit PCM file in bulk and returns the numbers
-- the checks need, without building a float array per file. Pure Lua 5.1.
local Scan = {}

local byte, min, sqrt, abs = string.byte, math.min, math.sqrt, math.abs

local function u16(s, i) local a, b = byte(s, i, i + 1); return a + b * 256 end
local function u32(s, i) local a, b, c, d = byte(s, i, i + 3); return a + b * 256 + c * 65536 + d * 16777216 end

function Scan.read(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a")
  f:close()
  return s
end

-- returns { rate, channels, bits, frames, bytes, peak (0..1), rms, finite, firstAbs, lastAbs, stepRatio, levelJumpDb, sumAbs }
function Scan.scan(path)
  local s = Scan.read(path)
  if not s then return nil end
  local r = { bytes = #s }
  assert(s:sub(1, 4) == "RIFF" and s:sub(9, 12) == "WAVE", path .. ": not a WAV file")
  local pos, dataPos, dataLen = 13, nil, nil
  while pos + 8 <= #s + 1 do
    local id, size = s:sub(pos, pos + 3), u32(s, pos + 4)
    if id == "fmt " then
      r.format, r.channels, r.rate, r.bits = u16(s, pos + 8), u16(s, pos + 10), u32(s, pos + 12), u16(s, pos + 22)
    elseif id == "data" then
      dataPos, dataLen = pos + 8, min(size, #s - pos - 7)
      break
    end
    pos = pos + 8 + size + (size % 2)
  end
  assert(dataPos, path .. ": no data chunk")
  local n = math.floor(dataLen / 2)
  r.frames = n
  local peak, sumsq, sumd2, sumAbs = 0, 0, 0, 0
  local prev, first = nil, nil
  local head, tail = {}, {}
  local win = math.floor((r.rate or 22050) * 0.02)
  local idx = 0
  local i, stop = dataPos, dataPos + n * 2 - 1
  while i <= stop do
    local j = min(i + 1023, stop)
    local t = { byte(s, i, j) }
    for k = 1, #t - 1, 2 do
      local v = t[k] + t[k + 1] * 256
      if v >= 32768 then v = v - 65536 end
      v = v / 32768
      idx = idx + 1
      local a = abs(v)
      if a > peak then peak = a end
      sumsq = sumsq + v * v
      sumAbs = sumAbs + a
      if prev then local d = v - prev; sumd2 = sumd2 + d * d else first = v end
      prev = v
      if idx <= win then head[idx] = v end
      if idx > n - win then tail[#tail + 1] = v end
    end
    i = j + 1
  end
  local last = prev
  r.peak, r.rms = peak, sqrt(sumsq / math.max(n, 1))
  r.finite = (sumsq == sumsq) and sumsq < math.huge
  r.sumAbs = sumAbs
  local typical = sqrt(sumd2 / math.max(n - 1, 1))
  r.stepRatio = (first and last) and abs(first - last) / math.max(typical, 1e-9) or 0
  local function rms(a)
    local q = 0
    for k = 1, #a do q = q + a[k] * a[k] end
    return sqrt(q / math.max(#a, 1))
  end
  local function db(x) return x > 1e-9 and 20 * math.log(x) / math.log(10) or -180 end
  r.levelJumpDb = db(rms(tail)) - db(rms(head))
  r.peakDb, r.rmsDb = db(peak), db(r.rms)
  return r
end

return Scan
