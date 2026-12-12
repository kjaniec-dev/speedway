-- Browser safety (G3 spike, docs/g3/SPIKES.md): in the love.js build the bulk forms love.audio.stop(), love.audio.stop(a, b),
-- love.audio.play(a, b) and love.audio.pause() throw or do nothing and can stop the main loop for good. The game must only use
-- per-source calls. Scans the sources (needs `find`; skipped where io.popen is unavailable, e.g. inside LÖVE).
return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("browser-safe audio calls", function()
    it("src never calls the bulk love.audio stop/play/pause forms", function()
      if love or not io.popen then return end
      local p = io.popen("find src -name '*.lua'")
      if not p then return end
      local bad = {}
      for path in p:lines() do
        local f = io.open(path, "r")
        local n = 0
        for line in f:lines() do
          n = n + 1
          local code = line:gsub("%-%-.*$", "")
          if code:find("audio%s*%.%s*stop") or code:find("audio%s*%.%s*play") or code:find("audio%s*%.%s*pause") then
            bad[#bad + 1] = path .. ":" .. n .. ": " .. line
          end
        end
        f:close()
      end
      p:close()
      expect.eq(#bad, 0, table.concat(bad, "\n"))
    end)
  end)
end
