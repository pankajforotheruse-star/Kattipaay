shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
varying vec3 world_position;
void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
float grain(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}
// Interpolated world-space variation avoids random checkerboard cells.
float value_noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(grain(cell), grain(cell + vec2(1.0, 0.0)), f.x),
		mix(grain(cell + vec2(0.0, 1.0)), grain(cell + vec2(1.0)), f.x), f.y);
}
void fragment() {
	vec2 p = world_position.xz;
	float local_x = min(abs(p.x + 27.0), abs(p.x - 27.0));
	float main_lane = 1.0 - smoothstep(2.85, 3.15, abs(p.y));
	float cross_lane = 1.0 - smoothstep(2.45, 2.75, local_x);
	float lane = max(main_lane, cross_lane);
	float broad = value_noise(p * 0.45);
	float patch = value_noise(p * 3.2);
	// Fade fine grains when the pixel footprint is larger than a grain.
	float grain_weight = 1.0 - smoothstep(0.015, 0.06, length(fwidth(p)));
	float detail = mix(0.5, grain(floor(p * 35.0)), grain_weight);
	vec3 soil = vec3(0.43, 0.32, 0.21) * (0.82 + broad * 0.20 + patch * 0.12 + detail * 0.08);
	vec3 road = vec3(0.53, 0.44, 0.32) * (0.87 + broad * 0.12 + patch * 0.10 + detail * 0.05);
	float worn = value_noise(p * vec2(2.0, 0.35));
	road *= 0.95 + worn * 0.08;
	// Subtle staggered stone paving in the meeting square and alley junctions.
	float plaza = 1.0 - smoothstep(3.0, 3.8, max(abs(p.y), min(abs(p.x), local_x)));
	vec2 block = vec2(p.x + 0.45 * mod(floor(p.y / 0.55), 2.0), p.y) / vec2(0.90, 0.55);
	vec2 edge = min(fract(block), 1.0 - fract(block));
	float joint = 1.0 - smoothstep(0.025, 0.065, min(edge.x, edge.y));
	vec3 stone = vec3(0.46, 0.43, 0.36) * (0.92 + grain(floor(block)) * 0.15);
	stone = mix(stone, vec3(0.25, 0.23, 0.20), joint * 0.65);
	ALBEDO = mix(mix(soil, road, lane), stone, plaza);
	ROUGHNESS = mix(0.98, 0.87, plaza);
}
