shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
varying vec3 world_position;
void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
float grain(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}
void fragment() {
	vec2 p = world_position.xz;
	float local_x = min(abs(p.x + 27.0), abs(p.x - 27.0));
	float main_lane = 1.0 - smoothstep(2.85, 3.15, abs(p.y));
	float cross_lane = 1.0 - smoothstep(2.45, 2.75, local_x);
	float lane = max(main_lane, cross_lane);
	float broad = grain(floor(p * 1.7));
	float detail = grain(floor(p * 35.0));
	vec3 soil = vec3(0.39, 0.28, 0.17) * (0.90 + broad * 0.16 + detail * 0.09);
	vec3 road = vec3(0.55, 0.46, 0.34) * (0.94 + broad * 0.10 + detail * 0.06);
	// Subtle staggered stone paving in the meeting square and alley junctions.
	float plaza = 1.0 - smoothstep(3.0, 3.8, max(abs(p.y), min(abs(p.x), local_x)));
	vec2 block = vec2(p.x + 0.45 * mod(floor(p.y / 0.55), 2.0), p.y) / vec2(0.90, 0.55);
	vec2 edge = min(fract(block), 1.0 - fract(block));
	float joint = 1.0 - smoothstep(0.025, 0.065, min(edge.x, edge.y));
	vec3 stone = vec3(0.46, 0.43, 0.36) * (0.92 + grain(floor(block)) * 0.15);
	stone = mix(stone, vec3(0.25, 0.23, 0.20), joint * 0.65);
	ALBEDO = mix(mix(soil, road, lane), stone, plaza);
	ROUGHNESS = 0.96;
}
