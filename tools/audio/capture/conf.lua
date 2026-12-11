-- luacheck: globals love
-- LÖVE configuration of the audio capture game (copied next to main.lua by run.sh): no window, no graphics.
function love.conf(t)
  t.identity = "speedway-audiocapture"
  t.version = "11.5"
  t.console = false
  t.window = nil
  for _, m in ipairs({ "graphics", "window", "joystick", "touch", "video", "thread", "physics", "font", "image", "mouse", "keyboard" }) do
    t.modules[m] = false
  end
end
