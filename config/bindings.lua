-- Default control bindings. Every essential action uses only a digital joystick and
-- two buttons (A, B). Keyboard names are LÖVE KeyConstants; gamepad names are LÖVE
-- GamepadButtons. Arcade encoders usually appear as a keyboard (use `keys`) or as a
-- HID gamepad (use `gamepad`).
return {
  players = {
    { -- Player 1
      keys = {
        left = { "left" }, right = { "right" }, up = { "up" }, down = { "down" },
        a = { "z", "lctrl", "space" }, b = { "x", "lalt", "lshift" },
      },
      gamepad = 1, -- first connected gamepad
    },
    { -- Player 2
      keys = {
        left = { "a" }, right = { "d" }, up = { "w" }, down = { "s" },
        a = { "g" }, b = { "h" },
      },
      gamepad = 2,
    },
  },
  gamepad = {
    left = { "dpleft" }, right = { "dpright" }, up = { "dpup" }, down = { "dpdown" },
    a = { "a" }, b = { "b", "x" },
    stick_threshold = 0.5, -- left stick is read as a digital joystick
  },
}
