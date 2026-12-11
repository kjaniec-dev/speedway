-- Art specification of Classic Speedway "SPEEDWAY '96" (G2). Pure data: the renderer
-- (src/render/stadium.lua and src/render/stadium/*.lua) is generic, so further stadiums (G4) only need
-- another spec. Colours are hex strings. Nothing here affects the simulation; track geometry and
-- surface physics stay in tracks/classic.lua. All names and brands below are fictional.
--
-- Fractions (layout, stands.*.roofs, ...) are of the logical screen width, so one spec serves both
-- logical resolutions; the renderer simplifies details when there is less room (512x384).
return {
  id = "classic",
  seed = 7,

  palette = {
    concourse = "#3b4354", concourse_tile = "#464f62", asphalt = "#2c313d", asphalt_line = "#d8d8cc",
    dirt_inside = "#7a4c31", dirt_mid = "#a66f43", dirt_outside = "#cd9a66",
    dirt_dark = "#4a2c1b", dirt_light = "#e6bd88", dirt_wet = "#5a3822",
    grass = { "#2d7a35", "#276b2f", "#348a3c" }, grass_edge = "#1c4f24", grass_light = "#4aa04c",
    kerb_a = "#f6f4ec", kerb_b = "#d93a2f",
    fence_a = "#f2f3f7", fence_b = "#2d63c9", fence_shadow = "#10131c",
    concrete = "#8d93a3", concrete_dark = "#5a6072", concrete_light = "#b6bccb",
    roof = "#d9dde8", roof_dark = "#8b93a8", roof_edge = "#f6f8ff",
    sky_shadow = "#171c2b",
    steel = "#7c8498", steel_dark = "#444b5c", glass = "#1c2a40", glass_lit = "#ffd98a", glass_sky = "#7fb4e6",
    tyre = "#15171c", tyre_light = "#2d3038", cable = "#e0a020", hi_vis = "#e8f03a",
    brick = "#8a4a3a", brick_dark = "#5e3028", wood = "#8a6038", tree_a = "#245c2c", tree_b = "#2f7634",
    tree_c = "#1a4622", warm = "#ffe2a0", road = "#262a34", road_line = "#c9c7a8",
  },

  sponsors = {
    { text = "NORDRING", bg = "#d62c20", fg = "#ffffff" },
    { text = "VELOCITY OIL", bg = "#1f4fb8", fg = "#ffe94a" },
    { text = "IRONWORKS", bg = "#ffffff", fg = "#c0281d" },
    { text = "SILVERSTREAM", bg = "#14181f", fg = "#9fe3ff" },
    { text = "DUSTBOWL", bg = "#f2b320", fg = "#241a0c" },
    { text = "APEX GEARS", bg = "#1c8a4a", fg = "#ffffff" },
    { text = "KESTREL TYRES", bg = "#101418", fg = "#f2b320", style = "stripe" },
    { text = "OAKHILL", bg = "#7a2f8e", fg = "#ffffff" },
    { text = "REDLINE CABLE", bg = "#f4f4ec", fg = "#1f4fb8", style = "stripe" },
    { text = "STORMGATE", bg = "#16384a", fg = "#ff8a3c" },
    { text = "ORCA FUELS", bg = "#e8e8ee", fg = "#0f3f7a", style = "split" },
    { text = "PIXEL CAFE", bg = "#ff6b8a", fg = "#ffffff" },
  },

  -- horizontal layout of the bands above/below the track (fractions of the screen width)
  layout = {
    top = { pits = { 0.006, 0.152 }, stand = { 0.16, 0.845 }, plaza = { 0.853, 0.994 } },
    bottom = { yard = { 0.006, 0.125 }, stand = { 0.135, 0.742 }, plaza = { 0.75, 0.994 } },
  },

  stands = {
    -- the main stand: two tiers with glazed boxes, a full-width roof and the press box on top
    top = {
      kind = "main", roofDepth = 0.40, seats = { "#2b4ea0", "#e9eaf0" }, boxes = { 0.30, 0.70 },
      press = { at = 0.50, w = 84 }, banner = "SPEEDWAY '96",
    },
    -- the open terrace: standing crowd on concrete steps, one covered corner, a footbridge
    bottom = {
      kind = "terrace", roofs = { { 0.03, 0.27 } }, seats = { "#c8402a", "#2a2f3c" },
      bridge = 0.66, tunnel = 0.43,
    },
  },

  crowd = {
    shirts = { "#d9362b", "#2862d1", "#f1f1ec", "#f3c52e", "#2b2f3a", "#1f9a52", "#8d3aa6", "#f08a24", "#4ec3e0" },
    skin = { "#f2c9a4", "#d9a47a", "#a8734e", "#6e4630", "#f5d6b8" },
    hair = { "#1b1511", "#4a3022", "#8c6a3b", "#d8b45a", "#8f8f96" },
    density = 0.86,
    -- supporter clubs: a block of the stand dressed in two colours
    clubs = { { "#d9362b", "#f1f1ec" }, { "#2862d1", "#f3c52e" }, { "#1f9a52", "#f1f1ec" } },
  },

  -- infield identity
  logo = {
    word = "SPEEDWAY", year = "'96", ink = "#10131c", gold = "#f2b320", red = "#d62c20", white = "#f4f4ec",
    bed = { "#d62c20", "#f2b320", "#f4f4ec", "#8d3aa6" },
  },

  pits = {
    tents = { "#d62c20", "#1f4fb8", "#f4f4ec", "#f2b320" },
    crew = { "#d62c20", "#1f4fb8", "#e8e8ee", "#f2b320" },
  },

  -- infield props (world metres)
  tower = { x = 14.5, y = -8.4 },
  timing = { x = 22.5, y = 1.5 },

  look = {
    day = { ambient = nil },
    night = {
      ambient = "#252d55", pool = "#fff1d0", poolStrength = 1.0, trackFloor = 0.42, standLight = 0.36,
      reach = { 0.27, 0.24 },
      -- shadows under the floodlights: the sprite shadow settings the renderer hands to Bikes.draw
      shadow = { alpha = 0.30, spread = 3.2 },
    },
  },
}
