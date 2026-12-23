// Sparks of an explosion: a halo of fine ones that the air stops at once, and heavier ones that fly
// in arcs, bounce and go out on the ground. Each is a streak from where it was when the shutter
// opened to where it is now.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

#include "res://addons/anyfire/shaders/anyfire_output.gdshaderinc"
#include "res://addons/anyfire/shaders/anyfire_blast.gdshaderinc"

uniform sampler2D ramp : filter_linear, repeat_disable;
uniform float t_max = 2.2;
uniform float glow = 12.0;
uniform float shutter = 0.02;      // s

varying flat vec2 heat;            // temperature, brightness
varying vec2 across;               // in widths, from the axis of the streak
varying flat float half_length;    // in widths

vec3 where(uint id, float t, out float rest) {
	vec3 way = way_out(rnd(id, 2u), rnd(id, 3u));
	float a = rnd(id, 4u);
	float b = rnd(id, 5u);
	vec3 v;
	if (rnd(id, 1u) < 0.28) {
		// heavy
		way = normalize(way + vec3(0.0, 0.35, 0.0));
		return thrown(way * 0.3, way * mix(6.0, 23.0, a * a), mix(0.35, 1.1, b), 9.8, wind * 0.3, 0.34, ground + 0.015, t, v, rest);
	}
	float drag = mix(2.6, 6.5, b);
	float reach = mix(2.2, 10.0, pow(a, 1.5));
	return thrown(way * 0.3, way * reach * drag, drag, 7.0, wind, 0.2, ground + 0.01, t, v, rest);
}

void vertex() {
	uint id = uint(UV2.x + 0.5);
	POSITION = NOWHERE;
	heat = vec2(0.0);
	across = vec2(0.0);
	half_length = 0.0;
	// some pop out of the fire a little later
	float late = rnd(id, 7u);
	float t = age - (late < 0.22 ? late * 3.0 : 0.0);
	bool heavy = rnd(id, 1u) < 0.28;
	float life = heavy ? mix(1.1, 3.4, rnd(id, 6u)) : mix(0.35, 1.7, pow(rnd(id, 6u), 1.6));
	if (t > 0.0 && t < life) {
		float rest;
		float before;
		vec3 head = where(id, t, rest) * scale + centre;
		vec3 tail = where(id, max(t - shutter, 0.0), before) * scale + centre;
		if (!other_side(head, -INV_VIEW_MATRIX[2].xyz)) {
			float u = t / life;
			float w = mix(0.007, 0.024, pow(rnd(id, 8u), 3.0)) * (heavy ? 1.25 : 1.0) * mix(1.0, 0.55, u) * sqrt(scale);
			// never thinner than a pixel and a half: far sparks get dimmer instead of blinking
			vec3 to_eye = CAMERA_POSITION_WORLD - head;
			float pixel = max(-(VIEW_MATRIX * vec4(head, 1.0)).z, 0.01) * 1.3 / (VIEWPORT_SIZE.y * PROJECTION_MATRIX[1][1]);
			float wide = max(w, pixel);
			float dim = w / wide;
			vec3 along = head - tail;
			float len = length(along);
			along = len > 1e-4 ? along / len : vec3(0.0, 1.0, 0.0);
			vec3 aside = normalize(cross(along, to_eye) + vec3(1e-5));
			half_length = len * 0.5 / wide;
			across = (UV * 2.0 - 1.0) * vec2(1.6, half_length + 1.6);
			vec3 world = (head + tail) * 0.5 + (aside * across.x + along * across.y) * wide;
			POSITION = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(world, 1.0));
			// tumbling bits of metal and coal twinkle
			float blink = 0.62 + 0.38 * sin(t * mix(24.0, 70.0, rnd(id, 9u)) + rnd(id, 10u) * TAU);
			float out_ = 1.0 - smoothstep(0.7, 1.0, u);
			heat = vec2(mix(1.55, 0.5, pow(u, 0.75)), dim * blink * out_ / (1.0 + half_length * 0.05));
		}
	}
}

void fragment() {
	float d = length(vec2(across.x, max(abs(across.y) - half_length, 0.0)));
	vec3 c = textureLod(ramp, vec2(heat.x / t_max, 0.5), 0.0).rgb * glow * heat.y * exp(-d * d * 2.6);
	ALBEDO = OUTPUT_IS_SRGB ? to_srgb(c) : c;
	LIGHT_VERTEX = vec3(0.0, 0.0, 1e6);      // no decals on it
}
