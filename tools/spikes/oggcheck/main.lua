-- luacheck: globals love
-- Decodes an Ogg Vorbis file with LÖVE and compares it with the WAV it was made from.
--   love tools/spikes/oggcheck <file.ogg> <file.wav>      (paths are read with io.open)
-- Prints: decoded rate/channels/frames and, after aligning by the best lag within +-2048 samples, the RMS of the
-- original, the RMS of the difference (SNR) and the peaks.
local function slurp(path)
  local f = assert(io.open(path, "rb"))
  local s = f:read("*a")
  f:close()
  return s
end

local function samplesOf(sd)
  local t = {}
  for i = 0, sd:getSampleCount() - 1 do t[i + 1] = sd:getSample(i) end
  return t
end

function love.load(arg)
  local ogg, wav = arg[1], arg[2]
  local a = love.sound.newSoundData(love.filesystem.newFileData(slurp(ogg), "x.ogg"))
  local b = love.sound.newSoundData(love.filesystem.newFileData(slurp(wav), "x.wav"))
  print(("ogg: %d Hz, %d ch, %d bit, %d samples (%.3f s)"):format(a:getSampleRate(), a:getChannelCount(), a:getBitDepth(),
    a:getSampleCount(), a:getDuration()))
  print(("wav: %d Hz, %d ch, %d bit, %d samples (%.3f s)"):format(b:getSampleRate(), b:getChannelCount(), b:getBitDepth(),
    b:getSampleCount(), b:getDuration()))
  local x, y = samplesOf(a), samplesOf(b)
  local n = math.min(#x, #y)
  local bestLag, bestErr = 0, math.huge
  for lag = -2048, 2048 do
    local e, c = 0, 0
    for i = 1 + math.max(0, -lag), math.min(n - math.max(0, lag), 6000 + math.max(0, -lag)) do
      local d = x[i + lag] - y[i]
      e = e + d * d
      c = c + 1
    end
    e = e / math.max(1, c)
    if e < bestErr then bestErr, bestLag = e, lag end
  end
  local e, c, px, py, sy = 0, 0, 0, 0, 0
  for i = 1 + math.max(0, -bestLag), n - math.max(0, bestLag) do
    local d = x[i + bestLag] - y[i]
    e = e + d * d
    sy = sy + y[i] * y[i]
    c = c + 1
    if math.abs(x[i + bestLag]) > px then px = math.abs(x[i + bestLag]) end
    if math.abs(y[i]) > py then py = math.abs(y[i]) end
  end
  local ry, re = math.sqrt(sy / c), math.sqrt(e / c)
  print(("best lag %d samples; RMS original %.5f; RMS error %.5f; SNR %.1f dB; peak ogg %.4f wav %.4f"):format(
    bestLag, ry, re, 20 * math.log(ry / math.max(re, 1e-12), 10), px, py))
  love.event.quit()
end
