// Draws a 2D fire: one layer of the simulated texture array on an upright quad that faces the
// camera. The optical depth is integrated as if the flame were `depth` metres thick, so the
// colours match the 3D version. Internal: AnyFire fills every uniform.
shader_type spatial;
render_mode unshaded, blend_premul_alpha, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, ambient_light_disabled;

uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2DArray gas : filter_linear, repeat_disable;
uniform sampler2D ramp : filter_linear, repeat_disable;
uniform float t_max = 2.2;
uniform float brightness = 2.2;
uniform float flame_density = 16.0;
uniform float smoke_density = 6.0;
uniform float depth = 0.12;
uniform vec3 smoke_color : source_color = vec3(0.16);
uniform float smoke_glow = 1.0;
uniform float hold_hue = 0.18;
uniform vec3 reaction = vec3(0.0);           // light of the reaction zone (1/m)
uniform vec3 sun_light = vec3(0.0);
uniform vec3 ambient = vec3(0.01);
// -1: debug view, shows the bare quad (the trick, with the lid off)
uniform float reveal = 0.0;

instance uniform vec4 card = vec4(0.0, 1.0, 1.0, 1.0);       // layer, mirror (±1), opacity, scale of the fire
instance uniform vec4 frame = vec4(1.0, 1.5, 0.0, 0.0);      // width, height (m), offset of the bottom left corner
instance uniform vec4 glow = vec4(0.0);                      // emission centre (m), emission
instance uniform vec4 trail = vec4(0.0);                     // xy: see anyfire_volume.gdshader (axes of the card)

varying vec2 metres;
varying float view_z;

void vertex() {
	vec3 at = MODEL_MATRIX[3].xyz;
	vec3 eye = normalize(CAMERA_POSITION_WORLD - at);
	vec3 up = vec3(0.0, 1.0, 0.0);
	vec3 right = cross(up, eye);
	float flat_len = length(right);
	right = flat_len > 1e-3 ? right / flat_len : INV_VIEW_MATRIX[0].xyz;
	// seen from above an upright card would become a line: lean it back towards the camera
	float steep = smoothstep(0.35, 0.95, abs(eye.y));
	vec3 lean = normalize(cross(eye, right));
	up = normalize(mix(up, lean, steep * 0.75));
	metres = UV * vec2(1.0, -1.0) + vec2(0.0, 1.0);
	metres *= frame.xy;
	vec2 q = metres + frame.zw;
	vec3 world = at + right * q.x + up * q.y;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(world, 1.0)).xyz;
	view_z = (VIEW_MATRIX * vec4(world, 1.0)).z;
}

float sstep(float a, float b, float x) {
	float t = clamp((x - a) / (b - a), 0.0, 1.0);
	return t * t * (3.0 - 2.0 * t);
}

// cubic B-spline from 4 bilinear taps: no diamond pattern when the card fills the screen
vec4 smooth_gas(vec2 uv, float layer) {
	vec2 n = vec2(textureSize(gas, 0).xy);
	vec2 p = uv * n - 0.5;
	vec2 f = fract(p);
	p -= f;
	vec2 f2 = f * f;
	vec2 f3 = f2 * f;
	vec2 w0 = (1.0 - f) * (1.0 - f) * (1.0 - f) / 6.0;
	vec2 w1 = (4.0 - 6.0 * f2 + 3.0 * f3) / 6.0;
	vec2 w3 = f3 / 6.0;
	vec2 w2 = 1.0 - w0 - w1 - w3;
	vec2 g0 = w0 + w1;
	vec2 g1 = w2 + w3;
	vec2 h0 = (p - 0.5 + w1 / g0) / n;
	vec2 h1 = (p + 1.5 + w3 / g1) / n;
	return (textureLod(gas, vec3(h0.x, h0.y, layer), 0.0) * g0.x + textureLod(gas, vec3(h1.x, h0.y, layer), 0.0) * g1.x) * g0.y
		+ (textureLod(gas, vec3(h0.x, h1.y, layer), 0.0) * g0.x + textureLod(gas, vec3(h1.x, h1.y, layer), 0.0) * g1.x) * g1.y;
}

void fragment() {
	vec2 uv = metres / frame.xy;
	if (card.y < 0.0) uv.x = 1.0 - uv.x;
	vec4 g = smooth_gas(uv, card.x);
	g.rg *= 1.0 - sstep(0.15, 1.0, dot(metres / frame.xy * 2.0 - 1.0, trail.xy));
	float thick = depth * card.w;
	float smoke = g.r * g.r / (g.r + 0.12) * smoke_density / card.w * thick;
	float flame = sstep(0.1, 0.34, g.g) * g.g * flame_density / card.w * thick;
	float sigma = smoke + flame;
	vec3 tint = textureLod(ramp, vec2(0.75 / t_max, 0.5), 0.0).rgb;
	tint /= max(max(tint.r, tint.g), max(tint.b, 1e-3));

	// fade where the card cuts through walls, floors or characters
	float d = textureLod(depth_texture, SCREEN_UV, 0.0).r;
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d, 1.0);
	float gap = view_z - v.z / v.w;
	float soft = clamp(gap / max(thick, 0.02) + 0.5, 0.0, 1.0);

	vec3 color = vec3(0.0);
	float alpha = 0.0;
	if (sigma > 0.001) {
		vec3 fire = textureLod(ramp, vec2(g.g / t_max, 0.5), 0.0).rgb * brightness * (1.0 + min(g.a, 6.0) * 0.12);
		vec2 to = (uv * frame.xy - glow.xy) / card.w;
		vec3 lit = (tint * glow.z / (dot(to, to) * 14.0 + 0.12) * smoke_glow + sun_light * 0.45 + ambient) * smoke_color;
		alpha = 1.0 - exp(-sigma);
		color = (fire * flame + lit * smoke) / sigma * alpha;
		color /= 1.0 + max(max(color.r, color.g), color.b) * hold_hue;
	}
	color += reaction * g.a * (0.2 + 3.2 * clamp(g.b * (1.0 - g.b), 0.0, 0.25)) * depth * (1.0 - alpha);
	color *= soft * card.z;
	alpha *= soft * card.z;
	if (reveal > 0.0) {
		// the bare card: black, with a thin frame
		vec2 e = min(uv, 1.0 - uv) * frame.xy;
		float line = 1.0 - step(0.006, min(e.x, e.y));
		color = mix(color, color + vec3(0.02) + line * vec3(0.5), reveal);
		alpha = mix(alpha, 1.0, reveal);
	}
	ALBEDO = color;
	ALPHA = alpha;
	LIGHT_VERTEX = vec3(0.0, 0.0, 1e6);      // no decals on it
}
