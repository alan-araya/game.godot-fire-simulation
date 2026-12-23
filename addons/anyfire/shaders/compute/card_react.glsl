#[compute]
#version 450

// 2D fires: MacCormack correction, emitter, combustion, cooling and soot (see gas_react.glsl).
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

#define USE_VEL
#define USE_NOISE
layout(set = 0, binding = 1) uniform sampler2DArray gas_tex;
layout(set = 0, binding = 2) uniform sampler2DArray vel_tex;
layout(set = 0, binding = 3) uniform sampler3D noise_tex;
layout(set = 0, binding = 4) uniform sampler2DArray fwd_tex;
layout(set = 0, binding = 5, rgba16f) uniform restrict writeonly image2DArray dst;

#include "card_common.glslinc"

vec4 gas_at(vec2 p, int layer) {
	vec2 uv = p / K.size.xy;
	if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) return vec4(0.0);
	return textureLod(gas_tex, vec3(uv, layer), 0.0);
}

void main() {
	ivec3 c = ivec3(gl_GlobalInvocationID);
	ivec2 N = imageSize(dst).xy;
	if (any(greaterThanEqual(c.xy, N)) || !load_card(c.z)) return;
	vec2 p = (vec2(c.xy) + 0.5) * K.size.z;

	vec2 from = trace_back(p, c.z);
	vec4 hat = texelFetch(fwd_tex, c, 0);
	vec4 g = hat;
	if (all(greaterThan(from, vec2(0.0))) && all(lessThan(from, K.size.xy))) {
		vec2 q0 = p + K.frame.xy;
		vec4 bar = textureLod(fwd_tex, vec3((p + q0 - from) / K.size.xy, c.z), 0.0);
		g = hat + (gas_at(q0, c.z) - bar) * 0.5;
		ivec2 b = ivec2(floor(from / K.size.z - 0.5));
		vec4 lo = vec4(1e9);
		vec4 hi = vec4(-1e9);
		for (int i = 0; i < 4; i++) {
			vec4 s = texelFetch(gas_tex, ivec3(clamp(b + ivec2(i & 1, i >> 1), ivec2(0), N - 1), c.z), 0);
			lo = min(lo, s);
			hi = max(hi, s);
		}
		g = mix(hat, g, step(lo, g) * step(g, hi));   // no overshoot, no ridges
	}
	float soot = g.x;
	float T = g.y;
	float fuel = g.z;

	vec2 q;
	float cover = emitter(p, q);
	if (cover > 0.0) {
		fuel = max(fuel, cover * K.em_gas.x);
		T = max(T, min(cover, 1.0) * K.em_gas.y);
		soot = max(soot, cover * K.em_gas.z);
	}

	float burned = min(fuel, K.burn.x * DT * sstep(0.1, 0.28, T));
	fuel -= burned;
	T += burned * K.burn.y;
	float before = T;
	T = max(T * exp(-K.burn.z * DT) - T * T * T * T * DT * K.burn.w, 0.0);
	soot += (before - T) * K.smoke.x * (1.0 - sstep(0.35, 0.95, T)) + burned * K.smoke.w;
	soot = max(soot * exp(-K.smoke.y * DT) - 0.0006, 0.0);
	T = max(T - 0.0006, 0.0);

	float keep = border(p);
	imageStore(dst, c, vec4(min(soot, 6.0), min(T, K.smoke.z), min(fuel, 2.0), burned / DT) * keep);
}
