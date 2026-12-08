-- Dev-only: load/save handling overrides per profile in config/tuning_<profile>.lua
-- (git-ignored). Saving writes into the source folder when running from source.
local serialize = require("src.core.serialize")
local Params = require("src.sim.params")

local Tuning = {}

local function path(profileId)
  return "config/tuning_" .. profileId .. ".lua"
end

function Tuning.load(profileId)
  local p = path(profileId)
  if love.filesystem.getInfo(p) then
    local ok, chunk = pcall(love.filesystem.load, p)
    if ok and chunk then
      local ok2, t = pcall(chunk)
      if ok2 and type(t) == "table" then return t end
    end
    print("ignoring unreadable " .. p)
  end
  return nil
end

-- Save the parameters that differ from the profile defaults.
function Tuning.save(profile, params)
  local base = Params.build(profile)
  local diff = {}
  for _, e in ipairs(Params.spec()) do
    local k = e[1]
    if params[k] ~= base[k] then diff[k] = params[k] end
  end
  if params.slide_mode ~= base.slide_mode then diff.slide_mode = params.slide_mode end
  local text = "-- Saved from the dev tuning panel. Overrides config/profiles/" .. profile.id .. ".lua\nreturn "
    .. serialize.dump(diff, true) .. "\n"
  local src = love.filesystem.getSource()
  if love.filesystem.getInfo("main.lua") and not src:match("%.love$") then
    local f = io.open(src .. "/" .. path(profile.id), "w")
    if f then
      f:write(text)
      f:close()
      return src .. "/" .. path(profile.id)
    end
  end
  love.filesystem.createDirectory("config")
  love.filesystem.write(path(profile.id), text)
  return love.filesystem.getSaveDirectory() .. "/" .. path(profile.id)
end

return Tuning
