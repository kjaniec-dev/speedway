-- Builds the flat handling parameter table: defaults <- profile <- overrides.
-- Pure Lua 5.1.
local Params = {}

local SLIDE_MODES = { natural = true, assisted = true, hybrid = true }
Params.SLIDE_MODES = { "hybrid", "natural", "assisted" }

function Params.spec()
  return require("config.handling")
end

function Params.loadProfile(id)
  return require("config.profiles." .. id)
end

-- profile: table from config/profiles; overrides: optional flat table.
function Params.build(profile, overrides)
  local p = {}
  for _, e in ipairs(Params.spec()) do p[e[1]] = e[2] end
  local function apply(t)
    if not t then return end
    for k, v in pairs(t) do
      if k == "slide_mode" then
        assert(SLIDE_MODES[v], "unknown slide_mode " .. tostring(v))
        p.slide_mode = v
      else
        assert(p[k] ~= nil, "unknown handling parameter '" .. tostring(k) .. "'")
        p[k] = v
      end
    end
  end
  p.slide_mode = "hybrid"
  if profile then
    if profile.slide_mode then apply({ slide_mode = profile.slide_mode }) end
    apply(profile.handling)
  end
  apply(overrides)
  p.profile = profile and profile.id or "default"
  return p
end

return Params
