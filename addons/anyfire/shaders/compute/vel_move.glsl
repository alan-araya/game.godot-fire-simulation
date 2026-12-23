#[compute]
#version 450

// Velocity on the faces: advection (semi-Lagrangian, RK2) and every force: buoyancy, wind,
// turbulence, sway, vorticity and the push of the emitter. w = expansion of the burning gas.
layout(local_size_x = 4, local_size_y = 4, local_size_z = 4) in;

#define USE_NOISE
layout(set = 0, binding = 1) uniform sampler3D vel_tex;     // last step
layout(set = 0, binding = 2) uniform sampler3D gas_tex;     // this step (already advected)
layout(set = 0, binding = 3) uniform sampler3D noise_tex;
layout(set = 0, binding = 4) uniform sampler3D vortex_tex;  // confinement force (last step's box)
layout(set = 0, binding = 5, rgba16f) uniform restrict writeonly image3D dst;

#include "vol_common.glslinc"
#include "vol_velocity.glslinc"

vec3 face(vec3 p) {
	vec3 q = trace_back(p);
	vec3 v = vel_at(q);
	vec4 g = SAMPLE(gas_tex, p / SIZE);
	float hot = g.y;

	vec3 a = to_now(SAMPLE(vortex_tex, q / PREV_SIZE).xyz);
	v = to_now(v);

	// buoyancy: hot gas rises, soot weighs
	a += UP * (P.motion.x * hot - P.motion.y * g.x);

	// turbulence: divergence-free eddies stir the hot gas
	float L = P.noise.x;
	float t = TIME * P.noise.y;
	vec3 eddies = swirl(p, L, vec3(SEED, t * -0.09, t * 0.04)) + swirl(p.yzx, L * 0.45, vec3(t * -0.13, SEED, t * 0.07)) * 0.6;
	a += eddies * P.motion.z * (hot + g.x * 0.25);

	// sway: a slow lateral push that travels up the flame. It is what bends a flame into the
	// long S-shaped tongues; small-scale noise alone only frays the edges.
	if (P.motion2.x > 0.0) {
		float high = dot(p, UP);
		float len = max(dot(SIZE, abs(UP)), 0.001);
		vec3 s = SAMPLE(noise_tex, vec3(SEED * 0.61, high / len * 0.22 - TIME * P.motion2.y * 0.16, SEED + TIME * P.motion2.y * 0.04)).xyz * 2.0 - 1.0;
		s -= UP * dot(s, UP);
		a += s * P.motion2.x * min(hot * 1.5, 1.0);
	}
	v += a * DT;

	// the air relaxes to the wind, faster next to the open faces; the hot column gives way less
	vec3 wind = wind_at(p) * (1.0 - 0.5 * min(hot, 1.0));
	v = mix(wind, v, exp(-DRAG * DT));
	v = mix(wind, v, border(p) * 0.2 + 0.8);

	// the emitter pushes its gas out
	vec3 e;
	float cover = min(emitter(p, e), 1.0);
	if (cover > 0.0 && P.em_vel.w > 0.0) {
		if (P.em_shape.x > 5.5 && P.em_shape.x < 6.5) e.y = 0.0;      // the holes of a burner blow outwards
		vec3 dir = P.em_x.xyz * e.x + P.em_y.xyz * e.y + P.em_z.xyz * e.z;
		vec3 want = P.em_vel.xyz + dir / max(length(dir), CELL) * P.em_gas.w;
		// a ball that swells: every point moves out in proportion to where it is
		if (SWELL > 0.0) want = P.em_vel.xyz + (p - P.em_pos.xyz) * SWELL / 3.0;
		// droplets of a jet are braked by the air
		if (P.em_shape.x > 4.5 && P.em_shape.x < 5.5) want = P.em_vel.xyz * (1.0 - 0.45 * clamp(-e.z / max(P.em_jet.x, 0.01), 0.0, 1.0));
		v = mix(v, want, cover * P.em_vel.w);
	}
	return v;
}

void main() {
	ivec3 c = ivec3(gl_GlobalInvocationID);
	ivec3 N = imageSize(dst);
	if (any(greaterThanEqual(c, N))) return;
	float h = CELL * 2.0;
	vec3 p = (vec3(c) + 0.5) * h;
	vec3 v = vec3(
		face(p - vec3(0.5 * h, 0.0, 0.0)).x,
		face(p - vec3(0.0, 0.5 * h, 0.0)).y,
		face(p - vec3(0.0, 0.0, 0.5 * h)).z);
	// a step never crosses more than a quarter of the box
	vec3 cap = SIZE * 0.25 / DT;
	v = clamp(v, -cap, cap);
	float grows = SAMPLE(gas_tex, p / SIZE).a * P.motion2.z;
	if (SWELL > 0.0) {
		// and it makes room for itself: without this the pressure would hold it back
		vec3 e;
		grows += step(0.1, emitter(p, e)) * SWELL;
	}
	imageStore(dst, c, vec4(v, grows));
}
