-- Spectators: seeded generation of people for one stand, static drawing and animated poses.
-- People are tiny (a 2x2 head over a 3x2 body); variety comes from clubs (blocks dressed in two
-- colours), a slowly varying density, empty seats, kids, hats, scarves and flag wavers.
-- A fraction of the people is "active" and gets a pose per animation frame (arms up, jumping,
-- clapping, flag waving). Poses are deterministic functions of (kind, frame, offset).
local Gfx = require("src.render.stadium.gfx")

local Crowd = {}

local floor = math.floor
local setc, rect = Gfx.setc, Gfx.rect

-- Pose patterns over the 6 animation frames: 0 rest, 1 arms up, 2 jump, 3 arms out, 4 flag low, 5 flag high.
local PATTERNS = {
  wave = { 0, 1, 1, 1, 0, 0 },
  cheer = { 1, 1, 0, 1, 1, 0 },
  jump = { 0, 2, 2, 0, 0, 0 },
  clap = { 3, 0, 3, 0, 3, 0 },
  flag = { 4, 5, 5, 4, 4, 5 },
}
Crowd.PATTERNS = PATTERNS
Crowd.FRAMES = 6

local KINDS = { "wave", "cheer", "jump", "clap", "flag" }

local function pick(rnd, list) return list[rnd:random(1, #list)] end

-- Draw one person at (x, y) = top-left of the head. pose: 0 rest, 1 arms up, 2 jump, 3 arms out, 4/5 flag.
function Crowd.person(p, x, y, pose)
  if pose == 2 then y = y - 1 end
  if p.kid then y = y + 1 end
  local shirt = p.shirt
  -- arms / flag first so the body covers their roots
  if pose == 1 then
    setc(p.skin)
    rect(x - 1, y - 2, 1, 3)
    rect(x + 2, y - 2, 1, 3)
  elseif pose == 3 then
    setc(p.skin)
    rect(x - 2, y + 2, 1, 1)
    rect(x + 3, y + 2, 1, 1)
  elseif pose == 4 or pose == 5 then
    local up = pose == 5 and 1 or 0
    setc(p.skin)
    rect(x + 2, y - 1, 1, 3)
    setc({ 0.85, 0.85, 0.9 })
    rect(x + 3, y - 4 - up, 1, 6)
    setc(p.flag)
    rect(x + 4, y - 4 - up, 3, 2)
    setc(p.flag2)
    rect(x + 4, y - 3 - up, 3, 1)
  end
  -- body
  setc(Gfx.shade(shirt, 0.78))
  rect(x - 1, y + 2, 4, 2)
  setc(shirt)
  rect(x - 1, y + 2, 3, 1)
  if p.scarf then
    setc(p.scarf)
    rect(x, y + 2, 2, 1)
  end
  -- head
  if p.hat then
    setc(p.hat)
    rect(x, y, 2, 2)
  else
    setc(p.skin)
    rect(x, y, 2, 2)
    if p.hair then
      setc(p.hair)
      rect(x, y, 2, 1)
    end
  end
end

-- Generate people for a stand. rows: list of { y = head top y, x0, x1, depth01 }; returns
-- { still = {...}, active = {...} } of person records with their position.
function Crowd.generate(rnd, spec, rows, aisles, opts)
  local cr = spec.crowd
  local shirts, skins, hairs = cr.shirtsRGB, cr.skinRGB, cr.hairRGB
  local clubs = {}
  local clubCount = opts.clubs or 3
  local span = opts.x1 - opts.x0
  for i = 1, clubCount do
    local c = cr.clubsRGB[(i - 1) % #cr.clubsRGB + 1]
    local w = floor(span * (0.10 + rnd:random() * 0.08))
    local x = opts.x0 + floor(((i - 0.5) / clubCount) * span + (rnd:random() - 0.5) * span * 0.12) - floor(w / 2)
    clubs[i] = { x0 = x, x1 = x + w, a = c[1], b = c[2], front = rnd:random() < 0.5 }
  end
  -- low frequency density variation across the stand
  local dens = {}
  local cells = floor(span / 24) + 2
  for i = 0, cells do dens[i] = 0.55 + 0.45 * rnd:random() end
  local pitch = opts.pitch or 4
  local out = { still = {}, active = {} }
  local activeShare = opts.active or 0.2
  for _, row in ipairs(rows) do
    local xs = row.x0 + 2 + rnd:random(0, 2)
    while xs <= row.x1 - 4 do
      local px = xs
      xs = xs + pitch
      local inAisle = false
      for _, ax in ipairs(aisles) do if px >= ax - 4 and px <= ax + 4 then inAisle = true; break end end
      local cell = floor((px - opts.x0) / 24)
      local ds = dens[cell] + (dens[cell + 1] - dens[cell]) * (((px - opts.x0) % 24) / 24)
      local presence = cr.density * (0.72 + 0.28 * ds) * (1 - 0.18 * row.depth01)
      if not inAisle and rnd:random() < presence then
        local club
        for _, c in ipairs(clubs) do if px >= c.x0 and px < c.x1 then club = c end end
        local p = { x = px, y = row.y, kid = rnd:random() < 0.06 }
        local shirt = pick(rnd, shirts)
        if club and rnd:random() < 0.82 then shirt = rnd:random() < 0.55 and club.a or club.b end
        p.shirt = shirt
        p.skin = pick(rnd, skins)
        local roll = rnd:random()
        if roll < 0.14 then p.hat = rnd:random() < 0.5 and shirt or pick(rnd, shirts)
        elseif roll > 0.7 then p.hair = pick(rnd, hairs) end
        if club and rnd:random() < 0.45 then p.scarf = club.b end
        local active = rnd:random() < (club and activeShare * 2.2 or activeShare)
        if active then
          local kind
          if club then
            kind = (rnd:random() < 0.4) and "flag" or pick(rnd, { "wave", "cheer", "jump" })
          else
            kind = pick(rnd, KINDS)
          end
          if kind == "flag" and not club then kind = "clap" end
          p.kind, p.off = kind, rnd:random(0, 5)
          p.flag = club and club.a or pick(rnd, shirts)
          p.flag2 = club and club.b or pick(rnd, shirts)
          out.active[#out.active + 1] = p
        end
        out.still[#out.still + 1] = p
      end
    end
  end
  return out
end

-- Pose of an active person in animation frame k (1..FRAMES).
function Crowd.poseOf(p, k, shift)
  local pat = PATTERNS[p.kind]
  return pat[(k - 1 + p.off + (shift or 0)) % Crowd.FRAMES + 1]
end

return Crowd
