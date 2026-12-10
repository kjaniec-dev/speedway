-- Art specification of Classic Speedway (G2). Pure data: the renderer (src/render/stadium.lua) is
-- generic, so further stadiums (G4) only need another spec. Colours are hex strings. Nothing here
-- affects the simulation; track geometry and surface physics stay in tracks/classic.lua.
-- All names and brands below are fictional.
return {
  id = "classic",
  seed = 7,

  palette = {
    concourse = "#3b4354", concourse_tile = "#464f62", asphalt = "#2c313d", asphalt_line = "#d8d8cc",
    dirt_inside = "#7a4c31", dirt_mid = "#a66f43", dirt_outside = "#cd9a66",
    dirt_dark = "#4a2c1b", dirt_light = "#e6bd88",
    grass = { "#2d7a35", "#276b2f", "#348a3c" }, grass_edge = "#1c4f24",
    kerb_a = "#f6f4ec", kerb_b = "#d93a2f",
    fence_a = "#f2f3f7", fence_b = "#2d63c9", fence_shadow = "#10131c",
    concrete = "#8d93a3", concrete_dark = "#5a6072", concrete_light = "#b6bccb",
    roof = "#d9dde8", roof_dark = "#8b93a8", roof_edge = "#f6f8ff",
    sky_shadow = "#171c2b",
  },

  sponsors = {
    { text = "NORDRING", bg = "#d62c20", fg = "#ffffff" },
    { text = "VELOCITY OIL", bg = "#1f4fb8", fg = "#ffe94a" },
    { text = "IRONWORKS", bg = "#ffffff", fg = "#c0281d" },
    { text = "SILVERSTREAM", bg = "#14181f", fg = "#9fe3ff" },
    { text = "DUSTBOWL", bg = "#f2b320", fg = "#241a0c" },
    { text = "APEX GEARS", bg = "#1c8a4a", fg = "#ffffff" },
  },

  stands = {
    top = { margin = 24, rows = 9, roofDepth = 0.34 },
    bottom = { margin = 24, rows = 9, roofDepth = 0.34 },
  },

  crowd = {
    shirts = { "#d9362b", "#2862d1", "#f1f1ec", "#f3c52e", "#2b2f3a", "#1f9a52", "#8d3aa6", "#f08a24", "#4ec3e0" },
    skin = { "#f2c9a4", "#d9a47a", "#a8734e", "#6e4630", "#f5d6b8" },
    hair = { "#1b1511", "#4a3022", "#8c6a3b", "#d8b45a", "#8f8f96" },
    density = 0.86,
  },

  -- floodlight towers at the four outer corners (world metres from the bounds)
  floodlights = { inset = 0.8 },

  -- referee tower and pit area sit inside the infield near the start line
  tower = { x = 8.5, y = -9.6 },
  pits = { x = -22, y = -7.6, bays = 4 },

  look = {
    day = { ambient = nil },
    night = { ambient = "#4a5578", pool = "#fff1d0", poolStrength = 0.95 },
  },
}
