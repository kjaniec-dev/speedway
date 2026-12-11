-- Strict text container for saved data (records, settings). Pure Lua 5.1, no LÖVE.
--
--   SPEEDWAY-DATA <kind> <version>
--   <token> <token> ...          one row per line, single-space separated printable ASCII
--   crc 1A2B3C4D                 CRC-32 (uppercase hex) of everything above it, "\n" normalised
--
-- The decoder never evaluates anything: it only splits strings. It never throws on any input (a
-- non-string is just "not a document"). What a row means is decided by the caller (records.lua,
-- settings.lua); this module only guarantees the container: header, charset, size limits, checksum.
local Codec = {}

Codec.MAGIC = "SPEEDWAY-DATA"
Codec.MAX_BYTES = 262144 -- a saved file larger than this is treated as garbage
Codec.MAX_ROWS = 4096
Codec.MAX_VERSION = 9999

local floor, fmt, byte = math.floor, string.format, string.byte

-- CRC-32 (IEEE, as zlib) with arithmetic only: Lua 5.1 has no bit operators ------------------

local XB -- byte xor table, index a * 256 + b (built on first use from a nibble table)
local CRC_T

local function init()
  if XB then return end
  local nib = {}
  for a = 0, 15 do
    nib[a] = {}
    for b = 0, 15 do
      local r, bitv, x, y = 0, 1, a, b
      for _ = 1, 4 do
        if x % 2 ~= y % 2 then r = r + bitv end
        x, y, bitv = floor(x / 2), floor(y / 2), bitv * 2
      end
      nib[a][b] = r
    end
  end
  XB = {}
  for a = 0, 255 do
    local al = a % 16
    local ah = (a - al) / 16
    for b = 0, 255 do
      local bl = b % 16
      XB[a * 256 + b] = nib[al][bl] + 16 * nib[ah][(b - bl) / 16]
    end
  end
end

-- xor of two numbers in 0 .. 2^32-1
local function xor32(a, b)
  local a0, b0 = a % 256, b % 256
  a, b = (a - a0) / 256, (b - b0) / 256
  local a1, b1 = a % 256, b % 256
  a, b = (a - a1) / 256, (b - b1) / 256
  local a2, b2 = a % 256, b % 256
  a, b = (a - a2) / 256, (b - b2) / 256
  return XB[a0 * 256 + b0] + XB[a1 * 256 + b1] * 256 + XB[a2 * 256 + b2] * 65536 + XB[a * 256 + b] * 16777216
end

local function crcTable()
  if CRC_T then return CRC_T end
  init()
  CRC_T = {}
  for n = 0, 255 do
    local c = n
    for _ = 1, 8 do
      if c % 2 == 1 then c = xor32(floor(c / 2), 0xEDB88320) else c = floor(c / 2) end
    end
    CRC_T[n] = c
  end
  return CRC_T
end

-- CRC-32 of a string as a number 0 .. 2^32-1.
function Codec.crc32(s)
  local t = crcTable()
  local c = 0xFFFFFFFF
  for i = 1, #s do
    local lo = c % 256
    c = xor32(t[XB[lo * 256 + byte(s, i)]], (c - lo) / 256)
  end
  return 0xFFFFFFFF - c -- xor with all ones is the complement
end

function Codec.crcHex(s)
  return fmt("%08X", Codec.crc32(s))
end

-- Writer --------------------------------------------------------------------------------------

local function badToken(s)
  return s == "" or s:find("[^\33-\126]") ~= nil
end

-- rows = list of token lists (strings or numbers). Returns text, or nil + reason.
function Codec.encode(kind, version, rows)
  if type(kind) ~= "string" or not kind:match("^[a-z]+$") then return nil, "kind" end
  if type(version) ~= "number" or version < 1 or version > Codec.MAX_VERSION or version ~= floor(version) then
    return nil, "version"
  end
  local out = { Codec.MAGIC .. " " .. kind .. " " .. fmt("%d", version) }
  for _, row in ipairs(rows) do
    local toks = {}
    for i, v in ipairs(row) do
      local s = type(v) == "number" and fmt("%d", v) or tostring(v)
      if type(v) == "number" and v ~= floor(v) then return nil, "non-integer number" end
      if badToken(s) then return nil, "bad token" end
      toks[i] = s
    end
    if #toks == 0 or toks[1] == "crc" then return nil, "bad row" end
    out[#out + 1] = table.concat(toks, " ")
  end
  local body = table.concat(out, "\n") .. "\n"
  return body .. "crc " .. Codec.crcHex(body) .. "\n"
end

-- Reader ----------------------------------------------------------------------------------------

-- Returns a document { kind, version, rows = { {tok, tok, ...}, ... }, crc = "ok" | "bad" | "missing" }
-- or nil, reason when the text is not a SPEEDWAY-DATA container at all. The checksum is reported,
-- not enforced: the caller decides (a newer-version file is read best-effort without it).
function Codec.decode(text)
  if type(text) ~= "string" then return nil, "not a string" end
  if #text > Codec.MAX_BYTES then return nil, "too big" end
  if text:find("[^\n\r\32-\126]") then return nil, "charset" end
  text = text:gsub("\r", "")
  local lines = {}
  for line in (text .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = line end
  while #lines > 0 and lines[#lines] == "" do lines[#lines] = nil end
  if #lines == 0 then return nil, "empty" end
  local kind, ver = lines[1]:match("^" .. Codec.MAGIC:gsub("%-", "%%-") .. " ([a-z]+) (%d+)$")
  if not kind or #ver > 4 then return nil, "header" end
  local version = tonumber(ver)
  if version < 1 or version > Codec.MAX_VERSION then return nil, "header" end

  local last = #lines
  local crc = "missing"
  local want = lines[last]:match("^crc (%S+)$")
  if want then
    last = last - 1
    local body = table.concat(lines, "\n", 1, last) .. "\n"
    crc = (want:match("^%x%x%x%x%x%x%x%x$") and want == Codec.crcHex(body)) and "ok" or "bad"
  end
  local rows = {}
  for i = 2, last do
    local line = lines[i]
    if line ~= "" then
      if #rows >= Codec.MAX_ROWS then return nil, "too many rows" end
      local toks = {}
      for tok in line:gmatch("%S+") do toks[#toks + 1] = tok end
      if toks[1] ~= "crc" then rows[#rows + 1] = toks end
    end
  end
  return { kind = kind, version = version, rows = rows, crc = crc }
end

return Codec
