#[compute]
#version 450

// 2D fires: forward advection of the gas (r soot, g temperature, b fuel, a burn rate).
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

#define USE_VEL
layout(set = 0, binding = 1) uniform sampler2DArray gas_tex;
layout(set = 0, binding = 2) uniform sampler2DArray vel_tex;
layout(set = 0, binding = 3, rgba16f) uniform restrict writeonly image2DArray dst;

#include "card_common.glslinc"

void main() {
	ivec3 c = ivec3(gl_GlobalInvocationID);
	if (any(greaterThanEqual(c.xy, imageSize(dst).xy)) || !load_card(c.z)) return;
	vec2 p = (vec2(c.xy) + 0.5) * K.size.z;
	vec2 uv = trace_back(p, c.z) / K.size.xy;
	bool inside = all(greaterThan(uv, vec2(0.0))) && all(lessThan(uv, vec2(1.0)));
	imageStore(dst, c, inside ? textureLod(gas_tex, vec3(uv, c.z), 0.0) : vec4(0.0));
}
