-- luacheck: globals love
function love.conf(t)
  t.identity = "speedway-oggcheck"
  t.version = "11.5"
  t.modules.window = false
  t.modules.graphics = false
  t.modules.physics = false
  t.modules.video = false
  t.modules.joystick = false
end
