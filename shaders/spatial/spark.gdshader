// Fagulha das tochas: ponto de brasa redondo, aditivo, virado para a câmera.
// A cor (e o apagar) vem da rampa de cor da partícula (COLOR).
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float glow = 7.0;

void vertex() {
	// billboard de partícula: mantém a escala da partícula e olha para a câmera
	mat4 m = mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	m = m * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0), vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0), vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_MATRIX = VIEW_MATRIX * m;
}

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	float a = (1.0 - smoothstep(0.2, 1.0, r)) * COLOR.a;
	ALBEDO = COLOR.rgb * glow * a;
}
