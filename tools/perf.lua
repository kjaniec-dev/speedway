-- Frame-cost measurement of the real application loop (dev only):
--   xvfb-run -a love . --dev --perf=600 [--res=640x512] [--look=night] [--ffwd=1000 --humans=0 ...]
-- Runs N frames with a fixed 1/60 s step (so every frame advances two 120 Hz simulation ticks) and
-- prints update / draw CPU times (milliseconds: average, 95th percentile, worst), the whole-frame
-- time, texture memory and draw calls (love.graphics.getStats), Lua memory growth and build costs.
-- Under Xvfb the GPU is a software rasteriser, so the draw numbers are an upper bound for the
-- CPU side only; the arcade machine's GPU decides the rest. Output lines start with "[perf]".
local Perf = {}

local function stats(list)
  table.sort(list)
  local n, sum = #list, 0
  for i = 1, n do sum = sum + list[i] end
  return sum / n, list[math.max(1, math.floor(n * 0.95))], list[n]
end

local function say(fmt, ...) io.stdout:write(string.format("[perf] " .. fmt .. "\n", ...)); io.stdout:flush() end

function Perf.install(game, args)
  local frames = tonumber(args.perf) or 600
  local t = love.timer.getTime
  local upd, drw, frm = {}, {}, {}
  local origUpdate, origDraw = love.update, love.draw
  local n, lastStart = 0, nil
  local memStart, memMax

  -- build costs
  local t0 = t()
  game:rebuildCanvases()
  say("stadium + effects canvases built in %.0f ms (%s)", (t() - t0) * 1000, game.res)
  t0 = t()
  require("src.render.bikes").setResolution(game.res)
  say("sprite atlas load %.0f ms", (t() - t0) * 1000)
  collectgarbage("collect")
  memStart, memMax = collectgarbage("count"), 0

  love.update = function()
    local a = t()
    origUpdate(1 / 60)
    upd[#upd + 1] = (t() - a) * 1000
  end
  love.draw = function()
    local a = t()
    if lastStart then frm[#frm + 1] = (a - lastStart) * 1000 end
    lastStart = a
    origDraw()
    drw[#drw + 1] = (t() - a) * 1000
    n = n + 1
    local m = collectgarbage("count")
    if m > memMax then memMax = m end
    if n >= frames then
      local ua, up, um = stats(upd)
      local da, dp, dm = stats(drw)
      local fa, fp, fm = stats(frm)
      local gs = love.graphics.getStats()
      say("%d frames at %s, look=%s", n, game.res, game.look)
      say("update  ms: avg %.2f  p95 %.2f  max %.2f", ua, up, um)
      say("draw    ms: avg %.2f  p95 %.2f  max %.2f   (CPU submit; software GL under Xvfb)", da, dp, dm)
      say("frame   ms: avg %.2f  p95 %.2f  max %.2f   (whole loop incl. present; software GL)", fa, fp, fm)
      say("draw calls %d  canvas switches %d  texture memory %.1f MB  images %d  canvases %d",
        gs.drawcalls, gs.canvasswitches, gs.texturememory / 1048576, gs.images, gs.canvases)
      say("lua memory start %.1f MB, peak %.1f MB, end %.1f MB", memStart / 1024, memMax / 1024, collectgarbage("count") / 1024)
      local fx = game.effects
      say("particles in flight at the end: %d (pool 900)", fx and fx.n or 0)
      love.event.quit(0)
    end
  end
end

return Perf
