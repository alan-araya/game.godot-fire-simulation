// Membrana da asa: fina, dos dois lados. A luz do fogo atravessa e ela acende em vermelho.
shader_type spatial;
render_mode cull_disabled;

#include "res://shaders/inc/surface.gdshaderinc"
#include "res://shaders/inc/fire_gi.gdshaderinc"

uniform sampler2D wing_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 v_world;
varying vec3 v_world_n;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_n = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	vec2 wuv = UV * vec2(2.2, 2.6);
	vec3 t = tex3(wing_tex, wuv).rgb;
	// mais escura junto aos ossos (bordas do painel) e na raiz
	float shade = smoothstep(0.0, 0.18, UV.y) * 0.55 + 0.45;
	vec3 albedo = t * vec3(1.5, 1.2, 1.2) * shade;

	ALBEDO = albedo;
	ROUGHNESS = 0.66 - height_of(t) * 0.25;
	NORMAL = bump_normal(VERTEX, NORMAL, height_of(t),
		height_of(tex3(wing_tex, wuv + dFdx(wuv)).rgb), height_of(tex3(wing_tex, wuv + dFdy(wuv)).rgb), 1.8, FRONT_FACING);

	vec3 nw = normalize(v_world_n) * (FRONT_FACING ? 1.0 : -1.0);
	EMISSION = fire_gi(v_world, vec3(0.0)) * (albedo * vec3(2.0, 0.75, 0.55)) * 1.6 + albedo * scene_ambient(nw);
}
