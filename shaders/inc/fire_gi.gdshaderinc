// Iluminação global do fogo: as superfícies leem os volumes de luz difundidos pela
// simulação, então o clarão acompanha as chamas de verdade.
// As texturas são uniforms globais (project.godot > shader_globals), preenchidos em main.gd.

global uniform sampler3D fire_light_near : filter_linear, repeat_disable;
global uniform sampler3D fire_light_far : filter_linear, repeat_disable;
global uniform sampler3D fire_noise : filter_linear, repeat_enable;
global uniform sampler2D fire_lut : filter_linear, repeat_disable;
// fração do fogo que cada ponto enxerga (sombra por ray tracing, light_rt.comp)
global uniform sampler3D fire_light_vis : filter_linear, repeat_disable;
// 0 = sem sombra (GPU sem ray tracing ou efeito desligado) · 1 = sombra total
global uniform float fire_rt_strength;
global uniform float fire_gi_gain;
global uniform float fire_time;
global uniform float fire_studio;
// 0..1: envelope do sopro do dragão (garganta, olhos e boca acendem)
global uniform float fire_breath;

// caixa da simulação: a mesma de FireConfig.BOX_MIN / BOX_SIZE
const vec3 FIRE_BOX_MIN = vec3(-6.0, 0.0, -4.0);
const vec3 FIRE_BOX_SIZE = vec3(16.0, 8.0, 8.0);
const float FIRE_LUT_TMAX = 2.0;

vec3 fire_gi(vec3 world_pos, vec3 world_normal) {
	vec3 uvw = (world_pos + world_normal * 0.35 - FIRE_BOX_MIN) / FIRE_BOX_SIZE;
	vec3 edge = min(uvw, vec3(1.0) - uvw);
	float inside = smoothstep(-0.02, 0.06, min(edge.x, min(edge.y + 0.06, edge.z)));
	vec3 at = clamp(uvw, vec3(0.0), vec3(1.0));
	// luz próxima com teto suave (não estoura junto da chama) + luz distante que atravessa a cena
	vec3 near_light = textureLod(fire_light_near, at, 0.0).rgb;
	vec3 far_light = textureLod(fire_light_far, at, 0.0).rgb;
	float vis = mix(1.0, textureLod(fire_light_vis, at, 0.0).r, fire_rt_strength);
	return (near_light / (near_light.x * 1.6 + 1.0) + far_light * 1.6) * inside * fire_gi_gain * vis;
}

// cor de corpo negro para uma temperatura normalizada
vec3 fire_lut_color(float t) {
	return textureLod(fire_lut, vec2(t / FIRE_LUT_TMAX, 0.5), 0.0).rgb;
}

float fire_noise_a(vec3 p) {
	return texture(fire_noise, p).a;
}

// Luz ambiente da cena: céu noturno por cima, chão por baixo (a HemisphereLight do
// original) e, com a tecla L, a luz de estúdio. Multiplique pelo albedo e some à emissão.
vec3 scene_ambient(vec3 world_normal) {
	const vec3 SKY = vec3(0.0232, 0.0356, 0.0844);
	const vec3 GROUND = vec3(0.0060, 0.0037, 0.0030);
	const vec3 STUDIO = vec3(0.480, 0.552, 0.686);
	vec3 hemi = mix(GROUND, SKY, world_normal.y * 0.5 + 0.5) * (1.1 / PI);
	return hemi + STUDIO * (2.6 / PI) * fire_studio;
}
