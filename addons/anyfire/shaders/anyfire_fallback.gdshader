// Procedural flame for renderers without compute shaders (Compatibility, web). Nothing is
// simulated: noise climbs through the silhouette of a flame and eats its edges, with the same
// colour ramp as the real thing. Internal: AnyFireFallback fills every uniform.
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, ambient_light_disabled;

#include "res://addons/anyfire/shaders/anyfire_output.gdshaderinc"

uniform sampler2D ramp : filter_linear, repeat_disable;
uniform float t_max = 2.2;
uniform float brightness = 2.2;
uniform float hold_hue = 0.18;
uniform vec3 smoke_color : source_color = vec3(0.16);
uniform vec3 ambient = vec3(0.3);
uniform float peak = 1.15;               // temperature of the core
uniform float smoky = 0.0;               // 1: only smoke, no flame
uniform vec3 reaction = vec3(0.1, 0.52, 1.0);
uniform float gas = 0.0;                 // 1: a clean gas flame, a thin veil bright at its edges
uniform vec2 size = vec2(0.4, 1.0);      // half width and length of one flame (m)
uniform float below = 0.04;              // share of the length behind the emitter
uniform float foot = 0.5;                // widest half width of the flame, share of the quad
uniform float head = 0.16;               // how far along it is widest: the round end of the flame
uniform float opening = 0.0;             // 1: a jet, wider and wider; 0: a tongue that closes
uniform float burst = -1.0;              // 0..1: age of a blast. Negative: it is not one
uniform float pace = 1.0;                // lengths climbed per second
uniform float strength = 1.0;
uniform float clock = 0.0;
uniform vec3 axis = vec3(0.0, 1.0, 0.0); // where the flame points (world)
uniform bool uneven = false;             // each flame has its own strength
uniform float power[40];

varying vec2 p;                          // -1..1 across, 0..1 along
varying float dice;
varying float share;

void vertex() {
	vec3 at = (MODEL_MATRIX * vec4(CUSTOM0.xyz, 1.0)).xyz;
	vec3 eye = normalize(CAMERA_POSITION_WORLD - at);
	vec3 right = cross(axis, eye);
	float len = length(right);
	right = len > 1e-3 ? right / len : INV_VIEW_MATRIX[0].xyz;
	// seen end on the quad would become a line: lean it back towards the camera
	float steep = smoothstep(0.35, 0.95, abs(dot(eye, axis)));
	vec3 along = normalize(mix(axis, normalize(cross(eye, right)), burst < 0.0 ? steep * 0.75 : 1.0));
	p = vec2(UV.x * 2.0 - 1.0, 1.0 - UV.y);
	dice = CUSTOM0.w;
	share = uneven ? power[VERTEX_ID / 4] : 1.0;
	vec2 grown = size * (uneven ? smoothstep(0.0, 0.1, share) * (0.35 + 0.65 * share) * (0.75 + 0.5 * dice) : 1.0);
	vec3 world = at + right * p.x * grown.x + along * (p.y - below) * grown.y;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(world, 1.0)).xyz;
}

float sstep(float a, float b, float x) {
	float t = clamp((x - a) / (b - a), 0.0, 1.0);
	return t * t * (3.0 - 2.0 * t);
}

float hash(vec2 q) {
	q = fract(q * vec2(123.34, 456.21));
	q += dot(q, q + 45.32);
	return fract(q.x * q.y);
}

float noise(vec2 q) {
	vec2 i = floor(q);
	vec2 f = fract(q);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 q) {
	return noise(q) * 0.55 + noise(q * 2.03 + 3.7) * 0.29 + noise(q * 4.1 + 9.1) * 0.16;
}

void fragment() {
	float t = clock * pace + dice * 61.0;
	float body;
	float heat;
	float dense = 1.0;
	if (burst >= 0.0) {
		// a ball that swells, breaks into lumps, cools down to smoke and thins out
		vec2 c = vec2(p.x, p.y * 2.0 - 1.0);
		float grown = 1.0 - exp(-burst * 9.0);
		float r = length(c) / (0.3 + 0.62 * grown);
		vec2 q = c * (3.4 - 1.6 * grown) + dice * 17.0;
		float n = fbm(q + fbm(q * 1.4 - burst * 1.5) * 1.1);
		body = 1.0 - r * r - (1.0 - n) * (0.35 + 0.75 * burst);
		heat = peak * (0.35 + 1.1 * n) * exp(-burst * 5.5) * 1.25;
		dense = 1.0 - sstep(0.35, 1.0, burst);
	} else {
		float y = p.y;
		// a slow bend that climbs with the gas
		float bend = (fbm(vec2(dice * 9.0, y * 1.5 - t * 0.8)) - 0.5) * mix(1.7, 0.5, opening) * y;
		float back = 1.0 - min(y / head, 1.0);
		float close = y < head ? sqrt(1.0 - back * back) : pow(max(1.0 - (y - head) / (1.0 - head), 0.0), 0.75);
		float w = mix(foot * close, mix(foot, 0.8, y), opening) + 0.01;
		float x = (p.x - bend) / w;
		vec2 q = vec2((p.x - bend) * mix(1.5, 1.2, opening) / max(foot, 0.2), y * mix(2.4, 4.2, opening) - t * 1.5);
		float warp = fbm(q * 1.6 + 5.0);
		float n = fbm(q + warp * 0.9);
		// the noise eats little of the foot and most of the tip, which tears into tongues
		float eaten = (1.0 - n) * mix(0.35 + 2.0 * y, 0.5 + 1.1 * y * y, opening);
		body = 1.0 - x * x - eaten;
		float deep = sstep(0.0, 0.8, body);
		heat = peak * (0.38 + 0.5 * deep) * (0.72 + 0.62 * mix(n, warp, 0.5)) * mix(1.06, 0.74, y);
		dense = sstep(0.0, mix(0.1, 0.02, opening), y);
	}
	body *= sstep(1.0, 0.82, abs(p.x)) * (burst >= 0.0 ? 1.0 : sstep(1.0, 0.86, p.y));
	heat *= mix(0.55, 1.0, min(strength, 1.0)) * (1.0 - smoky);
	float edge = 1.0 - sstep(0.1, 0.75, body);
	float cover = sstep(0.0, mix(0.42, 0.6, smoky), body) * dense * sstep(0.0, 0.35, strength);
	float glow = sstep(0.1, 0.5, heat);
	vec3 fire = textureLod(ramp, vec2(heat / t_max, 0.5), 0.0).rgb * brightness * 0.72;
	fire /= 1.0 + max(max(fire.r, fire.g), fire.b) * hold_hue;
	fire = mix(mix(smoke_color * ambient, fire, glow), reaction * (0.45 + 0.9 * edge), gas);
	ALBEDO = OUTPUT_IS_SRGB ? to_srgb(fire) : fire;
	ALPHA = cover * mix(mix(mix(0.55, 0.7, smoky), 0.92, glow), 0.4 + 0.45 * edge, gas);
}
