#[compute]
#version 450

// Periodic 3D noise, baked once at start-up.
//   rgb = divergence-free vector field (Kolmogorov spectrum) · a = scalar fbm
layout(local_size_x = 4, local_size_y = 4, local_size_z = 4) in;

layout(set = 0, binding = 0, rgba8) uniform restrict writeonly image3D dst;

#include "noise_waves.glslinc"

void main() {
	ivec3 c = ivec3(gl_GlobalInvocationID);
	vec3 p = vec3(c) / vec3(imageSize(dst));
	vec3 v = vec3(0.0);
	for (int i = 0; i < VEC_WAVES; i++) {
		v += VEC_A[i].xyz * sin(6.28318530718 * dot(VEC_K[i].xyz, p) + VEC_K[i].w);
	}
	float s = 0.0;
	for (int i = 0; i < SCA_WAVES; i++) {
		s += SCA_A[i].x * sin(6.28318530718 * dot(SCA_K[i].xyz, p) + SCA_K[i].w);
	}
	imageStore(dst, c, vec4(v / VEC_NORM * 0.5 + 0.5, s / SCA_NORM * 0.5 + 0.5));
}
