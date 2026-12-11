-- Sprite atlas and stadium specification integrity (G2): the baker's output must match what
-- src/render expects. Pure Lua: reads the generated metadata and the PNG headers.
local TEAMS = { "red", "blue", "white", "yellow" }
local REQUIRED_POSES = { "straight", "start", "slide", "launch", "lift", "remount" }
local REQUIRED_FIGURES = { "slide_front", "sprawl", "kneel", "stand", "run" }

local function pngSize(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local head = f:read(24)
  f:close()
  if not head or head:sub(2, 4) ~= "PNG" then return nil end
  local function u32(s) return s:byte(1) * 16777216 + s:byte(2) * 65536 + s:byte(3) * 256 + s:byte(4) end
  return u32(head:sub(17, 20)), u32(head:sub(21, 24))
end

return function(T)
  local describe, it, expect = T.describe, T.it, T.expect

  describe("sprite atlas", function()
    for _, size in ipairs({ "m", "s" }) do
      local meta = require("assets.sprites.bike_" .. size)
      it("atlas " .. size .. ": pose table and set sizes match the format", function()
        expect.eq(meta.n, 64, "bike headings")
        expect.eq(meta.nr, 32, "rider figure headings")
        local names = {}
        for i, p in ipairs(meta.poses) do names[p.name] = i - 1 end
        for _, need in ipairs(REQUIRED_POSES) do expect.truthy(names[need] ~= nil, "pose " .. need) end
        local poses, steers = #meta.poses, #meta.steers
        expect.eq(steers, 5, "steer levels")
        expect.eq(meta.steers[(steers + 1) / 2], 0, "centre steer level is straight ahead")
        for _, t in ipairs(TEAMS) do
          expect.eq(meta.sets["body_" .. t].n, poses * meta.n, "body_" .. t)
        end
        expect.eq(meta.sets.front.n, poses * steers * meta.n, "front")
        expect.eq(meta.sets.shadow.n, poses * meta.n, "shadow")
        -- separate fallen machine and fallen rider
        expect.eq(#meta.wrecks, 4, "wreck variants")
        local figs = {}
        for i, f in ipairs(meta.figures) do figs[f] = i end
        for _, need in ipairs(REQUIRED_FIGURES) do expect.truthy(figs[need], "figure " .. need) end
        for _, t in ipairs(TEAMS) do
          expect.eq(meta.sets["wreck_" .. t].n, #meta.wrecks * meta.n, "wreck_" .. t)
          expect.eq(meta.sets["rider_" .. t].n, #meta.figures * meta.nr, "rider_" .. t)
        end
        expect.eq(meta.sets.wreckshadow.n, #meta.wrecks * meta.n, "wreckshadow")
        expect.eq(meta.sets.ridershadow.n, #meta.figures * meta.nr, "ridershadow")
      end)
      it("atlas " .. size .. ": every frame lies inside its page and the page size matches the PNG", function()
        for pi, file in ipairs(meta.pages) do
          local w, h = pngSize("assets/sprites/" .. file)
          expect.truthy(w, "readable PNG " .. file)
          expect.eq(w, meta.pageSize[pi][1], file .. " width")
          expect.eq(h, meta.pageSize[pi][2], file .. " height")
        end
        for name, set in pairs(meta.sets) do
          for i = 0, set.n - 1 do
            local o = i * 7
            local page, x, y, w, h = set.f[o + 1], set.f[o + 2], set.f[o + 3], set.f[o + 4], set.f[o + 5]
            if w > 0 then
              local pw, ph = meta.pageSize[page][1], meta.pageSize[page][2]
              if x < 0 or y < 0 or x + w > pw or y + h > ph then
                error(("%s frame %d outside page %d"):format(name, i, page))
              end
            end
          end
        end
      end)
      it("atlas " .. size .. ": body, wreck and rider frames exist everywhere and share one silhouette across teams", function()
        for _, prefix in ipairs({ "body_", "wreck_", "rider_" }) do
          local red = meta.sets[prefix .. "red"]
          for i = 0, red.n - 1 do
            expect.truthy(red.f[i * 7 + 4] > 0, "empty red frame " .. prefix .. i)
            for _, t in ipairs({ "blue", "white", "yellow" }) do
              local s = meta.sets[prefix .. t]
              if s.f[i * 7 + 4] ~= red.f[i * 7 + 4] or s.f[i * 7 + 5] ~= red.f[i * 7 + 5] then
                error(prefix .. t .. " frame " .. i .. " differs in size from red")
              end
            end
          end
        end
      end)
    end
    it("the S atlas is a scaled-down copy of the M atlas (13 vs 17 px per metre)", function()
      local m, s = require("assets.sprites.bike_m"), require("assets.sprites.bike_s")
      expect.eq(m.px, 17)
      expect.eq(s.px, 13)
      expect.eq(#m.poses, #s.poses)
    end)
  end)

  describe("stadium specification", function()
    local spec = require("stadiums.classic")
    it("uses valid hex colours and has sponsors, stands and a night look", function()
      local function check(v)
        if type(v) == "string" then
          expect.truthy(v:match("^#%x%x%x%x%x%x$"), "bad colour " .. v)
        elseif type(v) == "table" then
          for _, c in ipairs(v) do check(c) end
        end
      end
      for _, v in pairs(spec.palette) do check(v) end
      for _, s in ipairs(spec.sponsors) do check(s.bg); check(s.fg); expect.truthy(#s.text > 0) end
      for _, c in ipairs(spec.crowd.shirts) do check(c) end
      expect.truthy(spec.stands.top and spec.stands.bottom)
      expect.truthy(spec.look.night.ambient and spec.look.night.pool)
    end)
    it("belongs to a track that exists and does not touch its physics", function()
      local def = require("tracks." .. spec.id)
      expect.eq(def.id, spec.id)
      expect.truthy(spec.palette.dirt_inside ~= nil)
      -- the art spec carries no simulation keys
      expect.eq(spec.surface, nil)
      expect.eq(spec.kerb, nil)
    end)
  end)
end
