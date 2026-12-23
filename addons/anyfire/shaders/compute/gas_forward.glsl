#[compute]
#version 450

// Gas, forward semi-Lagrangian pass (first half of MacCormack).
//   r soot · g temperature (1 = 1900 K) · b fuel · a burn rate
layout(local_size_x = 4, local_size_y = 4, local_size_z = 4) in;

#define USE_NOISE
layout(set = 0, binding = 1) uniform sampler3D gas_tex;
layout(set = 0, binding = 2) uniform sampler3D vel_tex;
layout(set = 0, binding = 3) uniform sampler3D noise_tex;
layout(set = 0, binding = 4) uniform sampler3D light_tex;   // a = occupancy
layout(set = 0, binding = 5, rgba16f) uniform restrict writeonly image3D dst;

#include "vol_common.glslinc"
#include "vol_velocity.glslinc"
#include "vol_gas_back.glslinc"

void main() {
	ivec3 c = ivec3(gl_GlobalInvocationID);
	ivec3 N = imageSize(dst);
	if (any(greaterThanEqual(c, N))) return;
	vec3 p = (vec3(c) + 0.5) * CELL;
	if (SAMPLE(light_tex, p / SIZE).a < 0.01) {
		imageStore(dst, c, vec4(0.0));
		return;
	}
	imageStore(dst, c, gas_at(gas_back(p)));
}
