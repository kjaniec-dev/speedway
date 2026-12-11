-- luacheck: globals love
function love.conf(t)
  t.identity = "speedway-audiospike"
  t.version = "11.5"
  t.window.title = "Speedway audio spike"
  t.window.width = 480
  t.window.height = 240
  t.window.vsync = 1
  t.modules.physics = false
  t.modules.video = false
  t.modules.joystick = false
end
