#[compute]
#version 450

// Divergence through the six faces, minus the expansion of the burning gas.
//   rhs: r divergence · g solid mask (1 this cell; 2..64 neighbours x-, x+, y-, y+, z-, z+)
// Pressure starts from the last solution (warm start).
layout(local_size_x = 4, local_size_y = 4, local_size_z = 4) in;

layout(set = 0, binding = 1) uniform sampler3D vel_tex;
layout(set = 0, binding = 2, rg16f) uniform restrict writeonly image3D rhs;
layout(set = 0, binding = 3, r32f) uniform restrict image3D prs;

#include "vol_common.glslinc"

const ivec3 DIRS[6] = ivec3[](ivec3(-1, 0, 0), ivec3(1, 0, 0), ivec3(0, -1, 0), ivec3(0, 1, 0), ivec3(0, 0, -1), ivec3(0, 0, 1));

void main() {
	ivec3 c = ivec3(gl_GlobalInvocationID);
	ivec3 N = imageSize(rhs);
	if (any(greaterThanEqual(c, N))) return;
	ivec3 top = N - 1;
	float h = CELL * 2.0;
	vec3 p = (vec3(c) + 0.5) * h;

	int mask = 0;
	if (HAS_FLOOR || P.misc.x > 0.5) {
		bool solid = solid_sd(p) < 0.0;
		if (solid) mask = 1;
		for (int i = 0; i < 6; i++) {
			ivec3 n = c + DIRS[i];
			bool inside = all(greaterThanEqual(n, ivec3(0))) && all(lessThanEqual(n, top));
			// the outside of the box is open air, except below the floor
			vec3 np = p + vec3(DIRS[i]) * h;
			if (solid_sd(np) < 0.0 || (!inside && HAS_FLOOR && dot(np, UP) - FLOOR < 0.0)) mask |= 2 << i;
		}
	}

	// the last layer in +x, +y, +z is a ghost (zero pressure): it only lends its faces
	if (any(equal(c, top))) {
		imageStore(rhs, c, vec4(0.0, float(mask), 0.0, 0.0));
		imageStore(prs, c, vec4(0.0));
		return;
	}
	vec4 a = LOAD(vel_tex, c);
	float u1 = LOAD(vel_tex, c + ivec3(1, 0, 0)).x;
	float v1 = LOAD(vel_tex, c + ivec3(0, 1, 0)).y;
	float w1 = LOAD(vel_tex, c + ivec3(0, 0, 1)).z;
	if ((mask & 2) != 0) a.x = 0.0;
	if ((mask & 4) != 0) u1 = 0.0;
	if ((mask & 8) != 0) a.y = 0.0;
	if ((mask & 16) != 0) v1 = 0.0;
	if ((mask & 32) != 0) a.z = 0.0;
	if ((mask & 64) != 0) w1 = 0.0;
	float div = (mask & 1) != 0 ? 0.0 : (u1 - a.x + v1 - a.y + w1 - a.z) / h - a.w;
	imageStore(rhs, c, vec4(div, float(mask), 0.0, 0.0));
	imageStore(prs, c, vec4((mask & 1) != 0 ? 0.0 : imageLoad(prs, c).x * 0.95));
}
