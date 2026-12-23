// Glow laid over any material (material_overlay): coals, charred wood, hot metal, runes, the
// wax around a wick. Noise that breathes, stronger in the gaps, or a soft halo around a point.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled;

#include "res://addons/anyfire/shaders/anyfire_output.gdshaderinc"

uniform vec3 color : source_color = vec3(1.0, 0.22, 0.03);
uniform float energy = 4.0;
uniform float strength : hint_range(0.0, 1.0) = 1.0;
uniform float noise_size = 0.05;      // m
uniform float noise_amount : hint_range(0.0, 1.0) = 1.0;
uniform float coverage : hint_range(0.0, 1.0) = 0.5;
uniform float speed = 0.5;
uniform vec3 centre = vec3(0.0);      // world
uniform float falloff = 0.0;          // m; 0: everywhere

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float vnoise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void fragment() {
	vec3 p = world_pos / noise_size;
	float t = TIME * speed;
	float n = vnoise(p + vec3(0.0, t * 0.6, 0.0)) * 0.6 + vnoise(p * 2.6 - vec3(t, 0.0, t * 0.5)) * 0.4;
	float hot = mix(1.0, smoothstep(1.0 - coverage - 0.25, 1.0 - coverage + 0.3, n), noise_amount);
	if (falloff > 0.0) hot *= exp(-distance(world_pos, centre) / falloff);
	hot *= energy * strength;
	ALBEDO = OUTPUT_IS_SRGB ? to_srgb(to_linear(color) * hot) : color * hot;
	LIGHT_VERTEX = vec3(0.0, 0.0, 1e6);      // no decals on it
}
