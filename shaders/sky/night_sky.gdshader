// Céu: crepúsculo tempestuoso, estrelas e lua.
shader_type sky;

uniform vec3 moon_dir = vec3(-0.55, 0.5, -0.67);

float sstep(float e0, float e1, float x) {
	float t = clamp((x - e0) / (e1 - e0), 0.0, 1.0);
	return t * t * (3.0 - 2.0 * t);
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float h = dir.y;

	const vec3 HORIZON = vec3(0.050, 0.040, 0.050);
	const vec3 ZENITH = vec3(0.004, 0.006, 0.014);
	vec3 col = mix(HORIZON, ZENITH, sstep(-0.05, 0.55, h));

	// brasa distante no horizonte (como se a ilha ainda ardesse)
	vec2 flat_dir = normalize(dir.xz + vec2(1e-6));
	float glow = sstep(0.25, -0.05, h) * pow(max(dot(flat_dir, vec2(0.85, 0.52)), 0.0), 6.0);
	col += vec3(0.16, 0.045, 0.012) * glow;

	// estrelas
	vec3 g = dir * 220.0;
	vec3 cell = floor(g);
	float rnd = fract(sin(dot(cell, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
	vec3 f = fract(g) - 0.5;
	float star = sstep(0.16, 0.0, length(f)) * sstep(0.985, 1.0, rnd) * sstep(0.02, 0.3, h);
	col += vec3(0.9, 0.95, 1.0) * star * 1.6;

	// lua
	float m = dot(dir, normalize(moon_dir));
	col += vec3(0.75, 0.85, 1.0) * sstep(0.9993, 0.9996, m) * 3.0;
	col += vec3(0.10, 0.13, 0.2) * pow(max(m, 0.0), 90.0);
	col += vec3(0.02, 0.03, 0.05) * pow(max(m, 0.0), 8.0);

	COLOR = col;
}
