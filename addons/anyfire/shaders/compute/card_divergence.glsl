#[compute]
#version 450

// 2D fires: divergence minus the expansion of the burning gas; pressure warm start.
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(set = 0, binding = 1) uniform sampler2DArray vel_tex;
layout(set = 0, binding = 2, r16f) uniform restrict writeonly image2DArray rhs;
layout(set = 0, binding = 3, r32f) uniform restrict image2DArray prs;

#include "card_common.glslinc"

void main() {
	ivec3 c = ivec3(gl_GlobalInvocationID);
	ivec2 N = imageSize(rhs).xy;
	if (any(greaterThanEqual(c.xy, N)) || !load_card(c.z)) return;
	if (any(equal(c.xy, N - 1))) {
		imageStore(rhs, c, vec4(0.0));
		imageStore(prs, c, vec4(0.0));
		return;
	}
	vec4 a = texelFetch(vel_tex, c, 0);
	float div = (texelFetch(vel_tex, c + ivec3(1, 0, 0), 0).x - a.x + texelFetch(vel_tex, c + ivec3(0, 1, 0), 0).y - a.y) / K.size.z - a.z;
	imageStore(rhs, c, vec4(div));
	imageStore(prs, c, vec4(imageLoad(prs, c).x * 0.95));
}
