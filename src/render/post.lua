-- Presentation shader: sharp-bilinear scaling (crisp pixels at any window size), vignette and
-- subtle scanlines. Written in strict GLSL ES style (explicit float literals, no implicit
-- conversions) so it also compiles under WebGL in the browser build.
--
-- Sharp bilinear: the logical canvas is sampled with linear filtering, but each texel keeps a flat
-- core and blends only over about one device pixel at its edge. At an integer scale this is exactly
-- nearest-neighbour; at a fractional scale (fit mode, odd window sizes, fullscreen) texel edges stay
-- sharp instead of shimmering or smearing.
local Post = {}

local SOURCE = [[
extern float lines;
extern float scan;
extern vec2 texSize;
extern float scale;
vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen_coords)
{
    vec2 px = uv * texSize;
    vec2 base = floor(px);
    vec2 fr = px - base;
    float s = max(scale, 1.0);
    vec2 adj = clamp((fr - vec2(0.5, 0.5)) * s + vec2(0.5, 0.5), vec2(0.0, 0.0), vec2(1.0, 1.0));
    vec2 uv2 = (base + adj) / texSize;
    vec4 c = Texel(tex, uv2) * color;
    vec2 d = uv - vec2(0.5, 0.5);
    float vignette = 1.0 - dot(d, d) * 0.55;
    float row = fract(uv.y * lines);
    float sl = 1.0 - scan * 0.10 * step(0.5, row);
    return vec4(c.rgb * vignette * sl, c.a);
}
]]

function Post.load(logicalWidth, logicalHeight)
  local ok, shader = pcall(love.graphics.newShader, SOURCE)
  if not ok then
    print("post shader unavailable: " .. tostring(shader))
    return nil
  end
  shader:send("lines", logicalHeight)
  shader:send("scan", 1.0)
  shader:send("texSize", { logicalWidth, logicalHeight })
  shader:send("scale", 1.0)
  return shader
end

-- Tell the shader how many device pixels one logical pixel covers.
function Post.setScale(shader, s)
  if shader then shader:send("scale", s) end
end

return Post
