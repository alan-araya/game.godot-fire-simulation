// Body shared by anyfire_burnable.gdshader and anyfire_burnable_double.gdshader.
#include "res://addons/anyfire/shaders/anyfire_output.gdshaderinc"

uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, hint_default_white;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D rough_tex : filter_linear_mipmap_anisotropic, hint_default_white;
uniform sampler2D metal_tex : filter_linear_mipmap_anisotropic, hint_default_white;
uniform vec4 rough_channel = vec4(0.0, 1.0, 0.0, 0.0);
uniform vec4 metal_channel = vec4(0.0, 0.0, 1.0, 0.0);
uniform float roughness : hint_range(0.0, 1.0) = 1.0;
uniform float metallic : hint_range(0.0, 1.0) = 0.0;
uniform float normal_scale = 1.0;
uniform bool use_normal = false;
uniform vec3 uv_scale = vec3(1.0);
uniform vec3 uv_offset = vec3(0.0);
uniform float scissor = 0.0;
uniform bool vertex_color = false;
uniform vec3 backlight : source_color = vec3(0.0);

uniform sampler3D burn_field : filter_linear, repeat_disable;
// Place of a point of the mesh in the burn field (0..1), and size of the field (m). Everything here
// is measured on the object itself, so the char goes with it when it is pushed, thrown or turned.
uniform mat4 mesh_to_field = mat4(1.0);
uniform vec3 field_size = vec3(1.0);
// 0..1, so that two equal objects do not crack alike
uniform float variation = 0.0;
uniform bool burnable = false;
// how much of the surface disappears when it is consumed (1: leaves, straw, cloth)
uniform float vanish : hint_range(0.0, 1.0) = 0.0;
// size of the char cells (m)
uniform float char_size = 0.08;
uniform float ember_glow = 2.6;
// seconds, set while it burns. Not TIME: with TIME and discard together Godot redraws every shadow
// the object casts on every frame.
uniform float clock = 0.0;

varying vec3 field_pos;

void vertex() {
	field_pos = (mesh_to_field * vec4(VERTEX, 1.0)).xyz;
	if (burnable && vanish > 0.0) {
		// leaves shrivel and droop before they go
		vec4 f = textureLod(burn_field, field_pos, 0.0);
		VERTEX -= NORMAL * f.b * 0.04;
	}
}

// (a different factor per axis: with one for all, the two sides of an edge would mirror each other)
float hash(vec3 p) {
	p = fract(p * vec3(0.3183099, 0.3678794, 0.4342945) + vec3(0.1, 0.23, 0.37));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float vnoise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

// distance to the border between char cells (cellular noise)
float cracks(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	float d1 = 8.0;
	float d2 = 8.0;
	for (int z = -1; z <= 1; z++)
	for (int y = -1; y <= 1; y++)
	for (int x = -1; x <= 1; x++) {
		vec3 o = vec3(float(x), float(y), float(z));
		vec3 h = vec3(hash(i + o), hash(i + o + 19.1), hash(i + o + 47.7));
		vec3 r = o + h - f;
		float d = dot(r, r);
		if (d < d1) { d2 = d1; d1 = d; } else if (d < d2) { d2 = d; }
	}
	return sqrt(d2) - sqrt(d1);
}

void fragment() {
	vec2 uv = UV * uv_scale.xy + uv_offset.xy;
	vec4 base = texture(albedo_tex, uv) * albedo;
	if (vertex_color) base *= COLOR;
	float rough = dot(texture(rough_tex, uv), rough_channel) * roughness;
	float metal = dot(texture(metal_tex, uv), metal_channel) * metallic;
	vec3 glow = vec3(0.0);
	if (scissor > 0.0 && base.a < scissor) discard;

	if (burnable) {
		vec4 f = textureLod(burn_field, field_pos, 0.0);
		vec3 at = field_pos * field_size / char_size + variation * 61.0;      // in char cells
		float n = vnoise(at * 1.3) * 0.65 + vnoise(at * 3.9) * 0.35;
		// scorched first, then black
		float scorch = smoothstep(0.35, 1.0, f.r + (n - 0.5) * 0.5) * 0.75;
		float black = smoothstep(0.04, 0.3, f.b + f.g * 0.12 + (n - 0.5) * 0.16);
		if (vanish > 0.0) {
			float hole = f.b * (1.0 + 0.35 * vanish) - n * 0.55 - 0.18;
			if (hole > 0.0 && f.b > 0.05) discard;
			// the rim of the hole glows
			glow += vec3(1.0, 0.24, 0.03) * smoothstep(-0.09, 0.0, hole) * f.g * ember_glow * 0.8;
		}
		vec3 brown = vec3(0.32, 0.2, 0.12);
		base.rgb = mix(base.rgb, base.rgb * (OUTPUT_IS_SRGB ? to_srgb(brown) : brown), scorch);
		if (black > 0.01) {
			float e = cracks(at);
			// some cracks are wide open, most are dark
			float open = smoothstep(0.38, 0.8, vnoise(at * 0.42 + 7.3));
			float line = (1.0 - smoothstep(0.01, 0.05 + 0.13 * open, e)) * (0.12 + open);
			vec3 coal = vec3(0.022, 0.02, 0.019) * (0.6 + smoothstep(0.0, 0.5, e));
			float ash = smoothstep(0.75, 1.0, f.b) * smoothstep(0.3, 0.8, n) * 0.6;
			coal = mix(coal, vec3(0.3, 0.29, 0.28), ash);
			base.rgb = mix(base.rgb, OUTPUT_IS_SRGB ? to_srgb(coal) : coal, black);
			rough = mix(rough, 0.96, black);
			metal *= 1.0 - black;
			// embers breathe in the cracks while it burns and for a while after
			float pulse = 0.55 + 0.45 * vnoise(at * 0.8 + vec3(0.0, clock * 0.7, clock * 0.4));
			float hot = clamp(max(f.g, (f.r - 0.35) * 0.7 * step(0.6, f.b)), 0.0, 1.0);
			glow += vec3(1.0, 0.2, 0.025) * (line * 1.2 + 0.05) * hot * pulse * black * ember_glow * (1.0 - ash * 0.7);
		}
	}
	ALBEDO = base.rgb;
	ROUGHNESS = rough;
	METALLIC = metal;
	EMISSION = OUTPUT_IS_SRGB ? to_srgb(glow) : glow;
	BACKLIGHT = backlight;
	if (use_normal) {
		NORMAL_MAP = texture(normal_tex, uv).rgb;
		NORMAL_MAP_DEPTH = normal_scale;
	}
	if (!FRONT_FACING) NORMAL = -NORMAL;
}
