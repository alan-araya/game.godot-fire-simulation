// Cabeça e membros do dragão: escamas triplanares, parte de baixo avermelhada.
shader_type spatial;

#include "res://shaders/inc/surface.gdshaderinc"
#include "res://shaders/inc/fire_gi.gdshaderinc"

const vec3 SKIN_TINT = vec3(0.66, 0.55, 0.52);
const vec3 RED_TINT = vec3(1.25, 0.34, 0.3);

uniform sampler2D scales_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
// escala da textura (1.7 na cabeça, 0.85 nos membros)
uniform float tex_scale = 1.0;

varying vec3 v_local;
varying vec3 v_local_n;
varying vec3 v_world;
varying vec3 v_world_n;

void vertex() {
	v_local = VERTEX;
	v_local_n = NORMAL;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_n = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	vec3 ln = normalize(v_local_n);
	vec3 tex = triplanar(scales_tex, v_local, ln, tex_scale).rgb;
	float h = height_of(tex);
	float under = sstep(-0.3, -0.8, ln.y) * 0.75;
	vec3 albedo = tex * mix(SKIN_TINT, RED_TINT, under) * 1.6;

	ALBEDO = albedo;
	ROUGHNESS = 0.72 - h * 0.4;
	NORMAL = bump_normal(VERTEX, NORMAL, h,
		height_of(triplanar(scales_tex, v_local + dFdx(v_local), ln, tex_scale).rgb),
		height_of(triplanar(scales_tex, v_local + dFdy(v_local), ln, tex_scale).rgb), 2.8, FRONT_FACING);

	vec3 nw = normalize(v_world_n);
	EMISSION = fire_gi(v_world, nw) * albedo * 0.9 + albedo * scene_ambient(nw);
}
