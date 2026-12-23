// Draws a simulated box of fire: a ray march inside a plain box mesh. Being an ordinary
// transparent material, it works in any scene, viewport, reflection probe and in the editor,
// with no compositor setup. Internal: AnyFire fills every uniform.
//
// What keeps it cheap: empty blocks are jumped over in one go, and the four pixels of each 2×2
// quad march at different depths and share the result through the derivatives (Penner, "Shader
// amortization using pixel quad message passing", GPU Pro 2): four times the samples for the
// price of one.
shader_type spatial;
render_mode unshaded, blend_premul_alpha, cull_front, depth_test_disabled, depth_draw_never, shadows_disabled, fog_disabled, ambient_light_disabled;

uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler3D gas : filter_linear, repeat_disable;             // soot, temperature, fuel, burn rate
uniform sampler3D light_field : filter_linear, repeat_disable;     // glow, emission, soot, occupancy (1/4)
uniform sampler3D blocks : filter_nearest, repeat_disable;         // is there anything here? (1/16)
uniform sampler3D shade : filter_linear, repeat_disable;           // sun that reaches the smoke
uniform sampler2D ramp : filter_linear, repeat_disable;

uniform vec3 box_size = vec3(1.0);       // metres
uniform float cell = 0.02;               // metres
uniform float t_max = 2.2;
uniform float brightness = 2.2;
uniform float flame_density = 16.0;
uniform float smoke_density = 6.0;
uniform vec3 smoke_color : source_color = vec3(0.16);
uniform float smoke_glow = 1.0;
uniform float hold_hue = 0.18;
uniform vec3 reaction = vec3(0.0);       // light of the reaction zone (1/m)
uniform float opacity = 1.0;
uniform vec3 sun_direction = vec3(0.0, 1.0, 0.0);   // axes of the box
uniform vec3 sun_light = vec3(0.0);
uniform vec3 ambient = vec3(0.01);
uniform int max_steps = 96;
uniform float step_scale = 1.0;          // cells per step (AnyFireServer raises it when the screen is full of fire)
// Width of the extra smoothing (cells). With cells bigger than a few pixels the grid would show.
// Each pixel of a quad reads towards a corner of its own, always the same along the ray: their
// average is a smooth filter for the price of one tap. (Changing corners at every step is closer to
// a B-spline, but the colour then depends on which one meets the flame first, and it shows as dots.)
uniform float soften = 0.0;
uniform bool share_quad = true;
// changes every frame: the leftover noise averages out instead of sitting on the screen
uniform float dither = 0.0;
// smoke right in front of the camera fades out (m)
uniform float near_fade = 0.1;
// Which way the gas leaves the box, 0..1 per axis: 1 when it gets to the wall still burning (a
// torch that is swung, a strong wind). There it cools down into a tip instead of ending at a wall.
uniform vec3 trail = vec3(0.0);

varying vec3 local_eye;
varying vec3 local_pos;

void vertex() {
	local_pos = VERTEX + 0.5;
	local_eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz + 0.5;
}

float sstep(float a, float b, float x) {
	float t = clamp((x - a) / (b - a), 0.0, 1.0);
	return t * t * (3.0 - 2.0 * t);
}

void fragment() {
	// metres, box axes, origin at the corner
	vec3 eye = local_eye * box_size;
	vec3 dir = local_pos * box_size - eye;
	float reach = length(dir);
	dir /= reach;
	if (PROJECTION_MATRIX[3][3] > 0.5) {
		// orthographic camera: parallel rays
		dir = normalize((inverse(MODEL_MATRIX) * vec4(-INV_VIEW_MATRIX[2].xyz, 0.0)).xyz * box_size);
		eye = local_pos * box_size - dir * 1000.0;
		reach = 1000.0;
	}
	vec3 inv = 1.0 / (dir + vec3(1e-6));
	vec3 a = -eye * inv;
	vec3 b = (box_size - eye) * inv;
	vec3 lo = min(a, b);
	vec3 hi = max(a, b);
	float t0 = max(max(lo.x, max(lo.y, lo.z)), 0.0);
	float t1 = min(hi.x, min(hi.y, hi.z));

	// stop at the opaque scene
	float depth = textureLod(depth_texture, SCREEN_UV, 0.0).r;
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	v.xyz /= v.w;
	if (PROJECTION_MATRIX[3][3] > 0.5) {
		t1 = min(t1, reach + (VERTEX.z - v.z));
	} else {
		t1 = min(t1, reach * v.z / VERTEX.z);      // same ray: distances scale with the view depth
	}

	float dl = max(cell * step_scale, (t1 - t0) / float(max_steps));
	ivec2 px = ivec2(FRAGCOORD.xy);
	// Where the samples start: a quarter of a step apart for the four pixels of the quad, plus a
	// little noise. (More noise shows as grain and hides nothing: measured.)
	vec2 cellxy = share_quad ? floor(FRAGCOORD.xy * 0.5) : floor(FRAGCOORD.xy);
	float phase = fract(52.9829189 * fract(dot(cellxy, vec2(0.06711056, 0.00583715))) + dither);
	if (share_quad) phase = 0.25 * (phase + float(((px.x ^ px.y) & 1) * 2 + (px.y & 1)));
	// The quad does not share across the outline of something in front of the fire. There each
	// pixel is on its own, so it has to read the gas where it is: off centre, it leaves a dotted line.
	float share = 0.0;
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
	if (share_quad) share = 1.0 - sstep(cell * 6.0, cell * 14.0, max(abs(dFdxFine(t1)), abs(dFdyFine(t1))));
#endif
	vec3 corner = vec3(float(px.x & 1), float(px.y & 1), 0.0) * 2.0 - 1.0;
	corner.z = corner.x * corner.y;      // a tetrahedron
	corner *= 0.25 * share * soften * cell / box_size;

	vec3 tint = textureLod(ramp, vec2(0.75 / t_max, 0.5), 0.0).rgb;
	tint /= max(max(tint.r, tint.g), max(tint.b, 1e-3));
	// smoke scatters forward: it lights up when seen against the sun
	float mu = dot(dir, sun_direction);
	float ahead = 0.55 + 0.45 * pow(max(mu, 0.0), 4.0) * 2.0;
	bool sunny = max(sun_light.r, max(sun_light.g, sun_light.b)) > 0.001;
	float block = cell * 16.0;

	vec3 color = vec3(0.0);
	float trans = 1.0;
	float n = 0.0;      // which sample of the ray
	for (int i = 0; i < max_steps + 48; i++) {
		float t = t0 + dl * (phase + n);
		if (t >= t1 || trans < 0.012) break;
		vec3 p = eye + dir * t;
		ivec3 k = ivec3(p / block);
		if (texelFetch(blocks, k, 0).r < 0.5) {
			// leave the block, landing on the next sample after it
			vec3 wall = ((vec3(k) + step(vec3(0.0), dir)) * block - p) * inv;
			float gone = t + max(min(wall.x, min(wall.y, wall.z)), 0.0);
			n = max(ceil((gone - t0) / dl - phase), n + 1.0);
			continue;
		}
		vec3 uvw = p / box_size;
		vec4 l = textureLod(light_field, uvw, 0.0);
		if (l.a < 0.02) {
			n += max(1.0, floor(cell * 3.6 / dl));
			continue;
		}
		vec4 g = textureLod(gas, uvw + corner, 0.0);
		g.rg *= 1.0 - sstep(0.15, 1.0, dot(uvw * 2.0 - 1.0, trail));
		float smoke = g.r * g.r / (g.r + 0.12) * smoke_density;
		float flame = sstep(0.1, 0.34, g.g) * g.g * flame_density;
		float close = smoothstep(0.0, near_fade, t);
		smoke *= close;
		flame *= close;
		float sigma = smoke + flame;
		if (sigma > 0.002) {
			vec3 fire = textureLod(ramp, vec2(g.g / t_max, 0.5), 0.0).rgb * brightness * (1.0 + min(g.a, 6.0) * 0.12);
			vec3 source = fire * flame;
			if (smoke > sigma * 0.02) {
				float sun = sunny ? textureLod(shade, uvw, 0.0).r : 1.0;
				vec3 glow = tint * (l.r / (1.0 + l.r * 0.12)) * smoke_glow;
				source += (glow + sun_light * sun * ahead + ambient * (0.45 + 0.55 * sun)) * smoke_color * smoke;
			}
			float seg = exp(-sigma * dl);
			// emission belongs to the flame, scattering to the smoke
			color += source / sigma * (1.0 - seg) * trans;
			trans *= seg;
		}
		// the reaction happens where the fuel runs out: the edge of the inner cone
		color += reaction * g.a * (0.2 + 3.2 * clamp(g.b * (1.0 - g.b), 0.0, 0.25)) * dl * trans;
		n += 1.0;
	}
	color /= 1.0 + max(max(color.r, color.g), color.b) * hold_hue;
	vec4 c = vec4(color, 1.0 - trans);
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
	if (share_quad) {
		vec2 s = share * (0.5 - vec2(float(px.x & 1), float(px.y & 1)));
		s.y *= sign(dFdyFine(FRAGCOORD.y));
		c += dFdxFine(c) * s.x;
		c += dFdyFine(c) * s.y;
	}
#endif
	c = max(c, vec4(0.0));
	ALBEDO = c.rgb * opacity;
	ALPHA = c.a * opacity;
	// Decals are painted on whatever surface is inside them, and the side of the box where the ray
	// starts would do: this takes it out of their reach (a scorch mark would float in the flames).
	LIGHT_VERTEX = vec3(0.0, 0.0, 1e6);
}
