shader_type spatial;
render_mode specular_disabled;

varying vec2 surface_xz;

void vertex() {
	surface_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

float stone_hash(vec2 id) {
	vec3 p = fract(vec3(id.xyx) * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

void fragment() {
	vec2 grid = surface_xz / vec2(1.44, 0.86);
	float row = floor(grid.y);
	vec2 staggered = grid + vec2(mod(row, 2.0) * 0.5, 0.0);
	vec2 edge = 0.5 - abs(fract(staggered) - 0.5);
	// Derivatives use the continuous coordinates, not the discontinuous row offset.
	vec2 footprint = max(fwidth(grid), vec2(0.001));
	vec2 interior = smoothstep(vec2(0.018), vec2(0.032) + footprint, edge);
	float lod = 1.0 - smoothstep(0.13, 0.43, max(footprint.x, footprint.y));
	float block_tone = mix(0.84, 1.14, stone_hash(floor(staggered)));
	vec3 stone = vec3(0.159, 0.181, 0.193);
	vec3 grout = vec3(0.077, 0.090, 0.098);
	vec3 detailed = mix(grout, stone * block_tone, interior.x * interior.y);
	ALBEDO = mix(stone * 0.94, detailed, lod);
	ROUGHNESS = 0.92;
	METALLIC = 0.0;
}
