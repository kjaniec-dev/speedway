-- Stable, deterministic serialization of plain Lua tables (sorted keys, %.17g numbers).
-- Used for state hashing in determinism tests, replays and saving tuning files.
local M = {}

local fmt, concat, sort = string.format, table.concat, table.sort

local function keyLess(a, b)
  local ta, tb = type(a), type(b)
  if ta ~= tb then return ta < tb end
  return a < b
end

local function num(v)
  if v ~= v then return "0/0" end
  if v == math.huge then return "math.huge" end
  if v == -math.huge then return "-math.huge" end
  if v == math.floor(v) and v > -1e15 and v < 1e15 then return fmt("%d", v) end
  return fmt("%.17g", v)
end

local function dump(v, out, indent, pretty)
  local t = type(v)
  if t == "number" then
    out[#out + 1] = num(v)
  elseif t == "string" then
    out[#out + 1] = fmt("%q", v)
  elseif t == "boolean" or t == "nil" then
    out[#out + 1] = tostring(v)
  elseif t == "table" then
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    sort(keys, keyLess)
    local nl = pretty and ("\n" .. indent .. "  ") or ""
    out[#out + 1] = "{"
    for i, k in ipairs(keys) do
      out[#out + 1] = nl
      if type(k) == "string" and k:match("^[%a_][%w_]*$") then
        out[#out + 1] = k
      else
        out[#out + 1] = "["
        dump(k, out, indent, false)
        out[#out + 1] = "]"
      end
      out[#out + 1] = pretty and " = " or "="
      dump(v[k], out, indent .. "  ", pretty)
      if i < #keys or pretty then out[#out + 1] = "," end
    end
    if pretty and #keys > 0 then out[#out + 1] = "\n" .. indent end
    out[#out + 1] = "}"
  else
    error("cannot serialize value of type " .. t)
  end
end

function M.dump(v, pretty)
  local out = {}
  dump(v, out, "", pretty)
  return concat(out)
end

-- Cheap 32-bit-ish rolling hash (pure arithmetic, Lua 5.1 safe).
function M.hash(str)
  local h = 5381
  for i = 1, #str do
    h = (h * 33 + str:byte(i)) % 4294967296
  end
  return fmt("%08x", h)
end

return M
