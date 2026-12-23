#[compute]
#version 450

// Burn field summary for the CPU: surface, burning, consumed, and where the fire is.
layout(local_size_x = 64, local_size_y = 1, local_size_z = 1) in;

layout(set = 0, binding = 0) uniform sampler3D field_tex;
layout(set = 0, binding = 1, std430) restrict writeonly buffer Out { vec4 data[2]; } O;

shared vec4 a[64];
shared vec4 b[64];

void main() {
	uint t = gl_LocalInvocationID.x;
	ivec3 N = textureSize(field_tex, 0);
	vec4 s = vec4(0.0);
	vec4 p = vec4(0.0);
	int count = N.x * N.y * N.z;
	for (int i = int(t); i < count; i += 64) {
		ivec3 c = ivec3(i % N.x, (i / N.x) % N.y, i / (N.x * N.y));
		vec4 f = texelFetch(field_tex, c, 0);
		if (f.a <= 0.0) continue;
		s += vec4(f.a, f.a * f.g, f.a * f.b, 0.0);
		p += vec4((vec3(c) + 0.5) / vec3(N), 0.0) * f.a * f.g;
	}
	a[t] = s;
	b[t] = p;
	barrier();
	for (uint d = 32u; d > 0u; d >>= 1u) {
		if (t < d) {
			a[t] += a[t + d];
			b[t] += b[t + d];
		}
		barrier();
	}
	if (t == 0u) {
		O.data[0] = a[0];
		O.data[1] = b[0];
	}
}
