// Deformação do corpo que queima, para o shader de vértice. A mesma conta está em
// shaders/compute/inc/body_common.glslinc (displaced): mudou uma, mude a outra.
// Quem inclui declara: uniform vec3 base_point; uniform int deform; uniform float erode;
//   0 escorre: o material derretido desce para a base e a parte meio derretida cede
//   1 erode: a superfície recua para dentro ao longo da normal original
//   2 cede: o metal derretido desce na vertical e se espalha um pouco no chão
vec3 displaced(vec3 b, vec3 bn, float m) {
	float s = m * m * (3.0 - 2.0 * m);
	if (deform == 1) {
		return b - bn * (erode * s);
	}
	if (deform == 2) {
		float y = max(0.015, b.y - (b.y - 0.015) * s);
		vec2 spread = (b.xz - base_point.xz) * (1.0 + s * 0.35);
		return vec3(base_point.x + spread.x, y, base_point.z + spread.y);
	}
	float k = 1.0 - s * 0.985;
	float sag = m * (1.0 - m) * 0.9;
	return vec3(
		base_point.x + (b.x - base_point.x) * (k + sag * 0.12),
		max(0.015, base_point.y + (b.y - base_point.y) * k * (1.0 - sag * 0.55)),
		base_point.z + (b.z - base_point.z) * (k + sag * 0.12));
}
