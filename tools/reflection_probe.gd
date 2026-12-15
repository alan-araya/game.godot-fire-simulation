extends SceneTree
## Sonda: um ReflectionProbe funciona com o aço polido? Uma sala com uma luz pontual, uma esfera
## de aço e uma sonda; grava duas imagens (com e sem sonda) e a média do brilho da esfera.
## godot --path . --script tools/reflection_probe.gd -- <pasta de saída> [escuro] [sem-ambiente] [cena]
## "cena" põe o prefab do escudo de aço no lugar da esfera (foi assim que apareceu o blend_distance:
## a sonda funde o reflexo perto das faces da caixa e o escudo, encostado na parede, ficava sem reflexo).

var _frame := 0
var _probe: ReflectionProbe
var _out := "user://"
var _shots := []


func _init() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() > 0:
		_out = a[0]
	# "escuro": luz fraca como a das tochas (0,07) e exposição automática, como no corredor
	var dim := a.has("escuro")
	var root := Node3D.new()
	get_root().add_child(root)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0)
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.0, 0.0, 0.0) if a.has("sem-ambiente") else Color(0.02, 0.02, 0.02)
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)
	# sala: caixa vista de dentro
	var room := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(6, 3, 4)
	box.flip_faces = true
	room.mesh = box
	room.position = Vector3(0, 1.5, 0)
	var wall := StandardMaterial3D.new()
	wall.albedo_color = Color(0.7, 0.5, 0.35)
	room.material_override = wall
	root.add_child(room)
	var light := OmniLight3D.new()
	light.position = Vector3(1.5, 2.0, -1.2)
	light.light_energy = 0.07 if dim else 2.0
	light.omni_range = 8.0
	light.shadow_enabled = true
	root.add_child(light)
	var ball := MeshInstance3D.new()
	ball.mesh = SphereMesh.new()
	ball.position = Vector3(0, 1.2, 0.5)
	ball.material_override = load("res://assets/materials/aco_polido.tres")
	ball.layers = 2
	root.add_child(ball)
	_probe = ReflectionProbe.new()
	_probe.size = Vector3(6, 3, 4)
	_probe.position = Vector3(0, 1.5, 0)
	_probe.box_projection = true
	_probe.interior = true
	_probe.cull_mask = 0xFFFFF & ~2
	_probe.reflection_mask = 2
	root.add_child(_probe)
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.look_at_from_position(Vector3(0, 1.4, 1.9), ball.position)
	# "cena": o prefab do escudo (com a sonda dele) na parede do fundo, no lugar da esfera
	if a.has("cena"):
		ball.visible = false
		_probe.free()
		var shield: Node3D = (load("res://scenes/escudo_aco.tscn") as PackedScene).instantiate()
		shield.position = Vector3(0, 1.45, -2.0)
		root.add_child(shield)
		_probe = shield.get_node("Sonda")
		if a.has("sem-offset"):
			_probe.origin_offset = Vector3.ZERO
		if a.has("sem-dist"):
			_probe.max_distance = 0.0
		if a.has("amb"):
			_probe.ambient_mode = ReflectionProbe.AMBIENT_ENVIRONMENT
		cam.look_at_from_position(Vector3(0.6, 1.3, 0.2), Vector3(0, 1.45, -1.9))
	cam.current = true
	if dim:
		var attr := CameraAttributesPractical.new()
		attr.auto_exposure_enabled = true
		attr.auto_exposure_scale = 0.4
		attr.auto_exposure_max_sensitivity = 12800.0
		cam.attributes = attr


func _process(_d: float) -> bool:
	_frame += 1
	if _frame == 30 or _frame == 60:
		var img := get_root().get_texture().get_image()
		var name := "probe_on.png" if _frame == 30 else "probe_off.png"
		img.save_png(_out.path_join(name))
		var cx := img.get_width() / 2
		var cy := img.get_height() / 2
		var sum := 0.0
		for y in range(cy - 40, cy + 40):
			for x in range(cx - 40, cx + 40):
				sum += img.get_pixel(x, y).get_luminance()
		print("%s: brilho médio da esfera %.3f" % [name, sum / 6400.0])
		_probe.visible = false
	if _frame > 62:
		quit()
	return false
