// Pressure wave of an explosion: a sphere that bends the picture behind it at its rim.
shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never, shadows_disabled, fog_disabled;

uniform sampler2D screen : hint_screen_texture, repeat_disable, filter_linear;
uniform float strength = 1.0;

void fragment() {
	float rim = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float ring = smoothstep(0.55, 0.9, rim) * (1.0 - smoothstep(0.94, 1.0, rim));
	vec2 push = NORMAL.xy * vec2(1.0, -1.0) * ring * 0.018 * strength;
	vec3 c = textureLod(screen, SCREEN_UV - push, 0.0).rgb;
	ALBEDO = c * (1.0 + ring * 0.05 * strength);
	ALPHA = clamp(ring * 4.0, 0.0, 1.0) * min(strength * 3.0, 1.0);
	LIGHT_VERTEX = vec3(0.0, 0.0, 1e6);      // no decals on it
}
