-- Real audio backend on top of love.audio / love.timer (the only audio file that touches LÖVE).
--
--   local backend = require("src.audio.backend_love").new(love)
--
-- Implements the backend interface of docs/g3/CONTRACTS.md section 2.1. The sources it returns ARE LÖVE Source
-- objects (clone, play, stop, pause, isPlaying, setVolume, setPitch, setLooping, seek, tell, getDuration, setPosition,
-- setRelative all exist with these names), so no wrapper object is created per call. All sources of this game are
-- mono, so positional panning works; distance attenuation is switched off (rolloff 0) so a source's position only
-- pans it.
local BackendLove = {}

function BackendLove.new(lv)
  lv = lv or love
  local b = { lv = lv, loadErrors = 0 }

  -- kind: "static" (decoded into memory, clonable) | "stream" (long music)
  function b.load(path, kind)
    local ok, src = pcall(lv.audio.newSource, path, kind or "static")
    if not ok or not src then
      b.loadErrors = b.loadErrors + 1
      b.lastError = tostring(src)
      return nil
    end
    pcall(src.setRolloff, src, 0)
    return src
  end

  function b.master(v)
    lv.audio.setVolume(v)
  end

  function b.now()
    return lv.timer.getTime()
  end

  return b
end

return BackendLove
