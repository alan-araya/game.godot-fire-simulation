extends SceneTree
# Mede a convenção de energia das luzes do Godot: plano branco difuso sob uma luz
# de energia conhecida, tone mapping linear. Uso: godot --path . --script tools/light_probe.gd

func _initialize() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.look_at_from_position(Vector3(0, 5, 0.001), Vector3.ZERO)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color.WHITE
	mat.roughness = 1.0
	mat.metallic_specular = 0.0
	var plane := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(40, 40)
	plane.mesh = pm
	plane.material_override = mat
	world.add_child(plane)
	var mode := "dir"
	for a in OS.get_cmdline_user_args():
		mode = a
	if mode == "dir":
		var sun := DirectionalLight3D.new()
		sun.light_energy = 0.2
		sun.light_specular = 0.0
		world.add_child(sun)
		sun.look_at_from_position(Vector3(0, 10, 0), Vector3(0, 0, 0.0001))
	else:
		var omni := OmniLight3D.new()
		omni.light_energy = 0.8
		omni.light_specular = 0.0
		omni.omni_range = 60.0
		omni.omni_attenuation = 1.8
		omni.position = Vector3(0, 2, 0)
		world.add_child(omni)
	for i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var c := img.get_pixel(img.get_width() / 2, img.get_height() / 2)
	print("PROBE %s srgb=%.4f linear=%.4f" % [mode, c.r, c.srgb_to_linear().r])
	quit()
