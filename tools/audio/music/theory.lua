-- Music data helpers: note names, chords and the tiny pattern notations used by the composition files in this
-- directory. Pure Lua 5.1, no randomness.
local T = {}

local PC = { C = 0, D = 2, E = 4, F = 5, G = 7, A = 9, B = 11 }

-- "E5" -> midi 76, "F#4", "Bb3"
function T.midi(name)
  local l, acc, oct = name:match("^([A-G])([#b]?)(%-?%d)$")
  assert(l, "bad note name '" .. tostring(name) .. "'")
  local pc = PC[l] + (acc == "#" and 1 or acc == "b" and -1 or 0)
  return 12 * (tonumber(oct) + 1) + pc
end

function T.freq(m) return 440 * 2 ^ ((m - 69) / 12) end

-- Chord names: root letter, optional #/b, optional "m" (minor) and optional "7" (dominant seventh): "Em", "C", "B7", "F#m".
local QUAL = { [""] = { 0, 4, 7 }, m = { 0, 3, 7 }, ["7"] = { 0, 4, 7, 10 }, m7 = { 0, 3, 7, 10 } }
function T.chord(name)
  local l, acc, q = name:match("^([A-G])([#b]?)(m?7?)$")
  assert(l, "bad chord '" .. tostring(name) .. "'")
  local pc = (PC[l] + (acc == "#" and 1 or acc == "b" and -1 or 0)) % 12
  return { name = name, pc = pc, intervals = assert(QUAL[q], "bad chord quality " .. name) }
end

-- midi note of pitch class `pc` within the octave window starting at `low` (low .. low + 11)
function T.inWindow(pc, low) return low + (pc - low) % 12 end

-- Rhythm / note strings -----------------------------------------------------------------------------------------
-- Melody bar: "E5:3 G5 r:2 B5:4 ..." tokens are note[:steps]; r = rest. Must add up to exactly 16 steps.
function T.parseMelody(bar)
  local out, pos = {}, 0
  for tok in bar:gmatch("%S+") do
    local name, len = tok:match("^([^:]+):?(%d*)$")
    len = (len ~= "" and tonumber(len)) or 1
    if name ~= "r" then out[#out + 1] = { step = pos, len = len, midi = T.midi(name) } end
    pos = pos + len
  end
  assert(pos == 16, "melody bar has " .. pos .. " steps, need 16: " .. bar)
  return out
end

-- Step string: 16 characters (spaces ignored for readability); returns list of { step = 0..15, ch = char } for every
-- character that is not '.' or '-'  plus `len` (steps until the next non-'-' character; '-' sustains, '.' ends)
function T.parseSteps(str)
  local s = str:gsub("%s", "")
  assert(#s == 16, "step pattern needs 16 characters, got " .. #s .. ": " .. str)
  local out = {}
  for i = 1, 16 do
    local ch = s:sub(i, i)
    if ch ~= "." and ch ~= "-" then
      local len = 1
      while i + len <= 16 and s:sub(i + len, i + len) == "-" do len = len + 1 end
      out[#out + 1] = { step = i - 1, ch = ch, len = len }
    end
  end
  return out
end

-- Order string: one character per bar (spaces ignored); '.' = nothing in that bar.
function T.parseOrder(order, bars)
  local s = order:gsub("%s", "")
  assert(#s == bars, ("order has %d bars, need %d: %s"):format(#s, bars, order))
  local out = {}
  for i = 1, bars do out[i] = s:sub(i, i) end
  return out
end

return T
