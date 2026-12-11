-- Command line handling and the production gate (G3 D6 / section 9).
local Launch = require("src.app.launch")

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("launch arguments", function()
    it("parses key=value and bare flags", function()
      local a = Launch.parse({ "--heats=8", "--dev", "--res=512x384" })
      expect.eq(a.heats, "8")
      expect.eq(a.dev, true)
      expect.eq(a.res, "512x384")
    end)

    it("production drops every developer-only and direct-launch argument", function()
      local all = {}
      for k in pairs(Launch.DEV_ONLY) do all[#all + 1] = "--" .. k .. "=1" end
      for k in pairs(Launch.DIRECT) do all[#all + 1] = "--" .. k .. "=1" end
      all[#all + 1] = "--res=512x384"
      all[#all + 1] = "--fullscreen"
      local args = Launch.sanitize(Launch.parse(all), false)
      local survivors = {}
      for k in pairs(args) do survivors[#survivors + 1] = k end
      table.sort(survivors)
      expect.eq(table.concat(survivors, ","), "fullscreen,res")
      expect.eq(Launch.isDirect(args, false), false)
    end)

    it("a development build starts a race directly only when asked to", function()
      local function direct(list) return Launch.isDirect(Launch.sanitize(Launch.parse(list), true), true) end
      expect.eq(direct({}), false)
      expect.eq(direct({ "--dev" }), false)
      expect.eq(direct({ "--res=512x384" }), false)
      expect.eq(direct({ "--heats=2" }), true)
      expect.eq(direct({ "--humans=0" }), true)
      expect.eq(direct({ "--smoke=single" }), true)
      expect.eq(direct({ "--heats=2", "--arcade" }), false)
    end)

    it("every direct-launch key is also developer-gated on production", function()
      -- nothing that starts a race from the command line may survive sanitizing
      for k in pairs(Launch.DIRECT) do
        expect.eq(Launch.sanitize({ [k] = "1" }, false)[k], nil, k)
      end
    end)
  end)
end
