-- Default control bindings for up to four local players. Every essential action uses only
-- a digital joystick and two buttons (A, B). Keyboard names are LÖVE KeyConstants; gamepad
-- names are LÖVE GamepadButtons. `gamepad = n` means "the n-th gamepad that was
-- connected": the assignment is remembered per player, so unplugging one pad never
-- shifts the others. Arcade encoders usually appear as a keyboard (use `keys`) or as a
-- HID gamepad (use `gamepad`).
--
-- No key may appear twice (tests/test_input.lua checks it). Note that many keyboards
-- cannot report every combination of simultaneous keys ("ghosting"): that is a hardware
-- limit, not a game bug. Use gamepads for 3-4 players.
return {
  players = {
    { -- Player 1: arrows + Z / X
      keys = {
        left = { "left" }, right = { "right" }, up = { "up" }, down = { "down" },
        a = { "z", "lctrl", "space" }, b = { "x", "lalt", "lshift" },
      },
      gamepad = 1,
    },
    { -- Player 2: WASD + G / H
      keys = {
        left = { "a" }, right = { "d" }, up = { "w" }, down = { "s" },
        a = { "g" }, b = { "h" },
      },
      gamepad = 2,
    },
    { -- Player 3: IJKL + N / M
      keys = {
        left = { "j" }, right = { "l" }, up = { "i" }, down = { "k" },
        a = { "n" }, b = { "m" },
      },
      gamepad = 3,
    },
    { -- Player 4: numpad (or the fourth gamepad)
      keys = {
        left = { "kp4" }, right = { "kp6" }, up = { "kp8" }, down = { "kp5" },
        a = { "kp1" }, b = { "kp2" },
      },
      gamepad = 4,
    },
  },
  gamepad = {
    left = { "dpleft" }, right = { "dpright" }, up = { "dpup" }, down = { "dpdown" },
    a = { "a" }, b = { "b", "x" },
    stick_threshold = 0.5, -- left stick is read as a digital joystick
  },
}
