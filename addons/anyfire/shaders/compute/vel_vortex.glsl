#[compute]
#version 450

// Vorticity confinement (Fedkiw et al. 2001): the force that keeps the curls rolling.
layout(local_size_x = 4, local_size_y = 4, local_size_z = 4) in;

layout(set = 0, binding = 1) uniform sampler3D curl_tex;
layout(set = 0, binding = 2, rgba16f) uniform restrict writeonly image3D dst;

#include "vol_common.glslinc"

void main() {
	ivec3 c = ivec3(gl_GlobalInvocationID);
	ivec3 N = imageSize(dst);
	if (any(greaterThanEqual(c, N))) return;
	ivec3 top = N - 1;
	vec4 w = LOAD(curl_tex, c);
	vec3 g = vec3(
		LOAD(curl_tex, min(c + ivec3(1, 0, 0), top)).w - LOAD(curl_tex, max(c - ivec3(1, 0, 0), ivec3(0))).w,
		LOAD(curl_tex, min(c + ivec3(0, 1, 0), top)).w - LOAD(curl_tex, max(c - ivec3(0, 1, 0), ivec3(0))).w,
		LOAD(curl_tex, min(c + ivec3(0, 0, 1), top)).w - LOAD(curl_tex, max(c - ivec3(0, 0, 1), ivec3(0))).w);
	vec3 n = g / max(length(g), 1e-4);
	imageStore(dst, c, vec4(cross(n, w.xyz) * P.motion.w * PREV_CELL * 2.0, 0.0));
}
