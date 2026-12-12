-- Measures the tempo of a baked music file from its onset envelope (autocorrelation), as an objective check that the
-- rendered loops sit on the stated 130 BPM grid. Usage: luajit tools/audio/tempo_check.lua [file.wav ...]
package.path = "./?.lua;" .. package.path
local DSP = require("tools.audio.lib.dsp")
local Wav = require("tools.audio.lib.wav")

local files = #arg > 0 and arg or {
  "assets/audio/music/music_title.wav", "assets/audio/music/music_attract.wav", "assets/audio/music/music_race.wav",
}

for _, path in ipairs(files) do
  local s, rate = Wav.read(path)
  local hop = math.floor(rate * 0.005)
  local env, prev = {}, 0
  for i = 1, #s - hop, hop do
    local e = DSP.rms(s, i, i + hop - 1)
    env[#env + 1] = math.max(0, e - prev) -- positive energy flux = onsets
    prev = e
  end
  local best, bestLag = -1, 0
  for lag = math.floor(0.3 / 0.005), math.floor(1.0 / 0.005) do
    local acc = 0
    for i = 1, #env - lag do acc = acc + env[i] * env[i + lag] end
    acc = acc / (#env - lag)
    if acc > best then best, bestLag = acc, lag end
  end
  local period = bestLag * 0.005
  local beat = 60 / 130
  local k = period / beat
  print(string.format("%-24s strongest onset pulse %.3f s = %.2f beats of 130 BPM (%.3f s); off by %.1f%% from a whole number of beats",
    path:match("[^/]+$"), period, k, beat, math.abs(k - math.floor(k + 0.5)) / k * 100))
end
