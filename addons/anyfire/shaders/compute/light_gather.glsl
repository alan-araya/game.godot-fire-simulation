#[compute]
#version 450

// Light, quarter resolution: r emission · g transmission · b soot · a occupancy (there is gas
// here, or a source about to create some).
layout(local_size_x = 4, local_size_y = 4, local_size_z = 4) in;

#define USE_NOISE
layout(set = 0, binding = 1) uniform sampler3D gas_tex;
layout(set = 0, binding = 2) uniform sampler3D noise_tex;
layout(set = 0, binding = 3) uniform sampler3D field_tex;
layout(set = 0, binding = 4, rgba16f) uniform restrict writeonly image3D dst;

#include "vol_common.glslinc"

void main() {
	ivec3 c = ivec3(gl_GlobalInvocationID);
	ivec3 N = imageSize(dst);
	if (any(greaterThanEqual(c, N))) return;
	float h = CELL * 4.0;
	vec3 p = (vec3(c) + 0.5) * h;
	vec4 s = vec4(0.0);
	float e = 0.0;
	for (int i = 0; i < 8; i++) {
		vec3 o = (vec3(i & 1, (i >> 1) & 1, (i >> 2) & 1) * 2.0 - 1.0) * CELL;
		// (the gas has not moved yet: it is where the last step left it)
		vec3 at = previous(p + o) / PREV_SIZE;
		if (any(lessThan(at, vec3(0.0))) || any(greaterThan(at, vec3(1.0)))) continue;
		vec4 g = SAMPLE(gas_tex, at);
		s += g;
		// same curve as the brightness of the blackbody ramp (AnyFireProfile)
		e += sstep(0.1, 0.4, g.y) * pow(max(g.y, 0.0), 2.2) * (1.0 + 0.9 * g.y * g.y);
	}
	s *= 0.125;
	e *= 0.125;
	float busy = s.x + s.y + s.z;
	// around the emitter (with room for its noise and for this step's path)
	if (P.em_pos.w > 0.0) {
		vec3 r = p - P.em_pos.xyz;
		vec3 sw = P.em_sweep.xyz;
		float wide = 0.0;
		if (P.em_shape.x > 4.5 && P.em_shape.x < 5.5) {
			// the whole length of the jet
			sw = -P.em_z.xyz * P.em_jet.x - UP * P.em_jet.z * P.em_jet.x * P.em_jet.x;
			wide = P.em_jet.x * (P.em_jet.y * 1.6 + P.em_jet.z * P.em_jet.x * 0.3);
		}
		float l2 = dot(sw, sw);
		if (l2 > 1e-8) r -= sw * clamp(dot(r, sw) / l2, 0.0, 1.0);
		float reach = length(P.em_shape.yzw) * (1.0 + P.em_noise.x) + P.em_noise.w + h * 1.8 + wide;
		busy += step(length(r), reach);
	}
	if (P.field.x > 0.5) {
		vec4 ph = vec4(p, 1.0);
		vec3 at = vec3(dot(P.field_x, ph), dot(P.field_y, ph), dot(P.field_z, ph));
		if (all(greaterThan(at, vec3(-0.05))) && all(lessThan(at, vec3(1.05)))) busy += SAMPLE(field_tex, at).g * 4.0;
	}
	imageStore(dst, c, vec4(e, exp(-(s.x * 1.9 + s.y * 0.4) * h * 0.8) * 0.985, s.x, busy));
}
