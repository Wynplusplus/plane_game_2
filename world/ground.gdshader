shader_type spatial;
// Flat test ground: fields in a 400 m grid with 50 m sub-lines, so speed and height
// are readable before real terrain exists.
uniform vec3 field_a : source_color = vec3(0.26, 0.36, 0.18);
uniform vec3 field_b : source_color = vec3(0.33, 0.40, 0.21);
uniform vec3 line_color : source_color = vec3(0.42, 0.40, 0.30);

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float grid_line(vec2 p, float spacing, float width) {
	vec2 g = abs(fract(p / spacing + 0.5) - 0.5) * spacing;
	vec2 fw = fwidth(p) * 1.5;
	vec2 l = 1.0 - smoothstep(vec2(width) - fw, vec2(width) + fw, g);
	return max(l.x, l.y);
}

void fragment() {
	vec2 p = world_pos.xz;
	vec2 cell = floor(p / 400.0);
	float checker = mod(cell.x + cell.y, 2.0);
	float noise = fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.5453);
	vec3 col = mix(field_a, field_b, checker) * (0.9 + 0.2 * noise);
	col = mix(col, line_color, grid_line(p, 400.0, 1.5) * 0.8);
	col = mix(col, line_color, grid_line(p, 50.0, 0.3) * 0.25);
	ALBEDO = col;
	ROUGHNESS = 0.95;
}
