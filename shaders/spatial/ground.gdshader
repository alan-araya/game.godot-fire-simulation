// Chão: textura em duas escalas, mancha de queimado em volta da pedra, luz do fogo
// lida do volume da simulação e névoa exponencial ao quadrado até o horizonte.
shader_type spatial;

#include "res://shaders/inc/surface.gdshaderinc"
#include "res://shaders/inc/fire_gi.gdshaderinc"

uniform sampler2D ground_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
// 0..1: quanto o chão ao redor da pedra já queimou
uniform float scorch = 0.0;
uniform vec2 rock_xz = vec2(2.4, 0.0);

const vec3 FOG_COLOR = vec3(0.00213, 0.00243, 0.00335);
const float FOG_DENSITY = 0.011;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float ground_height(vec2 guv) {
	return height_of(tex3(ground_tex, guv).rgb) * 0.9
		+ height_of(tex3(ground_tex, guv * 0.23 + vec2(0.37, 0.11)).rgb) * 0.6;
}

void fragment() {
	vec2 guv = world_pos.xz * 0.22;
	vec3 ga = tex3(ground_tex, guv).rgb;
	vec3 gb = tex3(ground_tex, guv * 0.23 + vec2(0.37, 0.11)).rgb;
	vec3 gcol = ga * (gb * 1.6 + 0.25);

	// mancha de queimado sob o jato e ao redor da pedra
	vec2 to_rock = world_pos.xz - rock_xz;
	float burn_mask = sstep(6.5, 1.0, length(to_rock * vec2(0.7, 1.0))) * scorch;

	vec3 albedo = gcol * 0.55 * (1.0 - burn_mask * 0.8);
	ALBEDO = albedo;
	ROUGHNESS = 0.95 - height_of(ga) * 0.25;

	float h0 = height_of(ga) * 0.9 + height_of(gb) * 0.6;
	NORMAL = bump_normal(VERTEX, NORMAL, h0, ground_height(guv + dFdx(guv)), ground_height(guv + dFdy(guv)), 2.2, FRONT_FACING);

	const vec3 UP = vec3(0.0, 1.0, 0.0);
	EMISSION = fire_gi(world_pos, UP) * gcol * 1.4 + albedo * scene_ambient(UP);

	float d = length(VERTEX) * FOG_DENSITY;
	FOG = vec4(FOG_COLOR, 1.0 - exp(-d * d));
}
