#[compute]
#version 450

// 2D fires: red-black relaxation in place; the edges of the card are open air.
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(set = 0, binding = 1) uniform sampler2DArray rhs_tex;
layout(set = 0, binding = 2, r32f) uniform restrict image2DArray prs;

layout(push_constant, std430) uniform Push {
	float colour;
	float omega;
	float pad0;
	float pad1;
} Q;

#include "card_common.glslinc"

void main() {
	ivec3 c = ivec3(gl_GlobalInvocationID);
	c.x = c.x * 2 + ((c.y + int(Q.colour)) & 1);
	if (any(greaterThanEqual(c.xy, imageSize(prs).xy - 1)) || !load_card(c.z)) return;
	float s = (c.x == 0 ? 0.0 : imageLoad(prs, c - ivec3(1, 0, 0)).x) + imageLoad(prs, c + ivec3(1, 0, 0)).x
		+ (c.y == 0 ? 0.0 : imageLoad(prs, c - ivec3(0, 1, 0)).x) + imageLoad(prs, c + ivec3(0, 1, 0)).x;
	float me = imageLoad(prs, c).x;
	imageStore(prs, c, vec4(mix(me, (s - texelFetch(rhs_tex, c, 0).x * K.size.z * K.size.z) * 0.25, Q.omega)));
}
