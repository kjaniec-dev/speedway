-- Analyses a WAV recorded by OpenAL Soft's wave driver (what the real LÖVE audio path played): peak, RMS per time
-- window, clipping, silence runs, channel balance, and (with --probe) the checks of the capture probe scenario.
-- Handles 16/24/32-bit PCM and 32-bit float, any channel count, WAVE_FORMAT_EXTENSIBLE. LuaJIT or Lua 5.1.
--
--   luajit tools/audio/capture/analyse.lua file.wav [options]
--     --window s            RMS window in seconds (default 1)
--     --min-rms dB          FAIL when the overall RMS is below this (default -60: "not silent")
--     --max-peak dB         FAIL when the peak is above this (default -0.5: "no clipping")
--     --max-silence s       FAIL when a silent run (below -70 dB for 20 ms blocks) is longer than this (default: no check)
--     --probe               also check the capture probe (seek-before-play, pan, pitch, a real engine loop)
-- Exit status 0 = all checks passed.
local floor, abs, sqrt, log10 = math.floor, math.abs, math.sqrt, function(x) return math.log(x) / math.log(10) end

local path = arg[1]
assert(path, "usage: analyse.lua file.wav [--window s] [--min-rms dB] [--max-peak dB] [--max-silence s] [--probe]")
local opts = { window = 1, minRms = -60, maxPeak = -0.5, maxSilence = nil, probe = false }
do
  local i = 2
  while arg[i] do
    local a = arg[i]
    if a == "--window" then opts.window = tonumber(arg[i + 1]); i = i + 1
    elseif a == "--min-rms" then opts.minRms = tonumber(arg[i + 1]); i = i + 1
    elseif a == "--max-peak" then opts.maxPeak = tonumber(arg[i + 1]); i = i + 1
    elseif a == "--max-silence" then opts.maxSilence = tonumber(arg[i + 1]); i = i + 1
    elseif a == "--probe" then opts.probe = true end
    i = i + 1
  end
end

local f = assert(io.open(path, "rb"))
local s = f:read("*a")
f:close()
local function u16(i) local a, b = s:byte(i, i + 1); return a + b * 256 end
local function u32(i) local a, b, c, d = s:byte(i, i + 3); return a + b * 256 + c * 65536 + d * 16777216 end
assert(s:sub(1, 4) == "RIFF" and s:sub(9, 12) == "WAVE", "not a RIFF/WAVE file")

local pos, fmt, ch, rate, bits, dataPos, dataLen = 13, nil, nil, nil, nil, nil, nil
while pos + 8 <= #s + 1 do
  local id, size = s:sub(pos, pos + 3), u32(pos + 4)
  if id == "fmt " then
    fmt, ch, rate, bits = u16(pos + 8), u16(pos + 10), u32(pos + 12), u16(pos + 22)
    if fmt == 0xFFFE then fmt = u16(pos + 32) end -- extensible: the sub-format GUID starts with the tag
  elseif id == "data" then
    dataPos, dataLen = pos + 8, size
    if size == 0 or size == 0xFFFFFFFF or dataPos + size - 1 > #s then dataLen = #s - dataPos + 1 end -- streamed header
    break
  end
  pos = pos + 8 + size + (size % 2)
end
assert(fmt and dataPos, "no fmt/data chunk")

local bytes = bits / 8
local frames = floor(dataLen / (bytes * ch))
local chans = {}
for c = 1, ch do chans[c] = {} end
local function sampleAt(i)
  if fmt == 3 then
    -- 32-bit float
    local b1, b2, b3, b4 = s:byte(i, i + 3)
    local sign = b4 >= 128 and -1 or 1
    local e = (b4 % 128) * 2 + floor(b3 / 128)
    local m = (b3 % 128) * 65536 + b2 * 256 + b1
    if e == 0 then return sign * m * 2 ^ -149 end
    return sign * (1 + m / 8388608) * 2 ^ (e - 127)
  elseif bits == 16 then
    local v = u16(i)
    if v >= 32768 then v = v - 65536 end
    return v / 32768
  elseif bits == 24 then
    local a, b, c = s:byte(i, i + 2)
    local v = a + b * 256 + c * 65536
    if v >= 8388608 then v = v - 16777216 end
    return v / 8388608
  else
    local v = u32(i)
    if v >= 2147483648 then v = v - 4294967296 end
    return v / 2147483648
  end
end
for n = 0, frames - 1 do
  for c = 1, ch do chans[c][n + 1] = sampleAt(dataPos + (n * ch + (c - 1)) * bytes) end
end

local function db(x) return x > 1e-9 and 20 * log10(x) or -180 end
local function stats(x, from, to)
  local pk, sum = 0, 0
  for i = from, to do
    local v = abs(x[i])
    if v > pk then pk = v end
    sum = sum + x[i] * x[i]
  end
  return pk, sqrt(sum / math.max(1, to - from + 1))
end

print(string.format("%s: %d Hz, %d channel(s), %d-bit %s, %.2f s", path, rate, ch, bits, fmt == 3 and "float" or "PCM", frames / rate))
local failures = {}
local function check(ok, msg)
  print((ok and "PASS " or "FAIL ") .. msg)
  if not ok then failures[#failures + 1] = msg end
end

-- overall
local mono = {}
for i = 1, frames do
  local a = 0
  for c = 1, ch do a = a + chans[c][i] end
  mono[i] = a / ch
end
local pkAll, rmsAll = 0, 0
for c = 1, ch do
  local p, r = stats(chans[c], 1, frames)
  print(string.format("  channel %d: peak %.1f dBFS, rms %.1f dBFS", c, db(p), db(r)))
  if p > pkAll then pkAll = p end
  if r > rmsAll then rmsAll = r end
end
local clips = 0
for c = 1, ch do for i = 1, frames do if abs(chans[c][i]) >= 0.999 then clips = clips + 1 end end end

-- per window
local win = floor(opts.window * rate)
local cells = {}
for st = 1, frames - win + 1, win do
  local p, r = stats(mono, st, st + win - 1)
  cells[#cells + 1] = string.format("%.0f", db(r))
end
print("  rms dBFS per " .. opts.window .. " s window: " .. table.concat(cells, " "))

-- silence runs (20 ms blocks below -70 dB)
local blk = floor(0.02 * rate)
local run, longest, longestAt = 0, 0, 0
for st = 1, frames - blk + 1, blk do
  local _, r = stats(mono, st, st + blk - 1)
  if db(r) < -70 then
    run = run + 1
    if run > longest then longest, longestAt = run, st end
  else
    run = 0
  end
end
print(string.format("  longest silent run: %.2f s", longest * 0.02))

check(db(rmsAll) > opts.minRms, string.format("not silent: overall rms %.1f dBFS > %.1f", db(rmsAll), opts.minRms))
check(db(pkAll) <= opts.maxPeak, string.format("no clipping: peak %.1f dBFS <= %.1f (%d samples at full scale)", db(pkAll), opts.maxPeak, clips))
if opts.maxSilence then
  check(longest * 0.02 <= opts.maxSilence, string.format("no long silence: longest run %.2f s <= %.2f", longest * 0.02, opts.maxSilence))
end

-- probe scenario ------------------------------------------------------------------------------------------------
-- slots of 1.5 s starting at 0.5 s: A seek-before-play, B pan left, C pitch x2, D the real engine loop via backend_love
if opts.probe then
  local function slot(k) return floor((0.5 + 1.5 * (k - 1)) * rate) + 1 end
  local function rms(c, a, b) local _, r = stats(chans[c], a, b); return r end
  local win2 = floor(0.3 * rate)
  -- A: the tone sits in the second half of a 2 s buffer; seek(1.0) before play must make it audible right away
  local a0 = slot(1)
  check(db(rms(1, a0 + floor(0.05 * rate), a0 + win2)) > -45, string.format("seek before play: tone audible within 0.3 s (%.1f dBFS)", db(rms(1, a0 + floor(0.05 * rate), a0 + win2))))
  -- B: a source at x = -1 must be louder in the left channel
  if ch >= 2 then
    local b0 = slot(2)
    local l, r = rms(1, b0 + floor(0.1 * rate), b0 + floor(0.9 * rate)), rms(2, b0 + floor(0.1 * rate), b0 + floor(0.9 * rate))
    check(db(l) - db(r) > 6, string.format("pan: left %.1f dBFS vs right %.1f dBFS", db(l), db(r)))
  end
  -- C: 440 Hz at pitch 2 must measure about 880 Hz (zero crossings)
  local c0 = slot(3) + floor(0.05 * rate) -- (the 1.2 s tone lasts 0.6 s at pitch 2)
  local zc = 0
  local n = floor(0.45 * rate)
  for i = c0 + 1, c0 + n do if (mono[i - 1] < 0) ~= (mono[i] < 0) then zc = zc + 1 end end
  local hz = zc / 2 / (n / rate)
  check(abs(hz - 880) < 880 * 0.03, string.format("pitch: measured %.0f Hz, expected about 880", hz))
  -- D: the real engine loop through backend_love is audible
  local d0 = slot(4)
  local dr = rms(1, d0 + floor(0.1 * rate), d0 + floor(0.9 * rate))
  check(db(dr) > -45, string.format("engine loop via backend_love audible (%.1f dBFS)", db(dr)))
end

if #failures > 0 then
  print(#failures .. " check(s) failed")
  os.exit(1)
end
print("all checks passed")
