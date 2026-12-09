// Pedra das colunas da cena de demonstração da sombra por ray tracing (--rt-demo).
// Recebe a luz do fogo pelo mesmo caminho dos outros materiais (fire_gi), então
// a face voltada para o jato acende e a de trás só escurece se a TLAS a tapar.
shader_type spatial;

#include "res://shaders/inc/surface.gdshaderinc"
#include "res://shaders/inc/fire_gi.gdshaderinc"

uniform sampler2D stone_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 col = triplanar(stone_tex, world_pos, world_normal, 0.6).rgb;
	vec3 albedo = col * 0.6;
	ALBEDO = albedo;
	ROUGHNESS = 0.9;
	EMISSION = fire_gi(world_pos, world_normal) * col * 1.4 + albedo * scene_ambient(world_normal);
}
