#[compute]
#version 450

// Burn field of an object: how fire spreads over its surface and eats it.
//   r heat (1 = catches fire) · g burning 0..1 · b consumed 0..1 · a surface (static: how much
//   of the object there is in the cell)
// A cell is heated by burning neighbours (more from below), by the hot gas of the fire itself
// (flames that lick a beam light it), by the gas of up to two other fires that touch the object
// (a flamethrower, a torch, the crate next to it) and by ignite() requests; extinguish() cools it.
layout(local_size_x = 4, local_size_y = 4, local_size_z = 4) in;

#define MAX_REQUESTS 8

layout(set = 0, binding = 0, std140) uniform Params {
	vec4 grid;       // cells · w cell size (m, world)
	vec4 time;       // dt, time, seed, number of requests
	vec4 up;         // xyz up (field axes) · w how much faster it climbs
	vec4 rate;       // spread (m/s), burn time (s), heating by the gas, 1/s at which embers die
	vec4 to_x;       // rows: field uvw → uvw of the fire's box
	vec4 to_y;
	vec4 to_z;
	vec4 flags;      // x own gas available · y, z heat of the other fires A and B (0: none)
	vec4 a_x;        // rows: field uvw → uvw of the box of fire A
	vec4 a_y;
	vec4 a_z;
	vec4 b_x;        // and of fire B
	vec4 b_y;
	vec4 b_z;
	vec4 req[MAX_REQUESTS * 2];    // xyz uvw, radius (m) · power (> 0 heat, < 0 put out), yzw the way
	                               // to the other end (uvw; zero: a ball)
} P;
layout(set = 0, binding = 1) uniform sampler3D field_tex;
layout(set = 0, binding = 2) uniform sampler3D surface_tex;
layout(set = 0, binding = 3) uniform sampler3D gas_tex;
layout(set = 0, binding = 4) uniform sampler3D noise_tex;
layout(set = 0, binding = 5) uniform sampler3D gas_a;
layout(set = 0, binding = 6) uniform sampler3D gas_b;
layout(set = 0, binding = 7, rgba16f) uniform restrict writeonly image3D dst;

// Hottest gas of another fire around this cell. It looks one cell further on each side: the
// object may be solid for that fire, and then there is no gas inside its skin.
#define LICK(TEX, X, Y, Z) { \
	vec4 u = vec4(uvw, 1.0); \
	vec3 at = vec3(dot(X, u), dot(Y, u), dot(Z, u)); \
	if (all(greaterThan(at, vec3(-0.02))) && all(lessThan(at, vec3(1.02)))) { \
		lick = textureLod(TEX, at, 0.0).g; \
		for (int i = 0; i < 6; i++) { \
			vec3 o = (i < 2 ? vec3(1.4, 0.0, 0.0) : (i < 4 ? vec3(0.0, 1.4, 0.0) : vec3(0.0, 0.0, 1.4))) * ((i & 1) == 0 ? 1.0 : -1.0) / vec3(N); \
			lick = max(lick, textureLod(TEX, at + vec3(dot(X.xyz, o), dot(Y.xyz, o), dot(Z.xyz, o)), 0.0).g); \
		} \
	} \
}

void main() {
	ivec3 c = ivec3(gl_GlobalInvocationID);
	ivec3 N = ivec3(P.grid.xyz + 0.5);
	if (any(greaterThanEqual(c, N))) return;
	float surf = texelFetch(surface_tex, c, 0).r;
	vec4 f = texelFetch(field_tex, c, 0);
	if (surf < 0.004) {
		// empty cells copy their neighbours: the materials read the field with linear filtering
		vec4 sum = vec4(0.0);
		for (int i = 0; i < 27; i++) {
			ivec3 q = clamp(c + ivec3(i % 3, (i / 3) % 3, i / 9) - 1, ivec3(0), N - 1);
			vec4 v = texelFetch(field_tex, q, 0);
			if (v.a >= 0.004) sum += vec4(v.rgb, 1.0);
		}
		imageStore(dst, c, vec4(sum.rgb / max(sum.a, 1.0), 0.0));
		return;
	}
	float dt = P.time.x;
	vec3 uvw = (vec3(c) + 0.5) / vec3(N);
	float h = P.grid.w;
	float heat = f.r;
	float burning = f.g;
	float eaten = f.b;

	// every patch is a little different: dry spots, knots, damp corners
	vec3 np = uvw * vec3(N) * 0.021 + P.time.z;
	float n = textureLod(noise_tex, np, 0.0).a;
	float n2 = textureLod(noise_tex, np * 2.7 + 0.31, 0.0).a;
	float vary = 0.35 + n * 0.8 + n2 * 0.5;

	// neighbours (26, weighted by distance and by how much they are below)
	float in_heat = 0.0;
	for (int z = -1; z <= 1; z++)
	for (int y = -1; y <= 1; y++)
	for (int x = -1; x <= 1; x++) {
		ivec3 o = ivec3(x, y, z);
		if (o == ivec3(0)) continue;
		ivec3 q = c + o;
		if (any(lessThan(q, ivec3(0))) || any(greaterThanEqual(q, N))) continue;
		vec4 v = texelFetch(field_tex, q, 0);
		float g = v.g;
		if (g <= 0.0 || v.a < 0.004) continue;
		float len = length(vec3(o));
		float below = -dot(vec3(o) / len, P.up.xyz);
		in_heat += g / len * (below > 0.0 ? 1.0 + below * P.up.w : 1.0 + below * 0.65);
	}
	float alive = 1.0 - eaten;
	heat += in_heat * 0.16 * P.rate.x / h * vary * dt;
	if (P.flags.x > 0.5) {
		vec4 u = vec4(uvw, 1.0);
		vec3 at = vec3(dot(P.to_x, u), dot(P.to_y, u), dot(P.to_z, u));
		if (all(greaterThan(at, vec3(0.0))) && all(lessThan(at, vec3(1.0)))) {
			heat += max(textureLod(gas_tex, at, 0.0).g - 0.35, 0.0) * P.rate.z * vary * dt;
		}
	}
	if (P.flags.y > 0.0) {
		float lick = 0.0;
		LICK(gas_a, P.a_x, P.a_y, P.a_z)
		heat += max(lick - 0.3, 0.0) * P.flags.y * vary * dt;
	}
	if (P.flags.z > 0.0) {
		float lick = 0.0;
		LICK(gas_b, P.b_x, P.b_y, P.b_z)
		heat += max(lick - 0.3, 0.0) * P.flags.z * vary * dt;
	}
	int count = int(P.time.w);
	for (int i = 0; i < count; i++) {
		vec4 a = P.req[i * 2];
		vec4 b = P.req[i * 2 + 1];
		float power = b.x;
		vec3 way = b.yzw * vec3(N) * h;
		vec3 to = (uvw - a.xyz) * vec3(N) * h;
		to -= way * clamp(dot(to, way) / max(dot(way, way), 1e-9), 0.0, 1.0);
		float d = length(to) / max(a.w, h * 0.9);
		if (d < 1.0) {
			if (power > 0.0) heat += power * (1.0 - d * d) * (0.5 + n * 0.7);
			else {
				// water: out, and soaked for a while
				float wet = (1.0 - d * d) * -power;
				burning = max(burning - wet, 0.0);
				heat = min(heat, 1.0 - wet * 3.0);
			}
		}
	}

	if (burning <= 0.0 && heat < 1.0) heat -= heat * 0.12 * dt;
	bool lit = heat >= 1.0 && eaten < 0.985;
	// it catches in half a second and fades as the fuel runs out
	float want = lit ? 1.0 - smoothstep(0.62, 1.0, eaten) : 0.0;
	burning += (want - burning) * (1.0 - exp(-dt * (want > burning ? 2.5 : 1.2)));
	if (burning > 0.02) {
		heat = max(heat, 1.0);
		eaten = min(eaten + burning * dt / P.rate.y * (0.6 + n2 * 0.9), 1.0);
	} else if (eaten > 0.6) {
		heat -= heat * P.rate.w * dt;
	}
	if (burning < 0.004 && want <= 0.0) burning = 0.0;
	imageStore(dst, c, vec4(clamp(heat, -4.0, 1.6), burning, eaten, surf));
}
