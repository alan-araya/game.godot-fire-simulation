#[compute]
#version 450

// 2D fires: the new gas becomes the current one, and the vorticity of the velocity.
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(set = 0, binding = 1) uniform sampler2DArray next_tex;
layout(set = 0, binding = 2) uniform sampler2DArray vel_tex;
layout(set = 0, binding = 3, rgba16f) uniform restrict writeonly image2DArray gas;
layout(set = 0, binding = 4, r16f) uniform restrict writeonly image2DArray curl;

#include "card_common.glslinc"

ivec2 top;

vec2 centre(ivec2 c, int l) {
	c = clamp(c, ivec2(0), top);
	vec2 a = texelFetch(vel_tex, ivec3(c, l), 0).xy;
	return 0.5 * (a + vec2(texelFetch(vel_tex, ivec3(min(c + ivec2(1, 0), top), l), 0).x, texelFetch(vel_tex, ivec3(min(c + ivec2(0, 1), top), l), 0).y));
}

void main() {
	ivec3 c = ivec3(gl_GlobalInvocationID);
	ivec2 N = imageSize(gas).xy;
	if (any(greaterThanEqual(c.xy, N)) || !load_card(c.z)) return;
	top = N - 1;
	imageStore(gas, c, texelFetch(next_tex, c, 0));
	float w = (centre(c.xy + ivec2(1, 0), c.z).y - centre(c.xy - ivec2(1, 0), c.z).y)
		- (centre(c.xy + ivec2(0, 1), c.z).x - centre(c.xy - ivec2(0, 1), c.z).x);
	imageStore(curl, c, vec4(w / (2.0 * K.size.z)));
}
