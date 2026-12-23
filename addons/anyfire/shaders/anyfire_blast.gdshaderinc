// What an explosion throws around. Where each piece is depends only on its number and on the age of
// the blast: there is no particle system behind, so it looks the same in every renderer, follows
// slow motion and costs nothing on the CPU. AnyFireBlast fills the uniforms.
//
// Lengths, speeds and times are those of an explosion of size 1, around the point where it went off.

uniform float age = -1.0;            // s since the blast
uniform float seed = 0.0;            // 0..1
uniform vec3 centre = vec3(0.0);     // where it went off (world)
uniform float scale = 1.0;           // AnyFireExplosion.size
uniform float ground = -1e6;         // height of the ground (-1e6: none near)
uniform float open = 1.0;            // 0 on the ground: everything goes up · 1 in mid-air
uniform vec3 wind = vec3(0.0);       // m/s
uniform vec3 fire_at = vec3(0.0);    // middle of the fire (world)
uniform float side = 0.0;            // which half to draw: 1 in front of the fire, -1 behind, 0 both

const vec4 NOWHERE = vec4(2.0, 2.0, 2.0, 1.0);

float rnd(uint id, uint k) {
	uint n = id * 1973u + k * 9277u + uint(seed * 60013.0) * 26699u + 1u;
	n = (n ^ 61u) ^ (n >> 16u);
	n *= 9u;
	n = n ^ (n >> 4u);
	n *= 668265261u;
	n = n ^ (n >> 15u);
	return float(n & 16777215u) / 16777215.0;
}

// any direction; close to the ground, only upwards
vec3 way_out(float a, float b) {
	float y = mix(b, b * 2.0 - 1.0, open);
	float r = sqrt(max(1.0 - y * y, 0.0));
	return vec3(cos(a * TAU) * r, y, sin(a * TAU) * r);
}

// thrown at v0 from p0: drag, gravity and wind
vec3 flight(vec3 p0, vec3 v0, float drag, float fall, vec3 air, float t, out vec3 v) {
	vec3 drift = air - vec3(0.0, fall / drag, 0.0);
	float e = exp(-drag * t);
	v = drift + (v0 - drift) * e;
	return p0 + drift * t + (v0 - drift) * (1.0 - e) / drag;
}

// when that flight comes down to the height h (Newton from the far side, which never overshoots)
float landing(float y0, float vy, float drag, float fall, float h) {
	float d = -fall / drag;
	float t = vy > d ? (y0 - h + (vy - d) / drag) / -d : 0.0;
	for (int i = 0; i < 7; i++) {
		float e = exp(-drag * t);
		float y = y0 + d * t + (vy - d) * (1.0 - e) / drag - h;
		t = max(t - y / min(d + (vy - d) * e, -0.001), 0.0);
	}
	return t;
}

// The same with a floor: it bounces twice and stays there. rest: seconds since it stopped.
vec3 thrown(vec3 p0, vec3 v0, float drag, float fall, vec3 air, float bounce, float h, float t, out vec3 v, out float rest) {
	rest = 0.0;
	p0.y = max(p0.y, h);
	vec3 p = flight(p0, v0, drag, fall, air, t, v);
	if (h < -1e5) return p;
	for (int i = 0; i < 2; i++) {
		if (p.y >= h) return p;
		float hit = min(landing(p0.y, v0.y, drag, fall, h), t);
		p0 = flight(p0, v0, drag, fall, air, hit, v);
		p0.y = h;
		t -= hit;
		v0 = vec3(v.x * 0.55, -v.y * bounce, v.z * 0.55);
		if (v0.y < 0.5) break;
		p = flight(p0, v0, drag, fall, air, t, v);
	}
	if (p.y >= h && v0.y >= 0.5) return p;
	// it has run out of bounces: slides to a stop
	float slide = v0.y < 0.5 ? 0.0 : min(landing(p0.y, v0.y, drag, fall, h), t);
	p0 = flight(p0, v0, drag, fall, air, slide, v);
	p0.y = h;
	rest = t - slide;
	v = vec3(0.0);
	return p0;
}

// is it on the half of the fire that this pass draws?
bool other_side(vec3 world, vec3 forward) {
	return side != 0.0 && dot(fire_at - world, forward) * side < 0.0;
}

mat3 turned(vec3 axis, float angle) {
	float c = cos(angle);
	float s = sin(angle);
	float k = 1.0 - c;
	return mat3(
		vec3(c + axis.x * axis.x * k, axis.x * axis.y * k + axis.z * s, axis.x * axis.z * k - axis.y * s),
		vec3(axis.x * axis.y * k - axis.z * s, c + axis.y * axis.y * k, axis.y * axis.z * k + axis.x * s),
		vec3(axis.x * axis.z * k + axis.y * s, axis.y * axis.z * k - axis.x * s, c + axis.z * axis.z * k));
}
