// T754: re-entry heat over the riding camera -- orange streaks rushing past the view and a hot vignette, on the
// 640x360 grid (chunky), strength `heat` 0..1 (hottest mid-fall).
// T781 (user 2026-12-16: "Screen streaks as pod is falling don't line up with the falling direction."): the streaks
// stream out from `focus`, the screen point the pod is falling toward (DropPod sets it from its camera each frame),
// along spokes, quickening outward as perspective does (they were columns scrolling up the screen).
shader_type canvas_item;

uniform float heat : hint_range(0.0, 1.0) = 0.0;
uniform vec2 grid = vec2(640.0, 360.0);
uniform vec2 focus = vec2(0.5, 0.5);  // UV

const float SPOKES = 420.0;
const float LOG_K = 6.0;  // streak cells per e-fold of distance from the focus

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 uv = (floor(UV * grid) + 0.5) / grid;
	vec2 d = (uv - focus) * vec2(grid.x / grid.y, 1.0);
	float r = length(d);
	float spoke = floor((atan(d.y, d.x) / 6.2831853 + 0.5) * SPOKES);
	float speed = 4.0 + 6.0 * hash(vec2(spoke, 1.0));
	float y = log(r + 0.001) * LOG_K - TIME * speed;  // a fixed y drifts outward as TIME grows
	float streak = step(0.9, hash(vec2(spoke, floor(y)))) * step(0.5, fract(y)) * smoothstep(0.06, 0.3, r);
	vec2 c = UV - 0.5;
	float edge = smoothstep(0.2, 0.75, length(c * vec2(1.6, 1.0)));
	float a = heat * clamp(edge * 0.45 + streak * 0.35 * (0.2 + edge), 0.0, 0.5);
	COLOR = vec4(mix(vec3(1.0, 0.35, 0.05), vec3(1.0, 0.85, 0.5), streak), a);
}
