// Poça de lava: cresce com o que derreteu, aquece com o fogo e esfria devagar.
// Crosta escura que se move sobre o material incandescente, com a borda irregular.
shader_type spatial;
render_mode blend_mix, depth_draw_never;

#include "res://shaders/inc/surface.gdshaderinc"
#include "res://shaders/inc/fire_gi.gdshaderinc"

uniform float pool_heat = 0.0;

varying vec3 v_world;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float crust_at(vec2 xz, out float n2) {
	vec3 flow_p = vec3(xz * 0.5, fire_time * 0.03);
	float n1 = fire_noise_a(flow_p);
	n2 = fire_noise_a(flow_p * 2.6 + 0.31);
	return smoothstep(0.35, 0.65, n1 * 0.65 + n2 * 0.35);
}

float pool_height(vec2 xz) {
	float n2;
	float crust = crust_at(xz, n2);
	return crust * 0.6 + n2 * 0.4;
}

void fragment() {
	vec2 local = (UV - 0.5) * 2.0;
	float r = length(local);
	vec2 ang = local / max(r, 1e-5);

	// borda irregular
	float edge_n = fire_noise_a(vec3(ang * 0.35, 0.3));
	float rim = 0.72 + edge_n * 0.5;

	float n2;
	float crust = crust_at(v_world.xz, n2);
	float inner = sstep(rim, rim * 0.25, r);
	float temp = pool_heat * (inner * 0.55 + 0.45) * (1.1 - crust * 0.85);

	ALBEDO = mix(vec3(0.012, 0.01, 0.009), vec3(0.03, 0.022, 0.018), crust);
	ROUGHNESS = mix(0.5, 0.9, crust);
	vec2 xz = v_world.xz;
	NORMAL = bump_normal(VERTEX, NORMAL, crust * 0.6 + n2 * 0.4,
		pool_height(xz + dFdx(xz)), pool_height(xz + dFdy(xz)), 1.2, FRONT_FACING);
	EMISSION = fire_lut_color(min(temp, 0.98)) * 1.15;
	ALPHA = sstep(rim, rim * 0.9, r) * step(r, 1.0);
}
