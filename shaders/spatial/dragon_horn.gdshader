// Chifres, espinhos e garras: queratina escura na base, osso na ponta, com anéis.
// UV.y vai de 0 (base) a 1 (ponta).
shader_type spatial;

#include "res://shaders/inc/surface.gdshaderinc"
#include "res://shaders/inc/fire_gi.gdshaderinc"

varying vec3 v_world;
varying vec3 v_world_n;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_n = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

float rings_at(float t) {
	return sin(t * 70.0) * 0.5 + 0.5;
}

void fragment() {
	float t = UV.y;
	float rings = rings_at(t);
	vec3 col = mix(vec3(0.06, 0.045, 0.04), vec3(0.5, 0.41, 0.3), sstep(0.1, 0.95, t)) * (rings * 0.25 + 0.75);

	ALBEDO = col;
	ROUGHNESS = 0.5 - t * 0.2;
	// (no original o bumpMap destes anéis não tem efeito: a altura não vem de textura)

	vec3 nw = normalize(v_world_n);
	EMISSION = fire_gi(v_world, nw) * col * 0.9 + col * scene_ambient(nw);
}
