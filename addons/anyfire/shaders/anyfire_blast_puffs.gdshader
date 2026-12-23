// What an explosion raises that is not solid: the dust that runs along the ground, the spray of dirt
// of the first instant, the tails of the burning pieces, the flash and, where nothing is simulated,
// the fireball itself.
//
// Every puff is a picture of a small cloud (props/puffs.png) that keeps how light gets into it from
// each side instead of a colour, so the sun and the fire light it on the right side.
//
// Its light is written as if it were specular and its ALBEDO is black: a decal on the ground paints
// the ALBEDO of whatever is inside it, and would show on the empty corners of the puffs.
//
// The Compatibility renderer draws the whole mesh once more for each light that casts shadows and
// adds it on top, so the puffs in front would not cover the light of those behind. There the lights
// that matter come as uniforms. It also blends after the tone mapping: only a plain mix of colours
// stays in range.
shader_type spatial;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
render_mode world_vertex_coords, unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, ambient_light_disabled;
#else
render_mode world_vertex_coords, blend_premul_alpha, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, ambient_light_disabled;
#endif

#include "res://addons/anyfire/shaders/anyfire_output.gdshaderinc"
#include "res://addons/anyfire/shaders/anyfire_blast.gdshaderinc"

const uint DUST = 0u;
const uint SPRAY = 1u;
const uint TAILS = 2u;
const uint FLASH = 3u;
const uint BALL = 4u;
const uint FAN = 6u;             // trails of dirt that leave more or less together

uniform sampler2D picture : filter_linear_mipmap, repeat_disable;
uniform sampler2D ramp : filter_linear, repeat_disable;
uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform float t_max = 2.2;
uniform float glow = 2.6;
uniform vec3 dust_color = vec3(0.25, 0.2, 0.15);      // linear
uniform vec3 smoke_color = vec3(0.05);                // linear
uniform vec3 ambient = vec3(0.05);
uniform int spray_puffs = 3;     // puffs in each trail of dirt
uniform int tail_puffs = 44;     // puffs in the tail of each burning piece
uniform vec4 lumps[96];          // the fireball: where each lump is, its number
uniform float ball_radius = 1.0;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 sun_light = vec3(0.0);                   // linear
uniform vec3 lamp_at = vec3(0.0);                     // light of the fire
uniform vec4 lamp = vec4(0.0, 0.0, 0.0, 1.0);         // linear, range
uniform vec4 flash_light = vec4(0.0, 0.0, 0.0, 1.0);

varying flat vec3 from_sun;      // where each light comes from (view space) and what arrives
varying flat vec3 from_lamp;
varying flat vec3 lamp_here;
varying flat vec3 from_flash;
varying flat vec3 flash_here;
#endif

varying flat vec3 axis_x;        // axes of the picture, view space
varying flat vec3 axis_y;
varying flat vec4 tone;          // colour, opacity
varying flat vec4 burn;          // temperature, brightness, how much is eaten away, softness (m)
varying flat vec4 cut;           // how gradual its outline is, how flat its light, picture turned over, blur
varying flat vec4 glare;         // flash: where its middle is on the screen, depth, strength
varying vec2 spot;
varying vec3 round_;             // place in the quad, how much it fades towards the rim
// set per pixel, for light()
varying vec3 inlet;              // how light gets in from the right, from above, from the front
varying vec4 paint;              // colour times opacity, opacity

// one burning piece
vec3 chunk(uint j, float t, out vec3 v, out float rest) {
	uint n = j + 900u;
	vec3 way = way_out(rnd(n, 1u), mix(0.22, 0.9, rnd(n, 2u)));
	float quick = rnd(n, 3u);
	return thrown(way * 0.4, way * mix(8.5, 18.0, quick), mix(0.18, 0.45, rnd(n, 4u)), 9.8, wind * 0.1, 0.22, ground + 0.05, t, v, rest);
}

#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
// what an omni light of the engine would give at that distance
vec3 arriving(vec4 light, float d) {
	float window = max(1.0 - pow(d / light.w, 4.0), 0.0);
	return light.rgb * window * window / max(d, 0.5);
}
#endif

void vertex() {
	// UV2: number of the puff, what it is
	uint n = uint(UV2.x + 0.5);
	uint kind = uint(UV2.y + 0.5);
	uint id = n + 20000u + kind * 7000u;
	vec2 corner = UV * 2.0 - 1.0;
	vec3 p = vec3(0.0);
	float wide = 0.0;                      // half width; 0: not there
	float squash = 1.0;                    // height for its width
	vec3 along = vec3(0.0);                // stretched this much to each side
	float roll = rnd(id, 1u) * TAU;
	tone = vec4(dust_color, 0.0);
	burn = vec4(0.0, 0.0, 0.0, 0.3);
	cut = vec4(0.45, 0.0, rnd(id, 21u) < 0.5 ? -1.0 : 1.0, 0.0);
	glare = vec4(0.0);
	round_ = vec3(corner, 0.0);

	if (kind == DUST) {
		// a ring that runs along the ground, stops and hangs there
		float life = mix(1.6, 4.4, rnd(id, 2u));
		float t = age - 0.03;
		if (t > 0.0 && t < life && open < 0.99) {
			float inner = step(rnd(id, 3u), 0.3);
			float a = (float(n) + rnd(id, 4u)) * 2.39996;
			float far = pow(rnd(id, 5u), 1.4);
			float reach = mix(mix(2.6, 5.9, far), mix(0.5, 2.8, far), inner);
			float drag = mix(2.8, 5.0, rnd(id, 6u));
			float gone = 1.0 - exp(-drag * t);
			float u = t / life;
			wide = mix(0.3, mix(0.8, 1.9, rnd(id, 7u)), 1.0 - exp(-t * 2.2)) + t * 0.22;
			squash = mix(0.42, 0.7, rnd(id, 11u));
			p = vec3(cos(a), 0.0, sin(a)) * (0.5 + reach * gone);
			p.y = ground + wide * squash * 0.6 + mix(0.02, 0.35, rnd(id, 8u)) * t * (0.4 + inner);
			p += wind * (t - (1.0 - exp(-1.2 * t)) / 1.2);
			roll = (rnd(id, 9u) - 0.5) * (0.7 + t * 0.3);
			tone = vec4(dust_color * mix(0.8, 1.15, rnd(id, 10u)), mix(0.55, 0.3, far * (1.0 - inner)) * smoothstep(0.0, 0.1, t) * pow(1.0 - u, 1.4) * (1.0 - open));
			burn.z = mix(0.0, 0.25, u);
			burn.w = 0.7 * scale;
			cut.xy = vec2(0.95, 0.5);
			cut.w = 1.4;
			round_.z = 1.0;
		}
	} else if (kind == SPRAY) {
		// trails of dirt in fans, out before the fire: thick where they start, sharp where they end
		uint j = n / uint(spray_puffs) + 300u;
		uint f = j / FAN + 5000u;
		float k = float(n % uint(spray_puffs)) / float(max(spray_puffs - 1, 1));
		float life = mix(0.28, 0.85, rnd(j, 1u)) * mix(1.25, 0.8, k);
		if (age > 0.0 && age < life) {
			vec3 way = way_out(rnd(f, 2u), pow(rnd(f, 3u), 1.3) * 0.92);
			way += (vec3(rnd(j, 2u), rnd(j, 3u), rnd(j, 6u)) - 0.5) * 0.8;
			way.y = mix(max(way.y, 0.03), way.y, open);
			way = normalize(way);
			float drag = mix(7.0, 14.0, rnd(j, 4u));
			float reach = mix(1.6, 3.9, rnd(f, 5u)) * mix(0.5, 1.2, rnd(j, 5u));
			float u = age / life;
			vec3 v;
			p = flight(way * 0.2, way * reach * drag * mix(0.4, 1.0, k), drag, 9.8 * 1.6, wind * 0.6, age, v);
			p.y = max(p.y, ground + 0.04);
			wide = mix(0.03, 0.085, rnd(j, 7u)) * mix(1.7, 0.8, k) * (1.0 + 4.0 * (1.0 - exp(-age * 2.4)));
			along = way * reach * 0.6 / float(max(spray_puffs - 1, 1)) * 0.78 * (1.0 - exp(-drag * age));
			roll = 0.0;
			tone = vec4(dust_color * mix(0.16, 0.6, rnd(j, 8u)), mix(0.75, 0.95, k) * smoothstep(0.0, 0.012, age) * pow(1.0 - u, 1.2));
			burn.z = mix(0.02, 0.5, u);
			burn.w = 0.1 * scale;
			cut.xy = vec2(0.7, 0.35);
			cut.w = 0.6;
		}
	} else if (kind == TAILS) {
		// what a burning piece leaves on its way: flame first, then smoke
		uint j = n / uint(tail_puffs);
		uint k = n % uint(tail_puffs);
		float until = mix(1.0, 3.1, rnd(j + 900u, 5u));
		// one in four is a big piece
		float fat = mix(0.5, 0.95, rnd(j + 900u, 6u)) * (j % 4u == 0u ? 1.7 : 1.0);
		float born;
		float gap = 0.022;
		if (k < 4u) {
			born = min(age, until) - float(k) * gap;      // the piece itself
		} else {
			float x = (float(k) - 4.0 + rnd(id, 2u)) / float(tail_puffs - 4);
			born = until * pow(x, 1.4);
			gap = until * 1.4 / float(tail_puffs - 4) * pow(x, 0.4);
		}
		float t = age - born;
		float flame = mix(0.10, 0.26, rnd(id, 3u)) * mix(0.8, 1.3, fat);
		float life = mix(0.6, 1.9, rnd(id, 4u));
		if (born >= 0.0 && t > 0.0 && t < life && (k >= 4u || age < until)) {
			vec3 v;
			float rest;
			p = chunk(j, born, v, rest);
			float drift = t - (1.0 - exp(-3.0 * t)) / 3.0;
			p += v * 0.07 * (1.0 - exp(-6.0 * t));
			p += (wind + vec3(0.0, mix(0.7, 1.5, rnd(id, 5u)), 0.0)) * drift;
			p.y += (rest > 0.0 ? 1.3 : 0.3) * min(t, flame);
			p += (vec3(rnd(id, 6u), rnd(id, 7u), rnd(id, 8u)) - 0.5) * (0.04 + 0.45 * drift);
			float dying = 1.0 - smoothstep(0.55, 1.0, born / until) * 0.65;
			wide = mix(0.055, 0.1, rnd(id, 9u)) * fat * dying * (1.0 + 3.2 * pow(t, 0.7));
			along = v * gap * 1.25;
			roll += (rnd(id, 10u) - 0.5) * t * 2.0;
			float u = t / life;
			float cold = t / flame;
			tone = vec4(smoke_color * mix(0.8, 1.5, rnd(id, 11u)), 0.3 * dying * smoothstep(0.35, 1.5, cold) * pow(1.0 - u, 1.4));
			burn = vec4(mix(1.2, 0.5, min(cold, 1.0)), (1.0 - smoothstep(0.4, 1.0, cold)) * mix(0.6, 1.1, rnd(id, 12u)), mix(0.0, 0.3, u), 0.08 * scale);
			cut.xy = vec2(mix(0.45, 1.0, min(cold * 0.6, 1.0)), 0.5);
			cut.w = min(cold, 2.0);
		}
	} else if (kind == BALL) {
		// AnyFireBlast moves the lumps and sorts them: they cool down and turn into smoke here
		vec4 l = lumps[n];
		id = uint(l.w + 0.5) + 60000u;
		float u = age / 5.8;
		if (u >= 0.0 && u < 1.0) {
			p = l.xyz + wind * (age - (1.0 - exp(-1.2 * age)) / 1.2);
			wide = ball_radius * mix(0.36, 0.58, rnd(id, 2u));
			p.y = max(p.y, ground + wide * 0.45);
			roll = rnd(id, 1u) * TAU + (rnd(id, 3u) - 0.5) * age * 1.4;
			float T = 0.3 + 1.15 * exp(-age * mix(0.75, 1.5, rnd(id, 4u)));
			tone = vec4(smoke_color * mix(0.5, 1.1, rnd(id, 5u)), 0.96 * smoothstep(0.0, 0.02, age) * pow(1.0 - u, 1.3));
			burn = vec4(T, smoothstep(0.4, 0.62, T), mix(0.0, 0.3, u), 0.6 * scale);
			cut = vec4(mix(0.4, 1.3, smoothstep(0.2, 0.7, u)), 0.15, rnd(id, 21u) < 0.5 ? -1.0 : 1.0, u * 2.0);
		}
	} else if (age >= 0.0 && age < 0.16) {
		// flash: a glare over everything for a few frames
		glare.w = exp(-age / 0.030);
		wide = 5.0;
		p.y = 0.8 * (1.0 - open);
		roll = 0.0;
	}

	vec3 world = centre + p * scale;
	vec3 forward = -INV_VIEW_MATRIX[2].xyz;
	wide *= scale;
	if (kind == FLASH) {
		if (side < 0.0 || dot(world - CAMERA_POSITION_WORLD, forward) < 0.1) wide = 0.0;
	} else if (other_side(world, forward)) {
		wide = 0.0;
	}
	vec3 to_eye = normalize(CAMERA_POSITION_WORLD - world);
	vec3 up = INV_VIEW_MATRIX[1].xyz;
	vec3 right = INV_VIEW_MATRIX[0].xyz;
	float tall = wide * squash;
	// how much of the stretch is seen from here
	vec3 seen = (along - to_eye * dot(along, to_eye)) * scale;
	float len = length(seen);
	if (len > wide * 0.3) {
		up = seen / len;
		right = normalize(cross(up, to_eye));
		tall = wide + len;
	} else {
		float c = cos(roll);
		float s = sin(roll);
		vec3 r = right * c + up * s;
		up = up * c - right * s;
		right = r;
	}
	VERTEX = world + (right * corner.x * wide + up * corner.y * tall) * step(1e-5, wide);
	NORMAL = to_eye;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	mat3 turn = mat3(VIEW_MATRIX);
	from_sun = turn * sun_dir;
	from_lamp = turn * normalize(lamp_at - world + vec3(0.0, 1e-3, 0.0));
	lamp_here = kind == BALL ? vec3(0.0) : arriving(lamp, distance(lamp_at, world));
	vec3 burst = centre + vec3(0.0, 0.9 * scale, 0.0);
	from_flash = turn * normalize(burst - world + vec3(0.0, 1e-3, 0.0));
	flash_here = kind == BALL ? vec3(0.0) : arriving(flash_light, distance(burst, world));
#endif
	axis_x = mat3(VIEW_MATRIX) * right * cut.z;
	axis_y = mat3(VIEW_MATRIX) * up;
	float tile = floor(rnd(id, 20u) * 15.999);
	spot = (vec2(corner.x * cut.z, -corner.y) * 0.5 + 0.5 + vec2(mod(tile, 4.0), floor(tile / 4.0))) * 0.25;
	POSITION = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(VERTEX, 1.0));
	if (kind == FLASH) {
		// in front of everything: fragment() finds out how much of the source is in sight
		spot = corner;
		vec4 at = VIEW_MATRIX * vec4(world, 1.0);
		vec4 clip = PROJECTION_MATRIX * at;
		glare.xy = clip.xy / clip.w * 0.5 + 0.5;
		glare.z = at.z;
		POSITION.z = POSITION.w * 0.9999;
	}
}

// how much of a light that comes from l is sent to the camera
float lit(vec3 l, vec3 view, vec3 way_in, float cover) {
	float got = way_in.z * (0.5 + 0.4 * dot(l, view)) + way_in.x * dot(l, axis_x) * 0.85 + way_in.y * dot(l, axis_y) * 0.85;
	// seen against the light, thin smoke glows
	return max(got, 0.0) + 0.35 * pow(max(-dot(l, view), 0.0), 3.0) * (1.0 - cover);
}

float view_z(vec2 uv, mat4 inv_projection) {
	float depth = textureLod(depth_texture, uv, 0.0).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec4 v = inv_projection * vec4(vec3(uv, depth) * 2.0 - 1.0, 1.0);
#else
	vec4 v = inv_projection * vec4(uv * 2.0 - 1.0, depth, 1.0);
#endif
	return v.z / v.w;
}

void fragment() {
	inlet = vec3(0.0);
	paint = vec4(0.0);
	vec3 fire = vec3(0.0);
	if (glare.w > 0.0) {
		const vec2 TAPS[5] = { vec2(0.0), vec2(0.8, 0.3), vec2(-0.8, 0.3), vec2(0.3, 1.0), vec2(-0.3, 0.6) };
		vec2 reach = vec2(PROJECTION_MATRIX[0][0], -PROJECTION_MATRIX[1][1]) * scale * 0.35 / -glare.z;
		vec2 middle = vec2(glare.x, 1.0 - glare.y);
		float in_sight = 0.0;
		for (int i = 0; i < 5; i++) in_sight += step(view_z(middle + TAPS[i] * reach, INV_PROJECTION_MATRIX), glare.z + scale) * 0.2;
		float d = dot(spot, spot);
		fire = vec3(1.0, 0.80, 0.52) * (exp(-d * 7.0) * 2.4 + exp(-d * 40.0) * 14.0) * glare.w * in_sight * smoothstep(1.0, 0.5, d);
	} else {
		// metres to the scene behind, along the ray
		float room = VERTEX.z - view_z(SCREEN_UV, INV_PROJECTION_MATRIX);
		vec4 puff = texture(picture, spot, cut.w);
		float body = smoothstep(burn.z, burn.z + cut.x, puff.a) * clamp(room / burn.w, 0.0, 1.0) * smoothstep(0.15, 1.2, -VERTEX.z);
		float rim = max(1.0 - dot(round_.xy, round_.xy), 0.0);
		body *= mix(1.0, rim * rim * (3.0 - 2.0 * rim), round_.z);
		paint = vec4(tone.rgb, 1.0) * body * tone.a;
		inlet = mix(vec3(puff.rg * 2.0 - 1.0, puff.b), vec3(0.0, 0.0, 0.72), vec3(cut.y));
		fire = paint.rgb * ambient * (0.35 + 0.65 * inlet.z);
		if (burn.y > 0.0) {
			// hotter in the thick of it, colder in its folds
			float T = burn.x * mix(0.62, 1.14, puff.a * puff.b);
			fire += textureLod(ramp, vec2(T / t_max, 0.5), 0.0).rgb * glow * burn.y * body;
			paint.a = max(paint.a, min(body * burn.y * 1.1, 1.0));
		}
	}
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 light = sun_light * lit(from_sun, VIEW, inlet, paint.a) + lamp_here * lit(from_lamp, VIEW, inlet, paint.a) + flash_here * lit(from_flash, VIEW, inlet, paint.a);
	fire += paint.rgb * light;
	fire /= max(paint.a, 1e-3);
	if (glare.w > 0.0) {
		paint.a = 1.0 - exp(-fire.r * 1e-3);
		fire = vec3(5.0, 4.2, 3.0);
	}
	ALBEDO = to_srgb(fire);
	ALPHA = paint.a;
#else
	ALBEDO = vec3(0.0);
	EMISSION = fire;
	ALPHA = paint.a;
	ROUGHNESS = 1.0;
#endif
}

#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
void light() {
	SPECULAR_LIGHT += paint.rgb * lit(LIGHT, VIEW, inlet, paint.a) * ATTENUATION * LIGHT_COLOR / PI;
}
#endif
