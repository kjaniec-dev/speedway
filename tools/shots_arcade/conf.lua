-- luacheck: globals love
function love.conf(t)
  t.identity = "speedway-shots"
  t.version = "11.5"
  t.console = false
  t.window.title = "Speedway arcade shots"
  t.window.width = 640
  t.window.height = 512
  t.window.vsync = 0
  t.modules.audio = false
  t.modules.sound = false
  t.modules.physics = false
  t.modules.video = false
  t.modules.joystick = false
end
