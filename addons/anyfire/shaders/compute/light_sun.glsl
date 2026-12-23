#[compute]
#version 450

// How much sun (or moon) reaches each point of the smoke: a short march towards the light.
layout(local_size_x = 4, local_size_y = 4, local_size_z = 4) in;

layout(set = 0, binding = 1) uniform sampler3D gas_tex;
layout(set = 0, binding = 2, r16f) uniform restrict writeonly image3D dst;

#include "vol_common.glslinc"

void main() {
	ivec3 c = ivec3(gl_GlobalInvocationID);
	ivec3 N = imageSize(dst);
	if (any(greaterThanEqual(c, N))) return;
	vec3 p = (vec3(c) + 0.5) / vec3(N) * SIZE;
	float len = max(SIZE.x, max(SIZE.y, SIZE.z)) * 0.55;
	float tau = 0.0;
	const int STEPS = 14;
	float t0 = 0.0;
	for (int i = 0; i < STEPS; i++) {
		// steps grow with the distance: folds up close, the big shadow far away
		float t1 = len * pow(float(i + 1) / float(STEPS), 1.6);
		vec3 uvw = (p + P.sun.xyz * (t0 + t1) * 0.5) / SIZE;
		if (any(lessThan(uvw, vec3(0.0))) || any(greaterThan(uvw, vec3(1.0)))) break;
		tau += SAMPLE(gas_tex, uvw).x * (t1 - t0);
		t0 = t1;
	}
	imageStore(dst, c, vec4(exp(-tau * P.sun.w), 0.0, 0.0, 0.0));
}
