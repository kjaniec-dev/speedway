-- Normalized input actions shared by every input source (keyboard, gamepad, arcade
-- joystick, AI, replays and future network adapters). Pure Lua 5.1.
--
-- Raw controls (what a physical device reports, per player):
--   { left, right, up, down, a, b }   booleans
-- Race action (what the simulation consumes, per rider per tick):
--   { steer = -1|0|1, throttle = bool, slide = bool }   steer +1 = left (counterclockwise)
local Actions = {}

function Actions.neutral()
  return { steer = 0, throttle = false, slide = false }
end

function Actions.rawNeutral()
  return { left = false, right = false, up = false, down = false, a = false, b = false }
end

-- Map raw controls to a race action. Opposite directions cancel out.
function Actions.fromRaw(raw)
  local steer = (raw.left and 1 or 0) - (raw.right and 1 or 0)
  return { steer = steer, throttle = raw.a and true or false, slide = raw.b and true or false }
end

-- Compact single-character encoding of an action (for replays / network).
function Actions.encode(a)
  local code = (a.steer + 1) + (a.throttle and 3 or 0) + (a.slide and 6 or 0)
  return string.char(65 + code)
end

function Actions.decode(ch)
  local code = ch:byte() - 65
  local slide = code >= 6
  if slide then code = code - 6 end
  local throttle = code >= 3
  if throttle then code = code - 3 end
  return { steer = code - 1, throttle = throttle, slide = slide }
end

-- Run-length encode a list of encoded characters: "A3B12C" style -> { {ch,count}, ... }
function Actions.packStream(chars)
  local out = {}
  local last, count = nil, 0
  for i = 1, #chars do
    local c = chars[i]
    if c == last then
      count = count + 1
    else
      if last then out[#out + 1] = last .. count end
      last, count = c, 1
    end
  end
  if last then out[#out + 1] = last .. count end
  return table.concat(out, ",")
end

function Actions.unpackStream(str)
  local chars = {}
  for c, n in str:gmatch("(%u)(%d+)") do
    for _ = 1, tonumber(n) do chars[#chars + 1] = c end
  end
  return chars
end

return Actions
