-- Speedway — LÖVE entry point. Keeps platform glue only; gameplay lives in src/.
--
-- Plain `love .` and every production build run the arcade loop (src/arcade/app.lua). Command line (after the game
-- folder); on a production build (config/build.lua: allow_dev = false) only --res, --scale, --look and --fullscreen
-- are honoured (src/app/launch.lua). On a development build any of --humans --heats --profile --difficulty --tiebreak
-- --seed --smoke --ffwd --shot ... starts a race directly (the G1/G2 behaviour); add --arcade to keep the arcade loop:
--   --arcade              (dev) run the arcade loop even with the options below; --arcade_scale=K scales its timers
--   --heats=N|quick|mini|gp|championship   competition length (1-15 heats, default mini = 4)
--   --humans=N | --humans=1,3              human players: first N slots, or an explicit list
--                                          (default 1; 0 = AI demo). AI fills the other slots.
--   --profile=arcade|simulation
--   --difficulty=0..1|easy|medium|hard     AI decision quality (default medium)
--   --tiebreak                             break equal points by wins, then places
--   --seed=N                               seed of the competition (start delays, AI form)
--   --practice                             G0 solo handling prototype (test driver: --autopilot)
--   --dev                 dev tools (telemetry, tuning, debug keys); ignored when
--                         config/build.lua sets allow_dev = false
--   --res=640x512|512x384 logical resolution
--   --scale=integer|fit                    window scaling (F9 toggles): whole-number scale (default) or the largest
--                                          aspect-correct scale kept sharp by the presentation shader
--   --window=WxH          (dev) window size in pixels, for scaling checks
--   --look=day|night                       daylight (default) or floodlit presentation
--   --slide=hybrid|natural|assisted
--   --fullscreen
--   --test                run the automated test suite inside LÖVE and quit
--   --shot=N              (dev) save a screenshot after N frames and quit
--   --ffwd=TICKS --stop=heat|result|standings|final   (dev) simulate ahead before showing
--   --clean                                         (dev) start with the telemetry panel hidden
--   --fallat=TICK[,RIDER[,serious]]               (dev) force a fall of RIDER (default 2) at world tick TICK
--   --perf=N                                       (dev) measure N frames of the real loop (tools/perf.lua)
--   --seq=N [--seqstep=TICKS] [--seqdir=NAME]       (dev) capture N consecutive frames, advancing the
--                         simulation TICKS (default 4) per frame; PNGs go to <save dir>/NAME (default seq)
--   --smoke=single|heats [--behaviour=clean|creep|gas|carry|idle] [--rounds=N]
--                         (dev) scripted human drives the real app loop; see tools/smoke.lua
local build = require("config.build")
local Launch = require("src.app.launch")
local PixelFont = require("src.render.pixelfont")
local Screen = require("src.platform.screen")
local Devices = require("src.input.devices")
local Game

local game
local args = {}
local frames = 0
local seq -- dev frame-sequence capture state ({ count, step, dir, n })

local function parseHumans(v)
  if v == nil then return { 1 } end
  v = tostring(v)
  local list = {}
  if v:find(",") then
    local seen = {}
    for n in v:gmatch("%d+") do
      n = tonumber(n)
      if n >= 1 and n <= 4 and not seen[n] then seen[n] = true; list[#list + 1] = n end
    end
  else
    for i = 1, math.min(4, tonumber(v) or 1) do list[i] = i end
  end
  return list
end

local DIFFICULTY = { easy = 0.2, medium = 0.5, hard = 0.85 }

local PRESETS = { quick = true, mini = true, gp = true, championship = true }

local function parseHeats(v)
  if v == nil then return "mini" end
  local n = tonumber(v)
  if n then
    local clamped = math.max(1, math.min(15, math.floor(n)))
    if clamped ~= n then print("--heats must be 1 to 15, using " .. clamped) end
    return clamped
  end
  if PRESETS[v] then return v end
  print("unknown --heats value '" .. tostring(v) .. "', using the Mini Cup (4 heats)")
  return "mini"
end

function love.load(arglist)
  args = Launch.sanitize(Launch.parse(arglist), build.allow_dev)
  if args.test then
    local T = require("tests.run")
    local ok = T.run(args.filter)
    love.event.quit(ok and 0 or 1)
    return
  end
  love.graphics.setDefaultFilter("nearest", "nearest")
  love.keyboard.setKeyRepeat(false)
  PixelFont.load()
  local dev = build.allow_dev and args.dev == true
  if args.practice then
    Game = require("src.practice")
    game = Game.new({
      dev = dev, res = args.res, profile = args.profile, slideMode = args.slide,
      autopilot = args.autopilot == true, track = args.track,
    })
  elseif Launch.isDirect(args, build.allow_dev) then
    Game = require("src.game")
    Devices.init()
    game = Game.new({
      dev = dev, res = args.res, profile = args.profile, slideMode = args.slide, track = args.track,
      humans = parseHumans(args.humans), heats = parseHeats(args.heats),
      difficulty = DIFFICULTY[args.difficulty] or tonumber(args.difficulty) or 0.5,
      tieBreak = args.tiebreak == true, seed = tonumber(args.seed) or 1, look = args.look,
      ffwd = dev and tonumber(args.ffwd) or nil, stop = dev and args.stop or nil,
      fallAt = dev and args.fallat or nil,
      demo = args.humans == "0",
    })
  else
    Devices.init()
    game = require("src.arcade.app").new(args)
  end
  if args.scale == "fit" or args.scale == "integer" then
    Screen.mode = args.scale
    Screen.resize()
  end
  if dev and args.window then
    local w, h = tostring(args.window):match("^(%d+)x(%d+)$")
    if w then
      love.window.updateMode(tonumber(w), tonumber(h), { resizable = true, minwidth = 200, minheight = 150 })
      game:resized()
    end
  end
  if dev and args.clean then require("src.dev.overlay").showTelemetry = false end
  if dev and tonumber(args.seq) then
    seq = { count = tonumber(args.seq), step = tonumber(args.seqstep) or 4, dir = args.seqdir or "seq", n = 0 }
    love.filesystem.createDirectory(seq.dir)
  end
  if build.allow_dev and args.smoke and game and game.session and not game.machine then
    require("tools.smoke").install(game, args)
  elseif build.allow_dev and args.smoke and game and game.machine then
    require("tools.smoke_arcade").install(game, args)
  end
  if dev and tonumber(args.perf) and game then require("tools.perf").install(game, args) end
  if args.fullscreen then
    love.window.setFullscreen(true, "desktop")
    game:resized()
  end
end

function love.update(dt)
  if not game then return end
  if seq then
    if seq.n > 0 then game:advanceFixed(seq.step) end
    return
  end
  game:update(dt)
end

function love.draw()
  if not game then return end
  game:draw()
  frames = frames + 1
  if seq then
    love.graphics.captureScreenshot(("%s/f%04d.png"):format(seq.dir, seq.n))
    seq.n = seq.n + 1
    if seq.n >= seq.count then
      print("sequence: " .. love.filesystem.getSaveDirectory() .. "/" .. seq.dir)
      love.event.quit(0)
    end
    return
  end
  local shot = game.dev and tonumber(args.shot)
  if shot and frames == shot then
    love.graphics.captureScreenshot(function(img)
      img:encode("png", "shot.png")
      print("screenshot: " .. love.filesystem.getSaveDirectory() .. "/shot.png")
      love.event.quit(0)
    end)
  end
end

function love.resize()
  if game then game:resized() else Screen.resize() end
end

function love.keypressed(key)
  if game then game:keypressed(key) end
end

function love.gamepadpressed(j, button)
  if game then game:gamepadpressed(j, button) end
end

function love.focus(f)
  Devices.setFocus(f) -- releasing focus releases all inputs (no stuck throttle)
  if game and game.focus then game:focus(f) end
end

function love.joystickadded(j)
  Devices.joystickAdded(j)
end

function love.joystickremoved(j)
  Devices.joystickRemoved(j)
end
