// T754: re-entry heat over the riding camera -- orange streaks rushing up past the view and a hot vignette, on the
// 640x360 grid (chunky), strength `heat` 0..1 (hottest mid-fall).
shader_type canvas_item;

uniform float heat : hint_range(0.0, 1.0) = 0.0;
uniform vec2 grid = vec2(640.0, 360.0);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 px = floor(UV * grid);
	float col_id = floor(px.x / 3.0);
	float speed = 300.0 + 400.0 * hash(vec2(col_id, 1.0));
	float y = px.y + floor(TIME * speed);
	float streak = step(0.92, hash(vec2(col_id, floor(y / 24.0)))) * step(0.5, fract(y / 24.0));
	vec2 c = UV - 0.5;
	float edge = smoothstep(0.2, 0.75, length(c * vec2(1.6, 1.0)));
	float a = heat * clamp(edge * 0.45 + streak * 0.35 * (0.2 + edge), 0.0, 0.5);
	COLOR = vec4(mix(vec3(1.0, 0.35, 0.05), vec3(1.0, 0.85, 0.5), streak), a);
}
