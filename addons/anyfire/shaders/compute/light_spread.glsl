#[compute]
#version 450

// The glow of the fire diffuses like heat and dims through the soot. It starts from the last
// result, so two iterations per step converge over a few frames.
// a: occupancy, grown by one cell per iteration.
layout(local_size_x = 4, local_size_y = 4, local_size_z = 4) in;

layout(set = 0, binding = 0) uniform sampler3D src_tex;    // light_gather
layout(set = 0, binding = 1) uniform sampler3D light_tex;
layout(set = 0, binding = 2, rgba16f) uniform restrict writeonly image3D dst;

layout(push_constant, std430) uniform Push {
	float second;   // 1 on the second iteration: grows the mask of the first one
	float pad0;
	float pad1;
	float pad2;
} K;

void main() {
	ivec3 c = ivec3(gl_GlobalInvocationID);
	ivec3 N = imageSize(dst);
	if (any(greaterThanEqual(c, N))) return;
	ivec3 top = N - 1;
	vec4 e = texelFetch(src_tex, c, 0);
	const ivec3 D[6] = ivec3[](ivec3(-1, 0, 0), ivec3(1, 0, 0), ivec3(0, -1, 0), ivec3(0, 1, 0), ivec3(0, 0, -1), ivec3(0, 0, 1));
	float sum = 0.0;
	float busy = e.a;
	for (int i = 0; i < 6; i++) {
		ivec3 n = c + D[i];
		if (any(lessThan(n, ivec3(0))) || any(greaterThan(n, top))) continue;
		vec4 l = texelFetch(light_tex, n, 0);
		sum += l.r;
		busy = max(busy, l.a * K.second);
		busy = max(busy, texelFetch(src_tex, n, 0).a);
	}
	float light = e.r + sum / 6.0 * e.g;
	imageStore(dst, c, vec4(min(light, 400.0), e.r, e.b, busy > 0.004 ? 1.0 : 0.0));
}
