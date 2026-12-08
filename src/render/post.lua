-- Optional post-processing shader (vignette + subtle scanlines). Written in strict
-- GLSL ES style (explicit float literals, no implicit conversions) so it also compiles
-- under WebGL in the browser build.
local Post = {}

local SOURCE = [[
extern float lines;
extern float scan;
vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen_coords)
{
    vec4 c = Texel(tex, uv) * color;
    vec2 d = uv - vec2(0.5, 0.5);
    float vignette = 1.0 - dot(d, d) * 0.55;
    float row = fract(uv.y * lines);
    float s = 1.0 - scan * 0.10 * step(0.5, row);
    return vec4(c.rgb * vignette * s, c.a);
}
]]

function Post.load(logicalHeight)
  local ok, shader = pcall(love.graphics.newShader, SOURCE)
  if not ok then
    print("post shader unavailable: " .. tostring(shader))
    return nil
  end
  shader:send("lines", logicalHeight)
  shader:send("scan", 1.0)
  return shader
end

return Post
