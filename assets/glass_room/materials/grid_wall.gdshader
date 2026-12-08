shader_type spatial;
// Matte mid-grey stage surface with a very faint world-space grid, so the performer room has depth
// without anything that competes with the performer's silhouette (DESIGN.md 1.2).

uniform vec3 base_color : source_color = vec3(0.42, 0.43, 0.45);
uniform vec3 line_color : source_color = vec3(0.36, 0.37, 0.39);
uniform float cell_size = 0.5;
uniform float line_width = 0.012;

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 n = abs(world_normal);
	vec2 p = n.y > 0.5 ? world_pos.xz : (n.x > 0.5 ? world_pos.zy : world_pos.xy);
	vec2 g = abs(fract(p / cell_size + 0.5) - 0.5) * cell_size;
	float line = 1.0 - smoothstep(0.0, line_width, min(g.x, g.y));
	ALBEDO = mix(base_color, line_color, line);
	ROUGHNESS = 0.95;
	SPECULAR = 0.2;
}
