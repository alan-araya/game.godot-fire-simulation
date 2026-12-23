#[compute]
#version 450

// Pressure: red-black Gauss-Seidel with over-relaxation, in place. Each dispatch updates one
// colour of the checkerboard, which only reads the other one. Converges several times
// faster than Jacobi for the same number of cell updates.
layout(local_size_x = 4, local_size_y = 4, local_size_z = 4) in;

layout(set = 0, binding = 1) uniform sampler3D rhs_tex;
layout(set = 0, binding = 2, r32f) uniform restrict image3D prs;

layout(push_constant, std430) uniform Push {
	float colour;
	float omega;
	float pad0;
	float pad1;
} K;

#include "vol_common.glslinc"

void main() {
	ivec3 N = imageSize(prs);
	ivec3 c = ivec3(gl_GlobalInvocationID);
	c.x = c.x * 2 + ((c.y + c.z + int(K.colour)) & 1);
	if (any(greaterThanEqual(c, N - 1))) return;
	vec2 r = LOAD(rhs_tex, c).xy;
	int mask = int(r.y + 0.5);
	if ((mask & 1) != 0) return;
	float me = imageLoad(prs, c).x;
	// solid neighbour: same pressure (wall) · outside the box: zero (open air)
	float s = 0.0;
	s += (mask & 2) != 0 ? me : (c.x == 0 ? 0.0 : imageLoad(prs, c + ivec3(-1, 0, 0)).x);
	s += (mask & 4) != 0 ? me : imageLoad(prs, c + ivec3(1, 0, 0)).x;
	s += (mask & 8) != 0 ? me : (c.y == 0 ? 0.0 : imageLoad(prs, c + ivec3(0, -1, 0)).x);
	s += (mask & 16) != 0 ? me : imageLoad(prs, c + ivec3(0, 1, 0)).x;
	s += (mask & 32) != 0 ? me : (c.z == 0 ? 0.0 : imageLoad(prs, c + ivec3(0, 0, -1)).x);
	s += (mask & 64) != 0 ? me : imageLoad(prs, c + ivec3(0, 0, 1)).x;
	float h = CELL * 2.0;
	imageStore(prs, c, vec4(mix(me, (s - r.x * h * h) / 6.0, K.omega)));
}
