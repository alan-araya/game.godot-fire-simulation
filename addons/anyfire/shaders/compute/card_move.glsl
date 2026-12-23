#[compute]
#version 450

// 2D fires: velocity on the faces (advection and forces, see vel_move.glsl). z = expansion.
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

#define USE_VEL
#define USE_NOISE
layout(set = 0, binding = 1) uniform sampler2DArray vel_tex;
layout(set = 0, binding = 2) uniform sampler2DArray gas_tex;
layout(set = 0, binding = 3) uniform sampler2DArray curl_tex;
layout(set = 0, binding = 4) uniform sampler3D noise_tex;
layout(set = 0, binding = 5, rgba16f) uniform restrict writeonly image2DArray dst;

#include "card_common.glslinc"

float curl_at(vec2 p, int l) {
	return textureLod(curl_tex, vec3(p / K.size.xy, l), 0.0).r;
}

vec2 face(vec2 p, int l) {
	vec2 q = trace_back(p, l);
	vec2 v = vel_at(q, l);
	vec4 g = textureLod(gas_tex, vec3(p / K.size.xy, l), 0.0);
	float hot = g.y;
	float h = K.size.z;

	// vorticity confinement
	float w = curl_at(q, l);
	vec2 grad = vec2(abs(curl_at(q + vec2(h, 0.0), l)) - abs(curl_at(q - vec2(h, 0.0), l)),
		abs(curl_at(q + vec2(0.0, h), l)) - abs(curl_at(q - vec2(0.0, h), l)));
	vec2 n = grad / max(length(grad), 1e-4);
	vec2 a = vec2(n.y, -n.x) * w * K.motion.w * h;

	a.y += K.motion.x * hot - K.motion.y * g.x;
	float L = K.noise.x;
	float t = TIME * K.noise.y;
	a += (swirl(p - vec2(0.0, t * L * 0.5), L, t * 0.05) + swirl(p.yx + 0.7, L * 0.42, t * 0.08) * 0.6) * K.motion.z * (hot + g.x * 0.25);
	// the slow push that climbs the flame and makes the long S-shaped tongues
	float s = textureLod(noise_tex, vec3(SEED * 0.61, p.y / K.size.y * 0.22 - TIME * K.motion2.y * 0.16, SEED + TIME * K.motion2.y * 0.04), 0.0).x * 2.0 - 1.0;
	a.x += s * K.motion2.x * min(hot * 1.5, 1.0);
	v += a * DT;

	vec2 wind = wind_at(p) * (1.0 - 0.5 * min(hot, 1.0));
	v = mix(wind, v, exp(-K.motion2.w * DT));
	v = mix(wind, v, border(p) * 0.2 + 0.8);

	vec2 e;
	float cover = min(emitter(p, e), 1.0);
	if (cover > 0.0 && K.em_vel.z > 0.0) {
		vec2 want = K.em_vel.xy + e / max(length(e), h) * K.em_vel.w;
		v = mix(v, want, cover * K.em_vel.z);
	}
	return v;
}

void main() {
	ivec3 c = ivec3(gl_GlobalInvocationID);
	if (any(greaterThanEqual(c.xy, imageSize(dst).xy)) || !load_card(c.z)) return;
	float h = K.size.z;
	vec2 p = (vec2(c.xy) + 0.5) * h;
	vec2 v = vec2(face(p - vec2(0.5 * h, 0.0), c.z).x, face(p - vec2(0.0, 0.5 * h), c.z).y);
	vec2 cap = K.size.xy * 0.25 / DT;
	imageStore(dst, c, vec4(clamp(v, -cap, cap), textureLod(gas_tex, vec3(p / K.size.xy, c.z), 0.0).a * K.motion2.z, 0.0));
}
