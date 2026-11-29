shader_type spatial;
// Terrain colouring by height and slope: beach, fields (patchwork), forest, rock, snow.

uniform vec3 sand : source_color = vec3(0.62, 0.57, 0.42);
uniform vec3 field_a : source_color = vec3(0.30, 0.40, 0.19);
uniform vec3 field_b : source_color = vec3(0.42, 0.44, 0.22);
uniform vec3 forest : source_color = vec3(0.16, 0.26, 0.13);
uniform vec3 rock : source_color = vec3(0.42, 0.40, 0.37);
uniform vec3 snow : source_color = vec3(0.92, 0.93, 0.95);

varying vec3 world_pos;
varying vec3 world_normal;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float h = world_pos.y;
	float slope = 1.0 - clamp(world_normal.y, 0.0, 1.0);
	// Patchwork of fields in 300 m cells.
	vec2 cell = floor(world_pos.xz / 300.0);
	float r = hash(cell);
	vec3 col = mix(field_a, field_b, r);
	col = mix(col, forest, step(0.72, r));
	col *= 0.92 + 0.16 * hash(floor(world_pos.xz / 37.0));
	col = mix(sand, col, smoothstep(2.0, 14.0, h));
	col = mix(col, forest * 0.9, smoothstep(350.0, 520.0, h) * (1.0 - step(0.6, slope)));
	col = mix(col, rock, smoothstep(0.35, 0.6, slope) + smoothstep(700.0, 950.0, h) * 0.8);
	col = mix(col, snow, smoothstep(980.0, 1120.0, h) * (1.0 - smoothstep(0.45, 0.7, slope)));
	ALBEDO = col;
	ROUGHNESS = 0.95;
}
