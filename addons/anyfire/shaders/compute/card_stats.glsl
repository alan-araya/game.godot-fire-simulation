#[compute]
#version 450

// 2D fires: emission and its centre, one vec4 per card, for the light of each fire.
layout(local_size_x = 64, local_size_y = 1, local_size_z = 1) in;

layout(set = 0, binding = 1) uniform sampler2DArray gas_tex;
layout(set = 0, binding = 2, std430) restrict writeonly buffer Out { vec4 data[]; } O;

#include "card_common.glslinc"

shared vec4 acc[64];

void main() {
	int k = int(gl_WorkGroupID.x);
	uint t = gl_LocalInvocationID.x;
	vec4 s = vec4(0.0);
	if (load_card(k)) {
		ivec2 N = textureSize(gas_tex, 0).xy;
		// one texel in four is enough
		ivec2 M = N / 2;
		for (int i = int(t); i < M.x * M.y; i += 64) {
			ivec2 c = ivec2(i % M.x, i / M.x) * 2;
			vec4 g = texelFetch(gas_tex, ivec3(c, k), 0);
			float e = sstep(0.1, 0.4, g.y) * pow(max(g.y, 0.0), 2.2) * (1.0 + 0.9 * g.y * g.y);
			s += vec4(1.0, (vec2(c) + 1.0) * K.size.z, 0.0) * e + vec4(0.0, 0.0, 0.0, g.x);
		}
	}
	acc[t] = s;
	barrier();
	for (uint d = 32u; d > 0u; d >>= 1u) {
		if (t < d) acc[t] += acc[t + d];
		barrier();
	}
	if (t == 0u) O.data[k] = acc[0] * (4.0 * K.size.z * K.size.z);
}
