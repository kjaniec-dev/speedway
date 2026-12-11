-- Minimal RIFF/WAVE reader and writer: 16-bit PCM mono (what the game ships). Pure Lua 5.1, no
-- dependencies. Samples in memory are arrays of floats in [-1, 1].
local Wav = {}

local floor = math.floor

local function u16(n) return string.char(n % 256, floor(n / 256) % 256) end
local function u32(n) return string.char(n % 256, floor(n / 256) % 256, floor(n / 65536) % 256, floor(n / 16777216) % 256) end

-- Encode float samples as a 16-bit mono WAV file image (string). Values outside [-1, 1] are clipped.
function Wav.encode(samples, rate)
  local n = #samples
  local parts, chunk = {}, {}
  for i = 1, n do
    local v = samples[i]
    if v > 1 then v = 1 elseif v < -1 then v = -1 end
    local q = floor(v * 32767 + (v >= 0 and 0.5 or -0.5))
    if q < 0 then q = q + 65536 end
    chunk[#chunk + 1] = string.char(q % 256, floor(q / 256))
    if #chunk >= 4096 then parts[#parts + 1] = table.concat(chunk); chunk = {} end
  end
  parts[#parts + 1] = table.concat(chunk)
  local data = table.concat(parts)
  local header = "RIFF" .. u32(36 + #data) .. "WAVE" .. "fmt " .. u32(16) .. u16(1) .. u16(1) .. u32(rate)
    .. u32(rate * 2) .. u16(2) .. u16(16) .. "data" .. u32(#data)
  return header .. data
end

function Wav.write(path, samples, rate)
  local f = assert(io.open(path, "wb"))
  f:write(Wav.encode(samples, rate))
  f:close()
end

local function r16(s, i) local a, b = s:byte(i, i + 1); return a + b * 256 end
local function r32(s, i) local a, b, c, d = s:byte(i, i + 3); return a + b * 256 + c * 65536 + d * 16777216 end

-- Decode a WAV image (16-bit PCM, mono or stereo: stereo is averaged). Returns samples, rate, channels.
function Wav.decode(s)
  assert(s:sub(1, 4) == "RIFF" and s:sub(9, 12) == "WAVE", "not a RIFF/WAVE file")
  local pos, rate, ch, bits = 13, nil, nil, nil
  while pos + 8 <= #s + 1 do
    local id, size = s:sub(pos, pos + 3), r32(s, pos + 4)
    if id == "fmt " then
      assert(r16(s, pos + 8) == 1, "only PCM is supported")
      ch, rate, bits = r16(s, pos + 10), r32(s, pos + 12), r16(s, pos + 22)
      assert(bits == 16, "only 16-bit is supported")
    elseif id == "data" then
      assert(rate, "data before fmt")
      local out, n = {}, 0
      local stop = math.min(#s, pos + 7 + size)
      local i = pos + 8
      while i + 2 * ch - 1 <= stop do
        local acc = 0
        for c = 0, ch - 1 do
          local v = r16(s, i + 2 * c)
          if v >= 32768 then v = v - 65536 end
          acc = acc + v / 32768
        end
        n = n + 1
        out[n] = acc / ch
        i = i + 2 * ch
      end
      return out, rate, ch
    end
    pos = pos + 8 + size + (size % 2)
  end
  error("no data chunk")
end

function Wav.read(path)
  local f = assert(io.open(path, "rb"))
  local s = f:read("*a")
  f:close()
  return Wav.decode(s)
end

return Wav
