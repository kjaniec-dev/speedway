-- fs adapter over love.filesystem (the save directory of identity "speedway", conf.lua) for src/store/*.
-- The store never touches LÖVE itself; every call is made through pcall by the store.
local fs = {}

function fs.read(path)
  local data = love.filesystem.read(path) -- string, or nil + message when missing / unreadable
  return data
end

function fs.write(path, text)
  return love.filesystem.write(path, text) -- true | false, message
end

function fs.exists(path)
  return love.filesystem.getInfo(path, "file") ~= nil
end

function fs.remove(path) return love.filesystem.remove(path) end

return fs
