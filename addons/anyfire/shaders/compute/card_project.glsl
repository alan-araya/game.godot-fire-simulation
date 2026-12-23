#[compute]
#version 450

// 2D fires: removes the pressure gradient, leaving a divergence-free velocity.
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(set = 0, binding = 1) uniform sampler2DArray prs_tex;
layout(set = 0, binding = 2) uniform sampler2DArray vel_tex;
layout(set = 0, binding = 3, rgba16f) uniform restrict writeonly image2DArray dst;

#include "card_common.glslinc"

void main() {
	ivec3 c = ivec3(gl_GlobalInvocationID);
	if (any(greaterThanEqual(c.xy, imageSize(dst).xy)) || !load_card(c.z)) return;
	float me = texelFetch(prs_tex, c, 0).x;
	vec4 v = texelFetch(vel_tex, c, 0);
	v.x -= (me - (c.x == 0 ? 0.0 : texelFetch(prs_tex, c - ivec3(1, 0, 0), 0).x)) / K.size.z;
	v.y -= (me - (c.y == 0 ? 0.0 : texelFetch(prs_tex, c - ivec3(0, 1, 0), 0).x)) / K.size.z;
	imageStore(dst, c, v);
}
