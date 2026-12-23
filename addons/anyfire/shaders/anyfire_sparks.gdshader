// Sparks and embers: particles carried by the simulated air (3D fires) or by cheap curl noise
// (2D fires, or outside the box).
shader_type particles;
render_mode keep_data;

uniform vec3 emitter_size = vec3(0.1);
uniform bool ball = false;                          // born on the skin of a ball, not all over a box
uniform float floor_y = -1e6;                       // and never below this height
uniform float speed = 1.2;
uniform float gravity = 0.0;
uniform float carry : hint_range(0.0, 1.0) = 0.0;   // 1: follow the velocity field
uniform float strength : hint_range(0.0, 1.0) = 1.0;
uniform vec3 burst = vec3(0.0);
uniform float radial = 0.0;
uniform vec3 wind = vec3(0.0);
uniform float eddy = 0.25;
uniform sampler3D velocity_field : filter_linear, repeat_disable;
uniform mat4 world_to_box = mat4(1.0);   // world → uvw of the box
uniform mat3 box_to_world = mat3(1.0);

float hash(uint n) {
	n = (n << 13U) ^ n;
	n = n * (n * n * 15731U + 789221U) + 1376312589U;
	return float(n & 0x7fffffffU) / 2147483647.0;
}

vec3 rand3(uint n) {
	return vec3(hash(n), hash(n + 71U), hash(n + 139U));
}

// cheap pseudo-curl
vec3 stir(vec3 p, float t) {
	return vec3(
		sin(p.y * 1.7 + t * 1.3) + cos(p.z * 2.3 - t),
		sin(p.z * 1.9 - t * 0.7) * 0.6,
		sin(p.x * 2.1 + t * 0.9) + cos(p.y * 1.3 + t * 1.1)) * 0.5;
}

void start() {
	uint n = NUMBER * 7919U + RANDOM_SEED + uint(TIME * 97.0) * 31U;
	vec3 r = rand3(n) * 2.0 - 1.0;
	vec3 q = rand3(n + 977U);
	ACTIVE = q.x < strength;
	if (ball) r /= max(length(r), 0.6);
	vec3 at = (EMISSION_TRANSFORM * vec4(r * emitter_size, 1.0)).xyz;
	at.y = max(at.y, 2.0 * floor_y - at.y);
	TRANSFORM[3].xyz = at;
	vec3 up = vec3(r.x * 0.5, 0.4 + q.y, r.z * 0.5) * speed;
	vec3 out_dir = normalize(r + vec3(0.0, 0.35, 0.0) + vec3(1e-4));
	VELOCITY = up + mat3(EMISSION_TRANSFORM) * (burst * (0.3 + q.z)) + out_dir * radial * (0.25 + q.z);
	CUSTOM = vec4(0.0, 0.45 + q.y * 0.9, 0.6 + q.z * 0.8, 0.0);   // age, size, life
	COLOR = vec4(1.0);
	TRANSFORM[1].xyz = VELOCITY;   // the draw shader stretches the spark along it
}

void process() {
	CUSTOM.x += DELTA / LIFETIME;
	vec3 p = TRANSFORM[3].xyz;
	vec3 air = wind + stir(p / max(eddy, 0.02), TIME * 2.0) * speed * 0.6 + vec3(0.0, speed * 0.45, 0.0);
	if (carry > 0.0) {
		vec3 uvw = (world_to_box * vec4(p, 1.0)).xyz;
		vec3 edge = min(uvw, 1.0 - uvw);
		float inside = smoothstep(0.0, 0.06, min(edge.x, min(edge.y, edge.z)));
		vec3 field = box_to_world * textureLod(velocity_field, uvw, 0.0).xyz;
		air = mix(air, field + stir(p / max(eddy, 0.02), TIME * 2.0) * speed * 0.35, inside * carry);
	}
	// light embers are dragged by the air, heavy sparks keep going
	float follow = gravity > 1.0 ? 1.2 : 4.0;
	VELOCITY = mix(air, VELOCITY, exp(-follow * DELTA));
	VELOCITY.y -= gravity * DELTA;
	float left = clamp(1.0 - CUSTOM.x / CUSTOM.z, 0.0, 1.0);
	if (left <= 0.0) ACTIVE = false;
	COLOR.a = left;
	TRANSFORM[1].xyz = VELOCITY;
}
