-- Window scaling maths (src/platform/screen.lua): integer and fit modes, letterbox offsets.
local Screen = require("src.platform.screen")

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("screen scaling", function()
    it("integer mode uses whole scale factors once the window is large enough", function()
      expect.eq(Screen.scaleFor(640, 512, 640, 512, "integer"), 1)
      expect.eq(Screen.scaleFor(1280, 1024, 640, 512, "integer"), 2)
      expect.eq(Screen.scaleFor(1900, 1000, 640, 512, "integer"), 1) -- height limits it
      expect.eq(Screen.scaleFor(1919, 1079, 512, 384, "integer"), 2)
    end)

    it("integer mode shrinks fractionally only when the window is smaller than the logical size", function()
      local s = Screen.scaleFor(500, 400, 640, 512, "integer")
      expect.truthy(s < 1 and s > 0.7, "scale " .. s)
    end)

    it("fit mode is the largest aspect-correct scale and may be fractional", function()
      local s = Screen.scaleFor(1000, 700, 640, 512, "fit")
      expect.near(s, 700 / 512, 1e-9)
      expect.near(Screen.scaleFor(1920, 1080, 640, 512, "fit"), 1080 / 512, 1e-9)
      expect.near(Screen.scaleFor(1280, 1024, 640, 512, "fit"), 2, 1e-9)
    end)

    it("the scaled image always fits the window and is centred with whole-pixel offsets", function()
      for _, mode in ipairs({ "integer", "fit" }) do
        for _, size in ipairs({ { 640, 512 }, { 512, 384 } }) do
          for _, win in ipairs({ { 800, 600 }, { 1366, 768 }, { 1920, 1080 }, { 2560, 1440 }, { 700, 560 } }) do
            local s = Screen.scaleFor(win[1], win[2], size[1], size[2], mode)
            expect.truthy(size[1] * s <= win[1] + 1e-6 and size[2] * s <= win[2] + 1e-6, "fits")
            local ox, oy = Screen.offsetFor(win[1], win[2], size[1], size[2], s)
            expect.eq(ox, math.floor(ox))
            expect.eq(oy, math.floor(oy))
            expect.truthy(ox >= 0 and oy >= 0, "non-negative offsets")
          end
        end
      end
    end)
  end)
end
