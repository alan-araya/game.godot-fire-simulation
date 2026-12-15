// Aço polido que reflete o fogo simulado (o escudo de aço do corredor).
//
// O reflexo tem três fontes:
//   - as luzes: a direcional (luz de estúdio) pelo GGX abaixo. As luzes pontuais das tochas
//     são a chama aproximada por uma esfera: no aço polido o realce delas vira um disco branco
//     estourado em cima da chama. Elas entram só com `omni_specular` (0 por padrão): quem
//     aparece no lugar é a chama de verdade, abaixo;
//   - o resto do corredor: reflexo em espaço de tela (SSR do Environment) e, fora da tela, a
//     sonda de reflexo do escudo (ReflectionProbe, capturada uma vez);
//   - a chama: o fogo é desenhado depois da cena (CompositorEffect), então nem o SSR nem a sonda
//     o enxergam. Aqui o raio refletido atravessa os blocos da grade das tochas, na mesma conta do
//     raymarch (volume_march.comp: emissão e absorção juntas, a mesma LUT de corpo negro), e a
//     chama que ele encontra entra como emissão, pesada pelo Fresnel do metal.
// Corridor._setup_steel preenche os uniforms fire_* (as instâncias são as do raymarch).
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://shaders/inc/surface.gdshaderinc"
#include "res://shaders/inc/fire_gi.gdshaderinc"

#define MAX_INSTANCES 16

// cor do aço (F0 do metal) e rugosidade da face polida e do aro/verso escovado (COLOR.r = 1)
uniform vec3 steel : source_color = vec3(0.78, 0.79, 0.82);
uniform float rough_face : hint_range(0.0, 1.0) = 0.06;
uniform float rough_rim : hint_range(0.0, 1.0) = 0.28;
// ondulação de martelo: o reflexo não sai perfeito como num espelho de vidro
uniform float hammer : hint_range(0.0, 0.1) = 0.018;
uniform float hammer_scale = 26.0;
// realce das luzes pontuais (as tochas): 0 = só a chama refletida; 1 = o realce do Godot
uniform float omni_specular : hint_range(0.0, 1.0) = 0.0;

// ---- chama refletida ----
uniform float fire_reflect : hint_range(0.0, 4.0) = 1.0;
uniform sampler3D fire_gas : filter_linear, repeat_disable;
uniform int fire_count = 0;
// por instância: 3 linhas da transformação mundo → simulação e o canto do bloco (como volume_march)
uniform vec4 fire_inst[64];
uniform vec3 fire_tile = vec3(1.0);
uniform vec3 fire_box_min = vec3(0.0);
uniform vec3 fire_box_size = vec3(1.0);
// espessura da fumaça, borda da fumaça, corpo da chama, brilho (FireVolumeEffect.look)
uniform vec4 fire_look = vec4(0.9, 0.35, 7.0, 2.0);
// frente de chama, compressão do brilho (hold_hue), -, -
uniform vec4 fire_look2 = vec4(0.3, 0.35, 0.0, 0.0);
uniform int fire_steps = 40;

varying vec3 v_obj;
varying float v_rim;

void vertex() {
	v_obj = VERTEX;
	v_rim = COLOR.r;
}

// ruído de valor 3D (marteladas suaves)
float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash13(i), hash13(i + vec3(1, 0, 0)), f.x), mix(hash13(i + vec3(0, 1, 0)), hash13(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash13(i + vec3(0, 0, 1)), hash13(i + vec3(1, 0, 1)), f.x), mix(hash13(i + vec3(0, 1, 1)), hash13(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

// a chama ao longo do raio (mundo): rgb = luz recolhida, a = quanto passa
vec4 march_fire(vec3 ro, vec3 rd) {
	vec3 color = vec3(0.0);
	float trans = 1.0;
	int n = min(fire_count, MAX_INSTANCES);
	for (int k = 0; k < n; k++) {
		vec4 r0 = fire_inst[k * 4];
		vec4 r1 = fire_inst[k * 4 + 1];
		vec4 r2 = fire_inst[k * 4 + 2];
		vec3 corner = fire_inst[k * 4 + 3].xyz;
		vec3 o = vec3(dot(r0.xyz, ro) + r0.w, dot(r1.xyz, ro) + r1.w, dot(r2.xyz, ro) + r2.w);
		vec3 d = vec3(dot(r0.xyz, rd), dot(r1.xyz, rd), dot(r2.xyz, rd));
		vec3 inv = 1.0 / (d + vec3(0.00001));
		vec3 t0 = (corner - o) * inv;
		vec3 t1 = (corner + fire_tile - o) * inv;
		vec3 a = min(t0, t1);
		vec3 b = max(t0, t1);
		float tn = max(max(max(a.x, a.y), a.z), 0.0);
		float tf = min(min(b.x, b.y), b.z);
		if (tf <= tn) continue;
		// os blocos não se sobrepõem: somar um depois do outro basta (sem ordenar; os
		// raios refletidos quase nunca cruzam duas chamas)
		float dl = (tf - tn) / float(fire_steps);
		float t = tn + dl * 0.5;
		for (int i = 0; i < fire_steps; i++) {
			vec3 uvw = (o + d * t - fire_box_min) / fire_box_size;
			vec4 s = textureLod(fire_gas, uvw, 0.0);
			float smoke = s.x * 1.9;
			float sigma = smoke * smoke / (smoke + fire_look.y) * fire_look.x
				+ sstep(0.12, 0.34, s.y) * s.y * fire_look.z;
			if (sigma > 0.01) {
				vec3 emission = fire_lut_color(s.y) * fire_look.w * (s.w * fire_look2.x + 1.0);
				float seg = exp(-sigma * dl);
				color += emission * (1.0 - seg) * trans;
				trans *= seg;
			}
			t += dl;
		}
	}
	// mesma compressão do raymarch: o fogo espesso fica laranja em vez de creme
	color /= max(max(color.x, color.y), color.z) * fire_look2.y + 1.0;
	return vec4(color, trans);
}

void fragment() {
	float rim = COLOR.r;
	// marteladas: pequena inclinação da normal (no espaço do objeto, presas ao escudo)
	vec3 q = v_obj * hammer_scale;
	vec3 bump = vec3(vnoise(q) - 0.5, vnoise(q + vec3(17.3, 5.1, 9.7)) - 0.5, 0.0) * hammer * (1.0 - rim * 0.5);
	vec3 n_view = normalize(NORMAL + (VIEW_MATRIX * MODEL_MATRIX * vec4(bump, 0.0)).xyz);
	NORMAL = n_view;

	ALBEDO = steel * mix(1.0, 0.82, rim);
	METALLIC = 1.0;
	ROUGHNESS = mix(rough_face, rough_rim, rim);
	SPECULAR = 0.5;

	if (fire_reflect > 0.0 && fire_count > 0) {
		vec3 p = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		vec3 nw = normalize((INV_VIEW_MATRIX * vec4(n_view, 0.0)).xyz);
		vec3 v = normalize(p - CAMERA_POSITION_WORLD);
		vec3 r = reflect(v, nw);
		vec4 f = march_fire(p + nw * 0.01, r);
		// Fresnel de Schlick com o F0 do aço; o aro escovado espalha (reflexo mais fraco)
		float c = clamp(dot(-v, nw), 0.0, 1.0);
		vec3 fres = ALBEDO + (vec3(1.0) - ALBEDO) * pow(1.0 - c, 5.0);
		EMISSION = f.rgb * fres * fire_reflect * mix(1.0, 0.35, rim);
	}
}

// Especular GGX (o mesmo modelo do Godot): metal não tem difusa.
void light() {
	// o aro escovado (áspero) guarda um pouco do realce: a chama refletida nele quase não aparece
	float k = LIGHT_IS_DIRECTIONAL ? 1.0 : mix(omni_specular, 0.6, v_rim);
	float ndl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	if (k > 0.0 && ndl > 0.0) {
		vec3 h = normalize(LIGHT + VIEW);
		float ndh = clamp(dot(NORMAL, h), 0.0, 1.0);
		float ndv = clamp(dot(NORMAL, VIEW), 1e-4, 1.0);
		float a = max(ROUGHNESS * ROUGHNESS, 0.002);
		float a2 = a * a;
		float dd = ndh * ndh * (a2 - 1.0) + 1.0;
		float d = a2 / (PI * dd * dd);
		float vis = 0.5 / (ndl * sqrt(ndv * ndv * (1.0 - a2) + a2) + ndv * sqrt(ndl * ndl * (1.0 - a2) + a2));
		float lh = clamp(dot(LIGHT, h), 0.0, 1.0);
		vec3 f = ALBEDO + (vec3(1.0) - ALBEDO) * pow(1.0 - lh, 5.0);
		SPECULAR_LIGHT += d * vis * f * ndl * ATTENUATION * LIGHT_COLOR * k;
	}
}
