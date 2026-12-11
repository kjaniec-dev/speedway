-- Practice scene (the G0 driving prototype): one rider on one track, fixed-timestep
-- simulation, interpolated rendering, lap timing, optional dev tools. `love . --practice`.
local World = require("src.sim.world")
local Params = require("src.sim.params")
local Bike = require("src.sim.bike")
local Actions = require("src.input.actions")
local Devices = require("src.input.devices")
local LineBot = require("src.ai.linebot")
local Layout = require("src.render.layout")
local Stadium = require("src.render.stadium")
local Bikes = require("src.render.bikes")
local Effects = require("src.render.effects")
local Hud = require("src.render.hud")
local Post = require("src.render.post")
local Screen = require("src.platform.screen")
local serialize = require("src.core.serialize")

local Game = {}
Game.__index = Game
Game.isPractice = true

local MAX_FRAME = 0.25

-- opts: track, profile, dev, res, slideMode, autopilot, seed
function Game.new(opts)
  local self = setmetatable({}, Game)
  self.opts = opts
  self.dev = opts.dev
  self.trackId = opts.track or "classic"
  self.trackDef = require("tracks." .. self.trackId)
  self.speedScale = self.trackDef.display_speed_scale or 1.8
  self.profileIds = { "arcade", "simulation" }
  self.timeScale = 1
  self.paused = false
  self.stepOnce = false
  self.autopilot = opts.autopilot or false
  self.postEnabled = true
  self.heartbeat = love.system.getOS() == "Web" -- console log for the browser smoke test
  self.acc = 0
  self:setProfile(opts.profile or "arcade", opts.slideMode)
  self:setResolution(opts.res or "640x512")
  self:reset()
  return self
end

function Game:setProfile(id, slideMode)
  self.profile = Params.loadProfile(id)
  local overrides
  if self.dev then
    overrides = require("src.dev.tuning").load(id)
  end
  self.baseParams = Params.build(self.profile)
  local params = Params.build(self.profile, overrides)
  if slideMode then params.slide_mode = slideMode end
  self.params = params
  if self.world then self.world.params = params end
end

function Game:setResolution(res)
  Screen.init(res)
  if not love.window.getFullscreen() then Screen.fitWindow() end
  self.res = res
  self.trackBuilt = self.trackBuilt or require("src.sim.track").build(self.trackDef)
  self.layout = Layout.fit(self.trackBuilt.bounds, res)
  Bikes.setResolution(res)
  self:rebuildCanvases()
  self.post = Post.load(Screen.w, Screen.h)
end

-- Canvases can be cleared when the window mode changes, so static art is rebuilt.
function Game:rebuildCanvases()
  local art = Stadium.build(self.trackBuilt, self.layout)
  self.stadium = art.base
  self.effects = Effects.new(self.layout, { dirt = art.dirt, vscale = Bikes.pxPerMetre() / self.layout.ppm })
end

function Game:resized()
  Screen.resize()
  self:rebuildCanvases()
end

function Game:reset()
  self.world = World.new({
    track = self.trackBuilt,
    params = self.params,
    seed = self.opts.seed or 1,
    riders = { { id = "p1", color = "red", u = 0.35 } },
  })
  self.bot = LineBot.new({ u = 0.45 })
  self.recording = {}
  self.acc = 0
  if self.effects then self.effects:clear() end
end

function Game:inputFor(i)
  if i == 1 and self.autopilot then return LineBot.act(self.bot, self.world, 1) end
  return Devices.action(i)
end

function Game:simStep()
  local inputs = { self:inputFor(1) }
  self.recording[#self.recording + 1] = Actions.encode(inputs[1])
  World.step(self.world, inputs)
  self.effects:tick(self.world, World.DT, nil)
end

function Game:update(dt)
  if self.paused then
    if self.stepOnce then
      self.stepOnce = false
      self:simStep()
    end
    self.acc = 0
    return
  end
  self.acc = self.acc + math.min(dt, MAX_FRAME) * self.timeScale
  while self.acc >= World.DT do
    self:simStep()
    self.acc = self.acc - World.DT
  end
  if self.heartbeat and self.world.tick % (World.HZ * 2) == 0 and self.world.tick ~= self.lastBeat then
    self.lastBeat = self.world.tick
    local b = self.world.riders[1].bike
    print(string.format("[speedway] tick=%d speed=%.2f s=%.1f fps=%d", self.world.tick, b.speed, b.s,
      love.timer.getFPS()))
  end
end

function Game:draw()
  local L = self.layout
  local alpha = self.paused and 1 or (self.acc / World.DT)
  Screen.begin()
  love.graphics.setColor(1, 1, 1)
  love.graphics.draw(self.stadium, 0, 0)
  self.effects:drawMarks()
  self.effects:drawDust()
  for i, rider in ipairs(self.world.riders) do
    Bikes.draw(L, rider, i, alpha)
  end
  self.effects:drawAir()
  if self.dev and require("src.dev.overlay").showTelemetry then
    for _, rider in ipairs(self.world.riders) do Bikes.drawVectors(L, rider, alpha) end
  end
  Hud.draw(L, self.world, {
    profileId = self.profile.id, profileName = self.profile.name, speedScale = self.speedScale,
    hint = "<> STEER  A THROTTLE  B SLIDE" .. (self.dev and "   R RESET" or ""),
    banner = self.paused and "PAUSED" or nil,
  })
  Screen.finish(self.postEnabled and self.post or nil)
  if self.dev then require("src.dev.overlay").draw(self) end
end

function Game:cycleProfile()
  local idx = 1
  for i, id in ipairs(self.profileIds) do if id == self.profile.id then idx = i end end
  local nextId = self.profileIds[idx % #self.profileIds + 1]
  self:setProfile(nextId, self.params.slide_mode)
end

function Game:cycleSlideMode()
  local modes = Params.SLIDE_MODES
  local idx = 1
  for i, m in ipairs(modes) do if m == self.params.slide_mode then idx = i end end
  self.params.slide_mode = modes[idx % #modes + 1]
end

function Game:saveReplay()
  local data = {
    version = 1, track = self.trackId, profile = self.profile.id, seed = self.opts.seed or 1,
    params = self.params, inputs = Actions.packStream(self.recording),
    final = serialize.hash(serialize.dump(World.snapshot(self.world))), ticks = self.world.tick,
  }
  love.filesystem.createDirectory("replays")
  local name = "replays/last.lua"
  love.filesystem.write(name, "return " .. serialize.dump(data) .. "\n")
  return love.filesystem.getSaveDirectory() .. "/" .. name
end

function Game:keypressed(key)
  if key == "escape" then love.event.quit() return end
  if key == "f11" or (key == "return" and love.keyboard.isDown("lalt", "ralt")) then
    Screen.toggleFullscreen()
    self:resized()
    return
  end
  if key == "r" then self:reset() return end
  if not self.dev then return end
  local Overlay = require("src.dev.overlay")
  if Overlay.keypressed(self, key) then return end
  if key == "f3" then self.timeScale = (self.timeScale < 1) and 1 or 0.25
  elseif key == "f4" then self.autopilot = not self.autopilot
  elseif key == "f5" then print("tuning saved to " .. require("src.dev.tuning").save(self.profile, self.params))
  elseif key == "f6" then self:cycleProfile()
  elseif key == "f7" then self:cycleSlideMode()
  elseif key == "f8" then
    self:setResolution(self.res == "640x512" and "512x384" or "640x512")
  elseif key == "f9" then print("replay saved to " .. self:saveReplay())
  elseif key == "f10" then self.postEnabled = not self.postEnabled
  elseif key == "p" then self.paused = not self.paused
  elseif key == "." then self.stepOnce = true
  end
end

function Game:gamepadpressed(_, button)
  if button == "back" or button == "start" then self:reset() end
end

-- expose for tooling
Game.Bike = Bike

return Game
