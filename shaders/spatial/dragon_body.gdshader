// Corpo, pescoço e cauda do dragão: um tubo montado aqui, no shader de vértice,
// sobre a espinha animada (200 amostras enviadas a cada frame). No original o
// tubo era refeito na CPU; em GDScript isso custaria caro demais.
//
// A malha só carrega UV: x = volta (0 = dorso, 0.5 = barriga), y = posição ao
// longo da espinha (0 = ponta da cauda, 1 = nuca).
// Escamas no dorso e nos flancos, escudos vermelhos na barriga; a garganta acende
// nas frestas entre os escudos quando ele cospe fogo.
shader_type spatial;

#include "res://shaders/inc/surface.gdshaderinc"
#include "res://shaders/inc/fire_gi.gdshaderinc"

const int SPINE_N = 200;
const float RINGS = 150.0;
const float SEGS = 28.0;
// repetições da textura em volta / ao longo do corpo
const float BODY_U = 8.0;
const float BODY_V = 22.0;
const vec3 SKIN_TINT = vec3(0.66, 0.55, 0.52);

uniform vec3 spine[200];
uniform float breath = 0.0;
uniform sampler2D scales_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D belly_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 v_world;
varying vec3 v_world_n;

// raio ao longo da espinha (cauda fina, tronco grosso, pescoço): os mesmos pontos de Dragon.PROFILE
const float PT[11] = {0.00, 0.15, 0.3, 0.42, 0.5, 0.6, 0.7, 0.77, 0.84, 0.93, 1.0};
const float PR[11] = {0.035, 0.19, 0.4, 0.82, 1.1, 1.24, 1.08, 0.68, 0.47, 0.38, 0.34};

float radius_at(float t) {
	for (int i = 0; i < 10; i++) {
		if (t <= PT[i + 1]) {
			float k = (t - PT[i]) / (PT[i + 1] - PT[i]);
			return PR[i] + (PR[i + 1] - PR[i]) * k * k * (3.0 - 2.0 * k);
		}
	}
	return PR[10];
}

vec3 tube_point(float t, float ang, float cap) {
	float f = clamp(t, 0.0, 1.0) * float(SPINE_N - 1);
	int i0 = min(SPINE_N - 2, int(floor(f)));
	vec3 p = mix(spine[i0], spine[i0 + 1], f - float(i0));
	vec3 tangent = normalize(spine[min(SPINE_N - 1, i0 + 2)] - spine[max(0, i0 - 1)]);
	vec3 side = cross(tangent, vec3(0.0, 1.0, 0.0));
	if (dot(side, side) < 1e-5) {
		side = vec3(0.0, 0.0, 1.0);
	}
	side = normalize(side);
	vec3 up = normalize(cross(side, tangent));

	// peito fundo com quilha; ele incha ao respirar e ao cuspir fogo
	float r = radius_at(t);
	float chest = exp(-pow((t - 0.63) / 0.09, 2.0));
	float swell = 1.0 + chest * breath;
	float rx = r * (0.96 + chest * 0.08) * swell;
	float ry = r * (0.96 + chest * 0.1) * swell;
	float c = cos(ang);
	float s = sin(ang);
	float top = pow(max(c, 0.0), 6.0) * 0.2;                 // crista no dorso
	float low = pow(max(-c, 0.0), 3.0) * chest * 0.16;       // quilha do peito
	return p + up * (c * ry * (1.0 + top + low) * cap) + side * (s * rx * cap);
}

void vertex() {
	float t = UV.y;
	float ang = UV.x * TAU;
	float cap = (t < 0.5 / RINGS || t > 1.0 - 0.5 / RINGS) ? 0.02 : 1.0;
	vec3 p = tube_point(t, ang, cap);

	// normal por diferenças entre anéis e segmentos vizinhos
	float dt = 1.0 / (RINGS - 1.0);
	float da = TAU / SEGS;
	vec3 d_ang = tube_point(t, ang + da, cap) - tube_point(t, ang - da, cap);
	vec3 d_len = tube_point(min(t + dt, 1.0), ang, cap) - tube_point(max(t - dt, 0.0), ang, cap);
	vec3 n = cross(d_ang, d_len);
	n = dot(n, n) > 1e-14 ? normalize(n) : vec3(0.0, 1.0, 0.0);

	VERTEX = p;
	NORMAL = n;
	v_world = (MODEL_MATRIX * vec4(p, 1.0)).xyz;
	v_world_n = normalize(mat3(MODEL_MATRIX) * n);
}

// peso dos escudos da barriga em função da posição em volta do corpo
float belly_at(float around) {
	return sstep(0.165, 0.115, abs(around - 0.5));
}

vec2 scute_uv(vec2 uv) {
	return vec2((uv.x - 0.5) * 2.4 + 0.5, uv.y * BODY_V * 0.34);
}

float body_height(vec2 uv) {
	float sc = height_of(tex3(scales_tex, uv * vec2(BODY_U, BODY_V)).rgb);
	float st = height_of(tex3(belly_tex, scute_uv(uv)).rgb);
	return mix(sc, st, belly_at(uv.x));
}

void fragment() {
	float belly = belly_at(UV.x);
	vec3 sc = tex3(scales_tex, UV * vec2(BODY_U, BODY_V)).rgb;
	vec3 st = tex3(belly_tex, scute_uv(UV)).rgb;

	vec3 albedo = mix(sc * SKIN_TINT * 1.6, st * 1.1, belly);
	float h = mix(height_of(sc), height_of(st), belly);

	ALBEDO = albedo;
	ROUGHNESS = mix(0.74 - h * 0.4, 0.5 - h * 0.2, belly);
	NORMAL = bump_normal(VERTEX, NORMAL, h, body_height(UV + dFdx(UV)), body_height(UV + dFdy(UV)), mix(2.8, 3.6, belly), FRONT_FACING);

	// garganta: o fogo aparece nas frestas entre os escudos, do peito até o queixo
	float along = sstep(0.72, 0.97, UV.y);
	float gaps = sstep(0.075, 0.025, height_of(st));
	vec3 glow = vec3(3.0, 0.55, 0.04) * (gaps + 0.035) * belly * along * fire_breath;

	vec3 nw = normalize(v_world_n);
	EMISSION = fire_gi(v_world, nw) * albedo * 0.9 + glow + albedo * scene_ambient(nw);
}
