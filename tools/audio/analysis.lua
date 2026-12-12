-- Offline audio measurements used to PROVE engine quality without ears: spectrum, band energy, pulse-rate
-- autocorrelation, loop-seam metrics, level statistics, and spectrogram images. Pure Lua 5.1 (the PNG writer
-- needs LuaJIT's `bit` library and is only used by tools, never by the game or the tests).
local A = {}

local sin, cos, pi, sqrt, abs, floor, log, max, min = math.sin, math.cos, math.pi, math.sqrt, math.abs, math.floor,
  math.log, math.max, math.min

-- In-place radix-2 FFT of (re, im), 1-based arrays of power-of-two length n.
function A.fft(re, im, n)
  local j = 1
  for i = 1, n - 1 do
    if i < j then re[i], re[j], im[i], im[j] = re[j], re[i], im[j], im[i] end
    local m = n / 2
    while m >= 1 and j > m do j = j - m; m = m / 2 end
    j = j + m
  end
  local len = 2
  while len <= n do
    local ang = -2 * pi / len
    local wr, wi = cos(ang), sin(ang)
    for i = 1, n, len do
      local cr, ci = 1, 0
      for k = 0, len / 2 - 1 do
        local a, b = i + k, i + k + len / 2
        local tr = re[b] * cr - im[b] * ci
        local ti = re[b] * ci + im[b] * cr
        re[b], im[b] = re[a] - tr, im[a] - ti
        re[a], im[a] = re[a] + tr, im[a] + ti
        cr, ci = cr * wr - ci * wi, cr * wi + ci * wr
      end
    end
    len = len * 2
  end
end

local function nextPow2(n)
  local p = 1
  while p < n do p = p * 2 end
  return p
end
A.nextPow2 = nextPow2

-- Averaged power spectrum (Hann windows, 50 % overlap, the signal is treated as a loop). Returns bins 0..n/2 as
-- an array 1..n/2+1 of power and the bin width in Hz.
function A.spectrum(x, rate, n)
  n = n or 2048
  local len = #x
  local acc, cnt = {}, 0
  for k = 1, n / 2 + 1 do acc[k] = 0 end
  local win = {}
  for i = 1, n do win[i] = 0.5 - 0.5 * cos(2 * pi * (i - 1) / n) end
  local hop = n / 2
  local start = 0
  repeat
    local re, im = {}, {}
    for i = 1, n do re[i] = x[(start + i - 1) % len + 1] * win[i]; im[i] = 0 end
    A.fft(re, im, n)
    for k = 1, n / 2 + 1 do acc[k] = acc[k] + re[k] * re[k] + im[k] * im[k] end
    cnt = cnt + 1
    start = start + hop
  until start >= len
  for k = 1, n / 2 + 1 do acc[k] = acc[k] / cnt end
  return acc, rate / n
end

A.BAND_EDGES = { 0, 60, 120, 250, 500, 1000, 2000, 4000, 8000, 11025 }

-- Energy per band in dB relative to the total (sum over bands = 0 dB).
function A.bands(x, rate, edges)
  edges = edges or A.BAND_EDGES
  local spec, df = A.spectrum(x, rate, 4096)
  local total, out = 0, {}
  for b = 1, #edges - 1 do out[b] = 0 end
  for k = 1, #spec do
    local f = (k - 1) * df
    for b = 1, #edges - 1 do
      if f >= edges[b] and f < edges[b + 1] then out[b] = out[b] + spec[k]; break end
    end
    total = total + spec[k]
  end
  local db = {}
  for b = 1, #out do db[b] = 10 * log(max(out[b] / total, 1e-12)) / log(10) end
  return db, edges
end

-- Spectral centroid in Hz.
function A.centroid(x, rate)
  local spec, df = A.spectrum(x, rate, 4096)
  local s, w = 0, 0
  for k = 1, #spec do s = s + (k - 1) * df * spec[k]; w = w + spec[k] end
  return s / max(w, 1e-12)
end

-- Circular autocorrelation of a loop (normalised, lag 0 = 1) up to maxLag, via FFT (zero padded: linear, not
-- circular, which is the stricter test of periodicity).
function A.autocorr(x, maxLag)
  local len = #x
  local n = nextPow2(len * 2)
  local re, im = {}, {}
  local mean = 0
  for i = 1, len do mean = mean + x[i] end
  mean = mean / len
  for i = 1, n do re[i] = i <= len and (x[i] - mean) or 0; im[i] = 0 end
  A.fft(re, im, n)
  for i = 1, n do re[i] = re[i] * re[i] + im[i] * im[i]; im[i] = 0 end
  A.fft(re, im, n) -- real and symmetric: the forward transform equals the inverse up to scale
  local out = {}
  for lag = 0, maxLag do out[lag] = re[lag + 1] * (len / (len - lag)) / re[1] end -- unbiased
  return out
end

-- Pulse-rate check: highest autocorrelation peak at lags between 0.55 and 1.6 pulse periods. Returns the
-- measured rate in Hz, the peak strength and the strongest value near half a period (doubled-pulse signature).
function A.pulseRate(x, rate, expectedHz)
  local P = rate / expectedHz
  local maxLag = floor(P * 1.7) + 2
  local r = A.autocorr(x, maxLag)
  local best, bestLag = -2, nil
  for lag = floor(P * 0.55), floor(P * 1.6) do
    if r[lag] > r[lag - 1] and r[lag] >= r[lag + 1] and r[lag] > best then best, bestLag = r[lag], lag end
  end
  if not bestLag then return nil end
  local a, b, c = r[bestLag - 1], r[bestLag], r[bestLag + 1]
  local denom = a - 2 * b + c
  local off = denom ~= 0 and 0.5 * (a - c) / denom or 0
  local half = -2
  for l = floor(P * 0.35), floor(P * 0.65) do if r[l] > half then half = r[l] end end
  return rate / (bestLag + off), best, half
end

-- Seam metrics of a looped buffer. stepRatio: |x[1]-x[n]| against the 99th percentile of normal sample steps (a
-- click shows as a value well above 1). specJumpDb: largest band-wise difference between the spectrum of 20 ms
-- around the seam and the average of 20 ms windows elsewhere.
function A.seam(x, rate)
  local n = #x
  local diffs = {}
  local sub = n > 8000 and 4 or 1 -- the 99th percentile of the steps is estimated from every 4th step (sorting is the cost)
  for i = 2, n, sub do diffs[#diffs + 1] = abs(x[i] - x[i - 1]) end
  table.sort(diffs)
  local p99 = diffs[max(1, floor(#diffs * 0.99))]
  local step = abs(x[1] - x[n])
  local win = nextPow2(floor(rate * 0.02))
  local edges = { 0, 150, 300, 600, 1200, 2400, 4800, 11025 }
  local function bandsAt(centre)
    local seg = {}
    for i = 1, win do seg[i] = x[(centre + i - win / 2 - 1) % n + 1] end
    return (A.bands(seg, rate, edges))
  end
  local atSeam = bandsAt(0)
  local sum, cnt = {}, 0
  for b = 1, #atSeam do sum[b] = 0 end
  local stride = max(win, floor(n / 12))
  for c = floor(n / 24), n - 1, stride do
    if min(abs(c - n), c) > win then
      local d = bandsAt(c)
      for b = 1, #d do sum[b] = sum[b] + d[b] end
      cnt = cnt + 1
    end
  end
  local worst = 0
  for b = 1, #atSeam do worst = max(worst, abs(atSeam[b] - sum[b] / max(cnt, 1))) end
  return { stepRatio = step / max(p99, 1e-9), step = step, p99 = p99, specJumpDb = worst }
end

function A.peakRms(x, from, to)
  from, to = from or 1, to or #x
  local p, s = 0, 0
  for i = from, to do local v = abs(x[i]); if v > p then p = v end; s = s + x[i] * x[i] end
  return p, sqrt(s / max(1, to - from + 1))
end
function A.db(v) return v > 1e-9 and 20 * log(v) / log(10) or -180 end

-- Windowed RMS (dBFS) per `win` seconds.
function A.rmsWindows(x, rate, win)
  local n, out = floor(rate * win), {}
  for s = 1, #x - n + 1, n do
    local _, r = A.peakRms(x, s, s + n - 1)
    out[#out + 1] = A.db(r)
  end
  return out
end

-- Spectrogram as an RGB image: log frequency axis (fLo..fHi), time along x. Returns width, height, pixels (flat
-- table of r,g,b bytes, row major).
function A.spectrogram(x, rate, opts)
  opts = opts or {}
  local n = opts.fft or 1024
  local hop = opts.hop or 256
  local fLo, fHi = opts.fLo or 40, opts.fHi or 9000
  local h = opts.height or 180
  local dyn = opts.range or 60
  local cols = floor((#x - n) / hop) + 1
  local win = {}
  for i = 1, n do win[i] = 0.5 - 0.5 * cos(2 * pi * (i - 1) / n) end
  local mags = {}
  local top = -200
  for c = 1, cols do
    local re, im = {}, {}
    local off = (c - 1) * hop
    for i = 1, n do re[i] = x[off + i] * win[i]; im[i] = 0 end
    A.fft(re, im, n)
    local col = {}
    for row = 1, h do
      local f = fLo * (fHi / fLo) ^ ((h - row) / (h - 1))
      local k0 = floor(f / (rate / n)) + 1
      local m = sqrt(re[k0] ^ 2 + im[k0] ^ 2)
      local d = 20 * log(max(m, 1e-9)) / log(10)
      col[row] = d
      if d > top then top = d end
    end
    mags[c] = col
  end
  local px = {}
  for row = 1, h do
    for c = 1, cols do
      local t = (mags[c][row] - (top - dyn)) / dyn
      if t < 0 then t = 0 elseif t > 1 then t = 1 end
      local r, g, b -- black, blue, red, yellow, white
      if t < 0.25 then r, g, b = 0, 0, t * 4 * 160
      elseif t < 0.5 then local u = (t - 0.25) * 4; r, g, b = u * 220, 0, 160 - u * 100
      elseif t < 0.75 then local u = (t - 0.5) * 4; r, g, b = 220 + u * 35, u * 210, 60 - u * 60
      else local u = (t - 0.75) * 4; r, g, b = 255, 210 + u * 45, u * 255 end
      local o = ((row - 1) * cols + (c - 1)) * 3
      px[o + 1], px[o + 2], px[o + 3] = floor(r), floor(g), floor(b)
    end
  end
  return cols, h, px
end

-- Minimal PNG writer (stored deflate blocks). Needs LuaJIT's bit library.
function A.writePng(path, w, h, px)
  local bit = require("bit")
  local crcTable = {}
  for i = 0, 255 do
    local c = i
    for _ = 1, 8 do
      if bit.band(c, 1) == 1 then c = bit.bxor(bit.rshift(c, 1), 0xEDB88320) else c = bit.rshift(c, 1) end
    end
    crcTable[i] = c
  end
  local function crc32(s)
    local c = 0xFFFFFFFF
    for i = 1, #s do c = bit.bxor(crcTable[bit.band(bit.bxor(c, s:byte(i)), 0xFF)], bit.rshift(c, 8)) end
    return bit.bxor(c, 0xFFFFFFFF)
  end
  local function be32(v)
    v = bit.tobit(v)
    return string.char(bit.band(bit.rshift(v, 24), 255), bit.band(bit.rshift(v, 16), 255),
      bit.band(bit.rshift(v, 8), 255), bit.band(v, 255))
  end
  local function chunk(tag, data) return be32(#data) .. tag .. data .. be32(crc32(tag .. data)) end
  local raw = {}
  for row = 0, h - 1 do
    raw[#raw + 1] = "\0"
    local parts = {}
    for i = 0, w * 3 - 1 do parts[#parts + 1] = string.char(px[row * w * 3 + i + 1]) end
    raw[#raw + 1] = table.concat(parts)
  end
  local data = table.concat(raw)
  local blocks, pos = {}, 1
  local a, b = 1, 0
  for i = 1, #data do a = (a + data:byte(i)) % 65521; b = (b + a) % 65521 end
  while pos <= #data do
    local piece = data:sub(pos, pos + 65534)
    local last = pos + 65535 > #data and 1 or 0
    blocks[#blocks + 1] = string.char(last, #piece % 256, floor(#piece / 256), (65535 - #piece) % 256,
      floor((65535 - #piece) / 256)) .. piece
    pos = pos + 65535
  end
  local z = "\120\1" .. table.concat(blocks) .. be32(b * 65536 + a)
  local f = assert(io.open(path, "wb"))
  f:write("\137PNG\r\n\26\n", chunk("IHDR", be32(w) .. be32(h) .. "\8\2\0\0\0"), chunk("IDAT", z), chunk("IEND", ""))
  f:close()
end

return A
