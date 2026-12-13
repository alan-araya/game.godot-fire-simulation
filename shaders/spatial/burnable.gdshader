// O corpo que queima (Burnable). O calor, o derretimento ou consumo e a queima de cada
// vértice vêm de texturas escritas pelos compute shaders body_*.comp; a malha guarda a
// forma original e o vértice é deformado aqui. Três aparências (BurnableMaterial.look):
//   0 pedra: textura triplanar, brilho primeiro nas fendas, vira lava
//   1 madeira: escurece em carvão, rachaduras em grade com brasa por dentro, vira cinza
//   2 ferro: metal; perde a pintura, passa pelas cores de revenido (palha, bronze, azul),
//      fica rubro, amarelo e derrete
shader_type spatial;

#include "res://shaders/inc/surface.gdshaderinc"
#include "res://shaders/inc/fire_gi.gdshaderinc"

uniform sampler2D state_tex : filter_nearest, repeat_disable;        // r calor · g derretimento/consumo · b queima · a pico de calor
uniform sampler2D normal_tex : filter_nearest, repeat_disable;       // normal atual
uniform sampler2D base_normal_tex : filter_nearest, repeat_disable;  // normal da forma original
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_normal_map = false;
uniform bool use_orm = false;
// 0 pedra · 1 madeira · 2 ferro
uniform int look = 0;
// para onde o material derretido escorre (base do corpo, no chão)
uniform vec3 base_point = vec3(2.4, 0.0, 0.0);
uniform int deform = 0;
uniform float erode = 0.0;
uniform float melt_point = 0.72;
uniform float ignition = 0.0;
// °C que correspondem a calor 1: converte o calor em cor de corpo negro
uniform float celsius_per_heat = 1380.0;
// true: mantém as normais do modelo (quinas vivas) e só soma a mudança da deformação
uniform bool mesh_normals = true;
// escala das células de carvão da madeira (1 = tora; a ponta da tocha usa células menores)
uniform float char_scale = 1.0;

#include "res://shaders/inc/burnable_deform.gdshaderinc"

varying vec3 v_base;
varying vec3 v_base_n;
varying vec4 v_state;
varying vec3 v_world;
varying vec3 v_world_n;

void vertex() {
	vec4 st = textureLod(state_tex, UV2, 0.0);
	vec3 bn = textureLod(base_normal_tex, UV2, 0.0).xyz;
	vec3 cur_n = textureLod(normal_tex, UV2, 0.0).xyz;
	v_base = VERTEX;
	v_base_n = bn;
	v_state = st;
	VERTEX = displaced(VERTEX, bn, st.y);
	NORMAL = mesh_normals ? normalize(NORMAL + (cur_n - bn)) : normalize(cur_n + vec3(0.0, 1e-5, 0.0));
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_n = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

// temperatura normalizada da LUT de corpo negro (1 ≈ 1900 K) para um calor do corpo
float lut_t(float heat) {
	float kelvin = 293.0 + heat * celsius_per_heat;
	return max(0.0, (kelvin - 800.0) / 1100.0);
}

float rock_height(vec3 p, vec3 n) {
	return height_of(triplanar(albedo_tex, p, n, 0.42).rgb) * 0.7 + height_of(triplanar(albedo_tex, p, n, 1.7).rgb) * 0.3;
}

// cores de revenido do aço (camada de óxido fina): palha → bronze → roxo → azul → cinza
vec3 temper(float celsius) {
	vec3 c = vec3(1.0);
	c = mix(c, vec3(1.25, 1.0, 0.55), sstep(190.0, 230.0, celsius));
	c = mix(c, vec3(0.95, 0.55, 0.3), sstep(230.0, 265.0, celsius));
	c = mix(c, vec3(0.6, 0.3, 0.55), sstep(265.0, 290.0, celsius));
	c = mix(c, vec3(0.3, 0.45, 0.95), sstep(290.0, 320.0, celsius));
	c = mix(c, vec3(0.55, 0.6, 0.65), sstep(330.0, 420.0, celsius));
	return c;
}

// Voronoi 3D: distância ao centro de célula mais próximo e ao segundo mais próximo
vec3 hash3(vec3 p) {
	p = vec3(dot(p, vec3(127.1, 311.7, 74.7)), dot(p, vec3(269.5, 183.3, 246.1)), dot(p, vec3(113.5, 271.9, 124.6)));
	return fract(sin(p) * 43758.5453);
}

vec2 cells(vec3 p) {
	vec3 i = floor(p);
	vec3 fr = fract(p);
	float f1 = 8.0;
	float f2 = 8.0;
	for (int z = -1; z <= 1; z++)
	for (int y = -1; y <= 1; y++)
	for (int x = -1; x <= 1; x++) {
		vec3 g = vec3(float(x), float(y), float(z));
		vec3 r = g + hash3(i + g) - fr;
		float d = dot(r, r);
		if (d < f1) {
			f2 = f1;
			f1 = d;
		} else if (d < f2) {
			f2 = d;
		}
	}
	return vec2(sqrt(f1), sqrt(f2));
}

void fragment() {
	float heat = v_state.x;
	float melt = v_state.y;
	float burn = v_state.z;
	float peak = v_state.w;
	vec3 bn = normalize(v_base_n);
	vec3 nw = normalize(v_world_n);

	if (look == 0) {
		// ---- pedra ----
		vec3 albedo_t = triplanar(albedo_tex, v_base, bn, 0.42).rgb;
		vec3 detail_t = triplanar(albedo_tex, v_base, bn, 1.7).rgb;
		float height = height_of(albedo_t) * 0.7 + height_of(detail_t) * 0.3;
		// rachaduras: linhas onde o ruído cruza 0.5
		float crack_n = fire_noise_a(v_base * 0.55 + vec3(0.0, fire_time * 0.012, 0.0));
		float fine_n = fire_noise_a(v_base * 1.9 + vec3(fire_time * 0.02, 0.0, 0.0));
		float cracks = sstep(0.42, 0.5, crack_n) * sstep(0.58, 0.5, crack_n);
		float heat_vis = heat * (0.62 + cracks * 0.5 + (fine_n - 0.5) * 0.35 + (1.0 - height) * 0.25) + melt * 0.35;
		float charred = sstep(0.05, 0.5, heat + melt);
		vec3 albedo = albedo_t * (detail_t * 1.3 + 0.3) * 0.85 * (1.0 - charred * 0.72);
		ALBEDO = albedo;
		ROUGHNESS = mix(0.92 - height * 0.2, 0.28, sstep(0.55, 1.0, heat));
		// pedra quente fica lisa: o relevo some conforme vira lava
		float bump_scale = mix(3.0, 0.6, sstep(0.6, 1.0, heat));
		NORMAL = bump_normal(VERTEX, NORMAL, height,
			rock_height(v_base + dFdx(v_base), bn), rock_height(v_base + dFdy(v_base), bn), bump_scale, FRONT_FACING);
		EMISSION = fire_lut_color(min(heat_vis, 1.05)) * 1.15
			+ fire_gi(v_world, nw) * albedo * 1.6
			+ albedo * scene_ambient(nw);
	} else {
		vec3 base = texture(albedo_tex, UV).rgb;
		vec3 orm = use_orm ? texture(orm_tex, UV).rgb : vec3(1.0, 0.8, 0.0);
		if (use_normal_map) {
			NORMAL_MAP = texture(normal_map, UV).rgb;
		}
		float celsius = 20.0 + heat * celsius_per_heat;
		// tinta queimada, óxido e carvão ficam: usam o pico de calor, não o calor de agora
		float peak_c = 20.0 + peak * celsius_per_heat;
		vec3 albedo;
		float rough = orm.g;
		float metal = orm.b;
		vec3 glow = vec3(0.0);

		if (look == 1) {
			// ---- madeira ----
			// carvão em células ("couro de jacaré"): Voronoi alongado no sentido do veio;
			// a borda entre células é a rachadura, onde a brasa aparece
			vec2 f = cells(v_base * vec3(8.5, 3.4, 8.5) * char_scale);
			float edge = f.y - f.x;
			float crack = 1.0 - sstep(0.03, 0.14, edge);
			float scorch = sstep(ignition * 0.45, ignition * 1.05, peak);
			float coal = max(scorch, sstep(0.0, 0.15, melt));
			float ash = sstep(0.7, 1.0, melt);
			// o carvão fica preto e fosco; as células velhas acinzentam
			vec3 char_col = vec3(0.025, 0.022, 0.02) * (0.7 + sstep(0.0, 0.4, edge) * 0.6);
			albedo = mix(base, char_col * (1.0 - crack * 0.7), coal);
			albedo = mix(albedo, vec3(0.3, 0.29, 0.27) * (1.0 - crack * 0.8), ash);
			rough = mix(rough, 0.97, coal);
			metal = 0.0;
			// brasa: só nas rachaduras enquanto queima, tremulando; o carvão entre elas
			// avermelha de leve só quando está bem quente
			float flick = fire_noise_a(v_base * 2.3 * char_scale + vec3(0.0, fire_time * 0.35, fire_time * 0.2) * sqrt(char_scale));
			float ember = burn * crack * (0.35 + flick * 1.1) * (1.0 - ash * 0.6);
			glow = fire_lut_color(0.3 + ember * 0.25) * ember * 1.4
				+ fire_lut_color(min(lut_t(heat), 0.3)) * coal * (1.0 - crack) * 0.08;
		} else {
			// ---- ferro ----
			// a pintura queima a partir de ~180 °C; depois o óxido muda de cor e escurece
			float paint_gone = sstep(170.0, 360.0, peak_c);
			vec3 iron = vec3(0.32, 0.31, 0.3) * (0.6 + height_of(base) * 0.6);
			albedo = mix(base, iron, paint_gone * (1.0 - metal * 0.5)) * mix(vec3(1.0), temper(peak_c), 0.75);
			albedo = mix(albedo, vec3(0.09, 0.085, 0.08), sstep(450.0, 700.0, peak_c) * 0.8);
			metal = mix(metal, 0.65, paint_gone);
			rough = mix(rough, 0.55, sstep(400.0, 800.0, peak_c));
			// rubro → laranja → amarelo; o que derrete brilha mais e fica liso
			glow = fire_lut_color(lut_t(heat) + melt * 0.25) * 1.3;
			rough = mix(rough, 0.2, melt);
		}

		ALBEDO = albedo;
		METALLIC = metal;
		ROUGHNESS = rough;
		AO = orm.r;
		float diffuse = 1.0 - metal * 0.8;
		EMISSION = glow
			+ fire_gi(v_world, nw) * albedo * 1.6 * diffuse
			+ albedo * scene_ambient(nw) * diffuse;
	}
}
