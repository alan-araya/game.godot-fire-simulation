// A pedra. O calor e o derretimento de cada vértice vêm de texturas escritas pelos
// compute shaders rock_*.comp; a malha guarda a forma original e o vértice é
// deslocado aqui (escorre para a base). O brilho aparece primeiro nas fendas e
// depois toma a superfície.
shader_type spatial;

#include "res://shaders/inc/surface.gdshaderinc"
#include "res://shaders/inc/fire_gi.gdshaderinc"

uniform sampler2D state_tex : filter_nearest, repeat_disable;        // r calor · g derretimento
uniform sampler2D normal_tex : filter_nearest, repeat_disable;       // normal atual
uniform sampler2D base_normal_tex : filter_nearest, repeat_disable;  // normal da forma original
uniform sampler2D rock_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
// para onde a lava escorre
uniform vec3 base_point = vec3(2.4, 0.0, 0.0);

varying vec3 v_base;
varying vec3 v_base_n;
varying vec2 v_state;
varying vec3 v_world;
varying vec3 v_world_n;

// a mesma conta de shaders/compute/inc/rock_common.glslinc
vec3 displaced(vec3 b, float m) {
	float s = m * m * (3.0 - 2.0 * m);
	float k = 1.0 - s * 0.985;
	float sag = m * (1.0 - m) * 0.9;
	return vec3(
		base_point.x + (b.x - base_point.x) * (k + sag * 0.12),
		max(0.015, base_point.y + (b.y - base_point.y) * k * (1.0 - sag * 0.55)),
		base_point.z + (b.z - base_point.z) * (k + sag * 0.12));
}

void vertex() {
	vec2 st = textureLod(state_tex, UV2, 0.0).xy;
	v_base = VERTEX;
	v_base_n = textureLod(base_normal_tex, UV2, 0.0).xyz;
	v_state = st;
	VERTEX = displaced(VERTEX, st.y);
	NORMAL = normalize(textureLod(normal_tex, UV2, 0.0).xyz + vec3(0.0, 1e-5, 0.0));
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_n = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

float rock_height(vec3 p, vec3 n) {
	return height_of(triplanar(rock_tex, p, n, 0.42).rgb) * 0.7 + height_of(triplanar(rock_tex, p, n, 1.7).rgb) * 0.3;
}

void fragment() {
	float heat = v_state.x;
	float melt = v_state.y;
	vec3 bn = normalize(v_base_n);

	vec3 albedo_tex = triplanar(rock_tex, v_base, bn, 0.42).rgb;
	vec3 detail_tex = triplanar(rock_tex, v_base, bn, 1.7).rgb;
	float height = height_of(albedo_tex) * 0.7 + height_of(detail_tex) * 0.3;

	// rachaduras: linhas onde o ruído cruza 0.5
	float crack_n = fire_noise_a(v_base * 0.55 + vec3(0.0, fire_time * 0.012, 0.0));
	float fine_n = fire_noise_a(v_base * 1.9 + vec3(fire_time * 0.02, 0.0, 0.0));
	float cracks = sstep(0.42, 0.5, crack_n) * sstep(0.58, 0.5, crack_n);
	float heat_vis = heat * (0.62 + cracks * 0.5 + (fine_n - 0.5) * 0.35 + (1.0 - height) * 0.25) + melt * 0.35;

	float charred = sstep(0.05, 0.5, heat + melt);
	vec3 albedo = albedo_tex * (detail_tex * 1.3 + 0.3) * 0.85 * (1.0 - charred * 0.72);

	ALBEDO = albedo;
	ROUGHNESS = mix(0.92 - height * 0.2, 0.28, sstep(0.55, 1.0, heat));
	// pedra quente fica lisa: o relevo some conforme vira lava
	float bump_scale = mix(3.0, 0.6, sstep(0.6, 1.0, heat));
	NORMAL = bump_normal(VERTEX, NORMAL, height,
		rock_height(v_base + dFdx(v_base), bn), rock_height(v_base + dFdy(v_base), bn), bump_scale, FRONT_FACING);

	vec3 nw = normalize(v_world_n);
	EMISSION = fire_lut_color(min(heat_vis, 1.05)) * 1.15
		+ fire_gi(v_world, nw) * albedo * 1.6
		+ albedo * scene_ambient(nw);
}
