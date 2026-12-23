#[compute]
#version 450

// Which 16³ blocks of the box have anything to see (1) or not (0). The ray march jumps over the
// empty ones in one go, and smoke too thin to notice counts as empty.
layout(local_size_x = 4, local_size_y = 4, local_size_z = 4) in;

layout(set = 0, binding = 1) uniform sampler3D light_tex;   // glow, emission, soot, occupancy (1/4)
layout(set = 0, binding = 2, r16f) uniform restrict writeonly image3D dst;

#include "vol_common.glslinc"

void main() {
	ivec3 c = ivec3(gl_GlobalInvocationID);
	if (any(greaterThanEqual(c, imageSize(dst)))) return;
	ivec3 top = textureSize(light_tex, 0) - 1;
	float seen = 0.0;
	// one texel more on each side: the gas is read with linear filtering
	for (int z = -1; z <= 4; z++)
	for (int y = -1; y <= 4; y++)
	for (int x = -1; x <= 4; x++) {
		ivec3 q = c * 4 + ivec3(x, y, z);
		if (any(lessThan(q, ivec3(0))) || any(greaterThan(q, top))) continue;
		vec4 l = LOAD(light_tex, q);
		if (l.a < 0.02) continue;
		// optical depth of the smoke across the block
		float smoke = l.b * l.b / (l.b + 0.12) * P.misc.w * CELL * 16.0;
		if (l.g > 1e-5 || smoke > 0.006) seen = 1.0;
	}
	// around the emitter everything counts: small flames are smaller than a texel
	if (P.em_pos.w > 0.0) {
		vec3 lo = vec3(c) * CELL * 16.0;
		vec3 d = max(max(lo - P.em_pos.xyz, P.em_pos.xyz - lo - CELL * 16.0), 0.0);
		if (length(d) < length(P.em_shape.yzw) + CELL * 4.0) seen = 1.0;
	}
	imageStore(dst, c, vec4(seen));
}
