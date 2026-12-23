// One spark: a quad stretched along its motion that cools from yellow to dark red.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

#include "res://addons/anyfire/shaders/anyfire_output.gdshaderinc"

uniform float size = 0.006;
uniform float glow = 8.0;
uniform sampler2D ramp : filter_linear, repeat_disable;
uniform float t_max = 2.2;
uniform float stretch = 0.02;

varying float heat;

void vertex() {
	vec3 centre = MODEL_MATRIX[3].xyz;
	vec3 vel = MODEL_MATRIX[1].xyz;
	heat = COLOR.a;
	float s = size * INSTANCE_CUSTOM.y * mix(0.4, 1.0, heat);
	vec3 to_eye = CAMERA_POSITION_WORLD - centre;
	// never thinner than a pixel and a half: far sparks dim instead of flickering
	float pixel = length(to_eye) * 1.4 / (VIEWPORT_SIZE.y * PROJECTION_MATRIX[1][1]);
	float w = max(s, pixel);
	heat *= s / w;
	vec3 along = normalize(vel + vec3(0.0, 1e-4, 0.0));
	vec3 side = normalize(cross(along, to_eye) + vec3(1e-5));
	float len = w + length(vel) * stretch;
	vec3 world = centre + side * VERTEX.x * w * 2.0 + along * VERTEX.y * len * 2.0;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
}

void fragment() {
	vec2 d = UV * 2.0 - 1.0;
	float shape = exp(-dot(d, d) * 3.0);
	vec3 c = textureLod(ramp, vec2(mix(0.35, 1.15, COLOR.a) / t_max, 0.5), 0.0).rgb * glow * shape * heat;
	ALBEDO = OUTPUT_IS_SRGB ? to_srgb(c) : c;
	LIGHT_VERTEX = vec3(0.0, 0.0, 1e6);      // no decals on it
}
