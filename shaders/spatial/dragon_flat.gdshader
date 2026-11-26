// Dentes e língua: cor lisa, com um brilho próprio que acende junto com o sopro.
shader_type spatial;

#include "res://shaders/inc/surface.gdshaderinc"
#include "res://shaders/inc/fire_gi.gdshaderinc"

uniform vec3 base_color = vec3(0.7, 0.63, 0.5);
uniform float roughness = 0.32;
// brilho somado quando ele cospe fogo (× fire_breath)
uniform vec3 breath_glow = vec3(1.3, 0.32, 0.03);
// quanto da luz do fogo da cena entra como emissão
uniform float gi_amount = 0.6;

varying vec3 v_world;
varying vec3 v_world_n;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_n = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	ALBEDO = base_color;
	ROUGHNESS = roughness;
	vec3 nw = normalize(v_world_n);
	EMISSION = fire_gi(v_world, nw) * gi_amount + breath_glow * fire_breath + base_color * scene_ambient(nw);
}
