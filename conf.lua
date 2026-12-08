function love.conf(t)
  t.identity = "speedway"
  t.version = "11.5"
  t.console = false
  t.window.title = "Speedway"
  t.window.width = 640
  t.window.height = 512
  t.window.resizable = true
  t.window.minwidth = 320
  t.window.minheight = 256
  t.window.vsync = 1
  t.window.highdpi = true
  t.modules.physics = false -- custom physics; keeps the web build smaller
  t.modules.video = false
end
