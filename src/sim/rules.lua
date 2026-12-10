-- Merges the race rule defaults (config/rules.lua) with a profile's overrides.
-- Unknown sections or keys are an error, so a typo in a profile cannot silently
-- disable a rule. Pure Lua 5.1.
local Rules = {}

local function copy(t)
  local o = {}
  for k, v in pairs(t) do o[k] = type(v) == "table" and copy(v) or v end
  return o
end

local function apply(dst, src, path)
  for k, v in pairs(src) do
    local where = path .. k
    if dst[k] == nil and not (dst[k] == nil and Rules.NILABLE[where]) then
      error("unknown rule '" .. where .. "'", 3)
    end
    if type(v) == "table" and type(dst[k]) == "table" and not Rules.LISTS[where] then
      apply(dst[k], v, where .. ".")
    else
      dst[k] = type(v) == "table" and copy(v) or v
    end
  end
end

-- keys whose default is nil (so they cannot be discovered from the defaults) and list values
Rules.NILABLE = { ["start.auto_release"] = true }
Rules.LISTS = { scoring = true }

function Rules.build(profile, overrides)
  local r = copy(require("config.rules"))
  if profile and profile.rules then apply(r, profile.rules, "") end
  if overrides then apply(r, overrides, "") end
  r.profile = profile and profile.id or "default"
  return r
end

return Rules
