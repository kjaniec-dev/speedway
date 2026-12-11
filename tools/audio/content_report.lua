-- Prints the measured properties of the baked sfx / crowd / music files: duration, peak, RMS, crest, spectrum balance
-- (dB relative to the file's total level) and, for loops, the seam metrics. Run from the repo root:
--   luajit tools/audio/content_report.lua [sfx|crowd|music|all]
package.path = "./?.lua;" .. package.path
local Catalog = require("src.audio.catalog")
local DSP = require("tools.audio.lib.dsp")
local M = require("tools.audio.synth.metrics")

local which = arg[1] or "all"
local total = {}
print(("%-26s %6s %6s %6s %5s | %5s %5s %5s %5s %5s | %s"):format("id", "sec", "peak", "rms", "crest", "<200", "-800",
  "-3k", "-8k", ">8k", "loop seam (step ratio, level jump dB)"))
for _, f in ipairs(Catalog.allFiles()) do
  if f.group ~= "engine" and (which == "all" or which == f.group) then
    local path = "assets/audio/" .. f.group .. "/" .. f.id .. ".wav"
    local s, rate = M.readFile(path)
    if s then
      local b = M.bands(s, rate, rate * 12)
      local cue = Catalog.byId[f.cue]
      local seam = ""
      if cue.loop then
        local sm = M.seam(s, rate)
        seam = ("%.2f, %+.1f"):format(sm.stepRatio, sm.levelJumpDb)
      end
      print(("%-26s %6.2f %6.1f %6.1f %5.1f | %5.0f %5.0f %5.0f %5.0f %5.0f | %s"):format(f.id, #s / rate,
        DSP.db(DSP.peak(s)), DSP.db(DSP.rms(s)), M.crest(s), b.low, b.lowmid, b.mid, b.high, b.air, seam))
      total[f.group] = (total[f.group] or 0) + #s * 2 + 44
    else
      print(("%-26s MISSING"):format(f.id))
    end
  end
end
for g, bytes in pairs(total) do print(("%-7s %9d bytes  %.2f MiB"):format(g, bytes, bytes / 1048576)) end
