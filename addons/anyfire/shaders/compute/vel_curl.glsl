#[compute]
#version 450

// Vorticity at the cell centres, from the staggered velocity of the last step: xyz vector, w length.
layout(local_size_x = 4, local_size_y = 4, local_size_z = 4) in;

layout(set = 0, binding = 1) uniform sampler3D vel_tex;
layout(set = 0, binding = 2, rgba16f) uniform restrict writeonly image3D dst;

#include "vol_common.glslinc"

ivec3 top;

// velocity at the centre of a cell: mean of its two faces
vec3 centre(ivec3 c) {
	c = clamp(c, ivec3(0), top);
	vec3 a = LOAD(vel_tex, c).xyz;
	return 0.5 * (a + vec3(
		LOAD(vel_tex, min(c + ivec3(1, 0, 0), top)).x,
		LOAD(vel_tex, min(c + ivec3(0, 1, 0), top)).y,
		LOAD(vel_tex, min(c + ivec3(0, 0, 1), top)).z));
}

void main() {
	ivec3 c = ivec3(gl_GlobalInvocationID);
	ivec3 N = imageSize(dst);
	if (any(greaterThanEqual(c, N))) return;
	top = N - 1;
	vec3 dx = centre(c + ivec3(1, 0, 0)) - centre(c - ivec3(1, 0, 0));
	vec3 dy = centre(c + ivec3(0, 1, 0)) - centre(c - ivec3(0, 1, 0));
	vec3 dz = centre(c + ivec3(0, 0, 1)) - centre(c - ivec3(0, 0, 1));
	vec3 w = vec3(dy.z - dz.y, dz.x - dx.z, dx.y - dy.x) / (4.0 * PREV_CELL);
	imageStore(dst, c, vec4(w, length(w)));
}
