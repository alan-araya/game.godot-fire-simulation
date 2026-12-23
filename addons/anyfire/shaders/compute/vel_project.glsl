#[compute]
#version 450

// Projection: each face loses the pressure gradient between the two cells it separates.
layout(local_size_x = 4, local_size_y = 4, local_size_z = 4) in;

layout(set = 0, binding = 1) uniform sampler3D prs_tex;
layout(set = 0, binding = 2) uniform sampler3D rhs_tex;
layout(set = 0, binding = 3) uniform sampler3D vel_tex;
layout(set = 0, binding = 4, rgba16f) uniform restrict writeonly image3D dst;

#include "vol_common.glslinc"

void main() {
	ivec3 c = ivec3(gl_GlobalInvocationID);
	ivec3 N = imageSize(dst);
	if (any(greaterThanEqual(c, N))) return;
	float h = CELL * 2.0;
	int mask = int(LOAD(rhs_tex, c).y + 0.5);
	bool solid = (mask & 1) != 0;
	float me = LOAD(prs_tex, c).x;
	vec4 v = LOAD(vel_tex, c);
	float px = c.x == 0 ? 0.0 : LOAD(prs_tex, c - ivec3(1, 0, 0)).x;
	float py = c.y == 0 ? 0.0 : LOAD(prs_tex, c - ivec3(0, 1, 0)).x;
	float pz = c.z == 0 ? 0.0 : LOAD(prs_tex, c - ivec3(0, 0, 1)).x;
	v.x = (solid || (mask & 2) != 0) ? 0.0 : v.x - (me - px) / h;
	v.y = (solid || (mask & 8) != 0) ? 0.0 : v.y - (me - py) / h;
	v.z = (solid || (mask & 32) != 0) ? 0.0 : v.z - (me - pz) / h;
	imageStore(dst, c, v);
}
