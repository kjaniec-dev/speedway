-- Minimal PNG writer (RGBA, 8 bit, stored/uncompressed deflate). Pure Lua 5.1, no dependencies.
-- Used only by the offline art tools; files are recompressed with ImageMagick when available.
local PNG = {}

-- LuaJIT's bit library (the tools run on LuaJIT) keeps this short and fast.
local bit = require("bit")
local band, bxor, rshift = bit.band, bit.bxor, bit.rshift

local function makeCrcTable()
  local t = {}
  for i = 0, 255 do
    local c = i
    for _ = 1, 8 do
      if band(c, 1) == 1 then c = bxor(rshift(c, 1), 0xEDB88320) else c = rshift(c, 1) end
    end
    t[i] = c
  end
  return t
end

local CRC = makeCrcTable()

local function crc(str)
  local c = 0xFFFFFFFF
  for i = 1, #str do
    c = bxor(rshift(c, 8), CRC[band(bxor(c, str:byte(i)), 0xFF)])
  end
  return bxor(c, 0xFFFFFFFF) % 4294967296
end

local function u32(n)
  n = n % 4294967296
  return string.char(rshift(n, 24) % 256, rshift(n, 16) % 256, rshift(n, 8) % 256, n % 256)
end

local function adler32(str)
  local a, b = 1, 0
  for i = 1, #str do
    a = (a + str:byte(i)) % 65521
    b = (b + a) % 65521
  end
  return b * 65536 + a
end

local function chunk(kind, data)
  return u32(#data) .. kind .. data .. u32(crc(kind .. data))
end

-- rgba: flat array of w*h*4 numbers 0..255 (row major, top row first)
function PNG.encode(w, h, rgba)
  local rows = {}
  for y = 0, h - 1 do
    local row = { "\0" } -- filter type 0
    local base = y * w * 4
    local buf = {}
    for i = 1, w * 4 do buf[i] = rgba[base + i] end
    for i = 1, w * 4, 4096 do
      row[#row + 1] = string.char(unpack(buf, i, math.min(i + 4095, w * 4)))
    end
    rows[#rows + 1] = table.concat(row)
  end
  local raw = table.concat(rows)
  -- zlib stream with stored blocks
  local out = { "\120\1" }
  local pos, n = 1, #raw
  while pos <= n do
    local len = math.min(65535, n - pos + 1)
    local final = (pos + len > n) and 1 or 0
    out[#out + 1] = string.char(final, len % 256, rshift(len, 8), (65535 - len) % 256, rshift(65535 - len, 8))
    out[#out + 1] = raw:sub(pos, pos + len - 1)
    pos = pos + len
  end
  out[#out + 1] = u32(adler32(raw))
  local ihdr = u32(w) .. u32(h) .. "\8\6\0\0\0"
  return "\137PNG\r\n\26\n" .. chunk("IHDR", ihdr) .. chunk("IDAT", table.concat(out)) .. chunk("IEND", "")
end

function PNG.write(path, w, h, rgba)
  local f = assert(io.open(path, "wb"))
  f:write(PNG.encode(w, h, rgba))
  f:close()
  -- optional lossless recompression (stored deflate is large)
  if os.execute("command -v convert >/dev/null 2>&1") == 0 then
    os.execute(("convert '%s' -define png:compression-level=9 -define png:exclude-chunk=all 'PNG32:%s' >/dev/null 2>&1"):format(path, path))
  end
end

return PNG
