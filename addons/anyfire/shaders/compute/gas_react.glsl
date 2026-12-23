#[compute]
#version 450

// Gas, second pass: MacCormack correction (Selle et al. 2008), emitter, objects on fire,
// combustion, cooling and soot.
layout(local_size_x = 4, local_size_y = 4, local_size_z = 4) in;

#define USE_NOISE
layout(set = 0, binding = 1) uniform sampler3D gas_tex;     // before advection
layout(set = 0, binding = 2) uniform sampler3D vel_tex;
layout(set = 0, binding = 3) uniform sampler3D noise_tex;
layout(set = 0, binding = 4) uniform sampler3D light_tex;   // a = occupancy
layout(set = 0, binding = 5) uniform sampler3D fwd_tex;     // forward pass
layout(set = 0, binding = 6) uniform sampler3D field_tex;   // burn field: r heat, g burning, b consumed, a surface
layout(set = 0, binding = 7, rgba16f) uniform restrict writeonly image3D dst;

#include "vol_common.glslinc"
#include "vol_velocity.glslinc"
#include "vol_gas_back.glslinc"

void main() {
	ivec3 c = ivec3(gl_GlobalInvocationID);
	ivec3 N = imageSize(dst);
	if (any(greaterThanEqual(c, N))) return;
	vec3 p = (vec3(c) + 0.5) * CELL;

	vec4 around = SAMPLE(light_tex, p / SIZE);
	if (around.a < 0.01) {
		imageStore(dst, c, vec4(0.0));
		return;
	}

	// ---- advection: half of the round-trip error is given back, clamped to the 8 cells read
	vec3 from = gas_back(p);
	vec4 hat = LOAD(fwd_tex, c);
	vec4 g = hat;
	vec3 uvw = from / PREV_SIZE;
	if (all(greaterThan(uvw, vec3(0.0))) && all(lessThan(uvw, vec3(1.0)))) {
		vec3 q0 = previous(p);
		vec4 bar = SAMPLE(fwd_tex, (p + to_now(q0 - from)) / SIZE);
		g = hat + (gas_at(q0) - bar) * 0.5;
		ivec3 top = N - 1;
		ivec3 base = ivec3(floor(from / PREV_CELL - 0.5));
		vec4 lo = LOAD(gas_tex, clamp(base, ivec3(0), top));
		vec4 hi = lo;
		for (int i = 1; i < 8; i++) {
			vec4 s = LOAD(gas_tex, clamp(base + ivec3(i & 1, (i >> 1) & 1, (i >> 2) & 1), ivec3(0), top));
			lo = min(lo, s);
			hi = max(hi, s);
		}
		// where the correction would overshoot, keep the plain result: clamping it instead
		// leaves ridges along the grid
		vec4 keep_it = step(lo, g) * step(g, hi);
		g = mix(hat, g, keep_it);
	}
	float soot = g.x;
	float T = g.y;
	float fuel = g.z;

	// ---- emitter
	vec3 q;
	float cover = emitter(p, q);
	if (cover > 0.0) {
		fuel = max(fuel, cover * pocket * P.em_gas.x);
		T = max(T, min(cover, 1.0) * mix(1.0, pocket, 0.3) * P.em_gas.y);
		soot = max(soot, cover * P.em_gas.z);
	}

	// ---- surfaces on fire (AnyFireBurnable): pyrolysis gas comes out of what is burning
	if (P.field.x > 0.5) {
		vec4 ph = vec4(p, 1.0);
		vec3 at = vec3(dot(P.field_x, ph), dot(P.field_y, ph), dot(P.field_z, ph));
		if (all(greaterThan(at, vec3(0.0))) && all(lessThan(at, vec3(1.0)))) {
			vec4 f = SAMPLE(field_tex, at);
			float n = grain(p, P.em_noise.y, vec3(SEED, TIME * -0.05 * P.em_noise.z, 0.0));
			float pyro = f.g * sstep(0.02, 0.35, f.a) * (0.25 + n * 1.5);
			fuel = max(fuel, pyro * P.field.y);
			T = max(T, min(pyro, 1.0) * P.field.z);
			soot += pyro * P.field.w * DT;
		}
	}

	// ---- combustion: fuel above the ignition temperature burns and releases heat
	float burned = min(fuel, P.burn.x * DT * sstep(0.1, 0.28, T));
	fuel -= burned;
	T += burned * P.burn.y;
	float before = T;
	// Heat leaves through the skin. Inside a thick fire the soot around gives it back: the crust
	// darkens while the core keeps glowing in the cracks.
	float bare = 1.0 - P.em_x.w * sstep(0.1, 1.0, around.b);
	T = max(T * exp(-P.burn.z * bare * DT) - T * T * T * T * DT * P.burn.w * bare, 0.0);
	// heat lost by gas that already cooled turns into smoke: it is born at the flame tips
	soot += (before - T) * P.smoke.x * (1.0 - sstep(0.35, 0.95, T)) + burned * P.smoke.w;
	soot *= exp(-P.smoke.y * DT);
	// an invisible residue would keep the region active forever
	soot = max(soot - 0.0006, 0.0);
	T = max(T - 0.0006, 0.0);

	// on its way out through the upper part of the box the plume thins out, instead of ending
	// at a wall
	float leaving = sstep(0.4, 1.0, outward(p)) * sstep(-0.6, 0.3, dot(p / SIZE * 2.0 - 1.0, UP));
	float thin = exp(-DT * 16.0 / sqrt(max(SIZE.x, max(SIZE.y, SIZE.z))) * leaving);
	soot *= thin;
	T *= mix(1.0, thin, 0.6);

	float keep = border(p) * sstep(-CELL, CELL * 0.5, solid_sd(p));
	imageStore(dst, c, vec4(min(soot * keep, 6.0), min(T * keep, T_MAX), min(fuel * keep, 2.0), burned / DT * keep));
}
