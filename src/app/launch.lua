-- Command line handling (pure Lua 5.1, no LÖVE). Two jobs:
--   * parse the arguments after the game folder into a table;
--   * on a production build (config/build.lua: allow_dev = false) drop every developer-only argument, so the packaged
--     arcade machine cannot reach test, smoke, capture or tuning tools by any command line.
-- "Direct launch" (a race started straight from the command line, the G1/G2 behaviour that the smoke tests, capture
-- tools and simulations use) exists only on a development build; plain `love .` and every production start run the
-- arcade loop (src/arcade).
local Launch = {}

-- Arguments that only make sense on a development build.
Launch.DEV_ONLY = {
  dev = true, test = true, filter = true, practice = true, autopilot = true, track = true, slide = true,
  smoke = true, behaviour = true, rounds = true, perf = true, seq = true, seqstep = true, seqdir = true,
  shot = true, ffwd = true, stop = true, fallat = true, window = true, clean = true, arcade_scale = true,
  audiotest = true, noshake = true,
}

-- Arguments that start a race directly (instead of the arcade loop) on a development build.
Launch.DIRECT = {
  humans = true, heats = true, profile = true, difficulty = true, tiebreak = true, seed = true, practice = true,
  smoke = true, ffwd = true, stop = true, fallat = true, perf = true, seq = true, shot = true, test = true,
}

-- Display options every build accepts (the operator may want them): res, scale, look, fullscreen.
Launch.OPERATOR = { res = true, scale = true, look = true, fullscreen = true }

function Launch.parse(list)
  local out = {}
  for _, a in ipairs(list or {}) do
    local k, v = a:match("^%-%-([%w_]+)=(.*)$")
    if k then
      out[k] = v
    else
      k = a:match("^%-%-([%w_]+)$")
      if k then out[k] = true end
    end
  end
  return out
end

-- Returns the arguments the build honours. Production: only OPERATOR keys survive.
function Launch.sanitize(args, allowDev)
  if allowDev then return args end
  local out = {}
  for k, v in pairs(args) do
    if Launch.OPERATOR[k] then out[k] = v end
  end
  return out
end

-- true when the (sanitized) arguments ask for a race straight away instead of the arcade loop
function Launch.isDirect(args, allowDev)
  if not allowDev then return false end
  if args.arcade then return false end
  for k in pairs(args) do
    if Launch.DIRECT[k] then return true end
  end
  return false
end

return Launch
