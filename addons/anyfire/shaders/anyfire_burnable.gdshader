// Material of an object that burns: the original textures plus char, glowing cracks and, for
// leaves and straw, pieces that vanish. Everything comes from the burn field (a 3D texture), so
// any mesh works. AnyFireBurnable converts StandardMaterial3D to this one by itself.
shader_type spatial;
render_mode cull_back, depth_prepass_alpha;

#include "res://addons/anyfire/shaders/anyfire_burnable.gdshaderinc"
