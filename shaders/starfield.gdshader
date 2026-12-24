// T751 (user 2026-12-14: "Before spawning, should not spectate a teammate who spawned first. Instead, have the
// minimap be on a background of shifting stars."): three layers of one-pixel stars on the 640x360 base grid,
// drifting at different speeds (parallax) in whole pixels and twinkling -- chunky, never blurred.
shader_type canvas_item;

uniform vec2 grid = vec2(640.0, 360.0);
uniform vec2 drift = vec2(1.0, 0.25);

// An integer hash: the usual fract(sin(dot(p)) * 43758.5) needs sin of numbers that grow with TIME, and AMD cards keep
// too few digits of those -- stars vanished beyond a diagonal line that moved further in the longer the game ran.
float hash(vec2 p) {
	uvec2 q = uvec2(ivec2(p));
	uint n = q.x * 1597334677u ^ q.y * 3812015801u;
	n = (n ^ (n >> 15u)) * 2246822519u;
	n ^= n >> 13u;
	return float(n >> 8u) / 16777216.0;
}

void fragment() {
	vec2 px = floor(UV * grid);
	vec3 col = mix(vec3(0.01, 0.012, 0.035), vec3(0.03, 0.02, 0.06), UV.y);
	for (int l = 0; l < 3; l++) {
		float fl = float(l);
		vec2 p = px + floor(drift * TIME * (1.5 + fl * 3.5)) + fl * 1000.0;
		float r = hash(p);
		float dens = 0.9961 - fl * 0.0006;  // the shares of pixels the old hash gave on a card with an exact sin
		if (r > dens) {
			float tw = 0.65 + 0.35 * sin(TIME * (1.0 + 3.0 * hash(p + 7.0)) + r * 60.0);
			float b = (0.35 + fl * 0.3) * tw;
			vec3 tint = mix(vec3(0.75, 0.85, 1.0), vec3(1.0, 0.9, 0.7), hash(p + 3.0));
			col = max(col, tint * b);
		}
	}
	COLOR = vec4(col, COLOR.a);  // T788: the modulate alpha fades it (the loading screen fading onto the picker)
}
