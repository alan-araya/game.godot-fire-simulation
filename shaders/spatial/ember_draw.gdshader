// Desenho das brasas: quadrado voltado para a câmera, aditivo, com a cor de corpo
// negro da temperatura (esfria conforme a vida acaba).
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

#include "res://shaders/inc/surface.gdshaderinc"
#include "res://shaders/inc/fire_gi.gdshaderinc"

varying float v_life;

void vertex() {
	// INSTANCE_CUSTOM = CUSTOM do shader de partícula: vida restante, vida total, tamanho
	float life_frac = clamp(INSTANCE_CUSTOM.x / max(INSTANCE_CUSTOM.y, 0.001), 0.0, 1.0);
	float size_rnd = INSTANCE_CUSTOM.z;
	float size = (size_rnd * size_rnd * 0.034 + 0.011) * smoothstep(0.0, 0.25, life_frac);
	v_life = life_frac;

	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * size, INV_VIEW_MATRIX[1] * size, INV_VIEW_MATRIX[2] * size, MODEL_MATRIX[3]);
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	float core = sstep(0.5, 0.0, length(UV - 0.5));
	float temp = v_life * 0.75 + 0.55;
	ALBEDO = fire_lut_color(temp) * 4.0 * core * core;
	ALPHA = core;
}
