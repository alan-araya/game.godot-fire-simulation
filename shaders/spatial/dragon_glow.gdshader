// Olhos e garganta do dragão: sem iluminação, acendem com o sopro.
//   MODE 0 = olho: íris âmbar com pupila em fenda
//   MODE 1 = garganta em brasa
shader_type spatial;
render_mode unshaded, shadows_disabled;

#include "res://shaders/inc/surface.gdshaderinc"
#include "res://shaders/inc/fire_gi.gdshaderinc"

uniform int mode = 0;

varying vec3 v_local;

void vertex() {
	v_local = VERTEX;
}

void fragment() {
	if (mode == 0) {
		vec3 p = normalize(v_local);
		float front = sstep(0.15, 0.7, p.z);
		float slit = sstep(0.05, 0.17, abs(p.x));
		vec3 iris = mix(vec3(1.9, 0.5, 0.04), vec3(2.6, 1.5, 0.25), sstep(0.6, 0.1, length(p.xy)));
		ALBEDO = mix(vec3(0.02, 0.008, 0.006), iris * slit, front) * (fire_breath * 1.2 + 1.0);
	} else {
		ALBEDO = mix(vec3(0.05, 0.008, 0.006), vec3(7.0, 2.4, 0.4), fire_breath);
	}
}
