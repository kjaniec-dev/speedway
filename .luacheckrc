std = "lua51"
max_line_length = 120
ignore = { "212/self" } -- methods that do not need self (callback shapes)
exclude_files = { "build/**", ".worktrees/**", ".claude/**", "assets/sprites/*.lua" } -- the baked atlas metadata is generated

-- Everything outside the pure simulation may use LÖVE.
globals = {}
read_globals = { "love", "jit" }

-- The simulation, core and AI must stay independent of LÖVE (browser/server/headless).
files["src/sim/"] = { not_globals = { "love" } }
files["src/core/"] = { not_globals = { "love" } }
files["src/ai/"] = { not_globals = { "love" } }
files["src/input/actions.lua"] = { not_globals = { "love" } }
files["src/render/layout.lua"] = { not_globals = { "love" } }
files["src/render/fallen.lua"] = { not_globals = { "love" } }
-- stadium modules that are unit-tested without LÖVE
files["src/render/stadium/plan.lua"] = { not_globals = { "love" } }
files["src/render/stadium/spec.lua"] = { not_globals = { "love" } }
files["src/render/stadium/rng.lua"] = { not_globals = { "love" } }
files["tests/"] = { read_globals = { "love", "jit" } }
files["tests/run.lua"] = { ignore = { "581" } } -- not (a < b) is deliberate (NaN-safe)
files["main.lua"] = { globals = { "love" } }
files["conf.lua"] = { globals = { "love" } }

-- tools and tests may have long data lines
files["tools/"] = { max_line_length = 200 }
files["tests/"].max_line_length = 160
files["tools/smoke.lua"] = { globals = { "love" } } -- replaces love callbacks to script a player
files["tools/smoke_arcade.lua"] = { globals = { "love" } }
files["tools/perf.lua"] = { globals = { "love" } } -- wraps love.update/draw to time them
