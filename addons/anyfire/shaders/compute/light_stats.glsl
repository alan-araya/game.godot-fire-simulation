#[compute]
#version 450

// What the CPU needs to light the scene: total emission and its centre, per slab of the box
// (a burning house uses more than one light). Read back asynchronously.
//   out[k*2]   = emission · volume, centre · emission (xyz)      out[k*2+1] = soot · volume, -, -, -
layout(local_size_x = 64, local_size_y = 1, local_size_z = 1) in;

layout(set = 0, binding = 1) uniform sampler3D src_tex;   // light_gather
layout(set = 0, binding = 2, std430) restrict buffer Out { vec4 data[]; } O;

#include "vol_common.glslinc"

shared vec4 acc[64];
shared float acc2[64];

void main() {
	int k = int(gl_WorkGroupID.x);
	int slabs = max(int(P.misc.y), 1);
	uint t = gl_LocalInvocationID.x;
	ivec3 N = textureSize(src_tex, 0);
	bool along_z = P.misc.z > 1.0;
	int n = along_z ? N.z : N.x;
	int a = n * k / slabs;
	int b = n * (k + 1) / slabs;
	ivec3 lo = along_z ? ivec3(0, 0, a) : ivec3(a, 0, 0);
	ivec3 sz = along_z ? ivec3(N.xy, b - a) : ivec3(b - a, N.yz);
	int count = sz.x * sz.y * sz.z;
	vec4 s = vec4(0.0);
	float soot = 0.0;
	for (int i = int(t); i < count; i += 64) {
		ivec3 c = lo + ivec3(i % sz.x, (i / sz.x) % sz.y, i / (sz.x * sz.y));
		vec4 g = LOAD(src_tex, c);
		s += vec4(1.0, (vec3(c) + 0.5) * CELL * 4.0) * g.r;
		soot += g.b;
	}
	acc[t] = s;
	acc2[t] = soot;
	barrier();
	for (uint d = 32u; d > 0u; d >>= 1u) {
		if (t < d) {
			acc[t] += acc[t + d];
			acc2[t] += acc2[t + d];
		}
		barrier();
	}
	if (t == 0u) {
		float vol = pow(CELL * 4.0, 3.0);
		O.data[k * 2] = acc[0] * vol;
		O.data[k * 2 + 1] = vec4(acc2[0] * vol, 0.0, 0.0, 0.0);
	}
}
