extends SceneTree
## Gera a primeira versão das cenas do corredor (feito uma vez; depois edite no editor):
##   assets/materials/corredor/{parede,piso,teto}.tres   materiais de pedra (triplanar, coordenadas do mundo)
##   scenes/tocha.tscn      uma tocha de parede: modelo, luz, fagulhas e fuligem
##   scenes/corredor.tscn   o salão (piso, teto, paredes, pilastras, arcos), 10 tochas e a câmera livre
##
## godot --headless --path . --script tools/cenas/gerar_corredor.gd [-- --forcar]
## Sem --forcar, não sobrescreve cena que já existe (as cenas são editadas à mão no editor).

const TEX_DIR := "res://assets/textures/corredor/"
const MAT_DIR := "res://assets/materials/corredor/"
const TORCH_MODEL := "res://assets/models/tocha/tocha.glb"
const SPARK_SHADER := "res://shaders/spatial/spark.gdshader"
const TORCH_SCENE := "res://scenes/tocha.tscn"
const CORRIDOR_SCENE := "res://scenes/corredor.tscn"

## Corredor ao longo de +x: de X0 a X0 + LENGTH, paredes em z = ±WIDTH/2, teto em HEIGHT.
const X0 := -4.0
const LENGTH := 32.0
const WIDTH := 3.2
const HEIGHT := 2.75
## altura da chapa de fixação das tochas
const MOUNT_Y := 1.62
## pilastras e arcos do teto a cada BAY metros (quebram a parede lisa e dão profundidade)
const BAY := 4.0
## Tochas: [x, lado] (lado -1 = parede de z negativo, +1 = parede de z positivo). As três
## primeiras ficam juntas (a luz delas se soma na parede), as outras cada vez mais longe.
const LAYOUT: Array = [
	[1.5, -1], [3.1, -1], [2.3, 1],
	[7.2, -1], [8.6, 1],
	[12.8, -1], [15.4, 1], [18.6, -1], [22.2, 1], [25.8, -1],
]

var head_center := Vector3(0.0, 0.31, 0.23)


func _init() -> void:
	var force := OS.get_cmdline_user_args().has("--forcar")
	head_center = Corridor.measure_head()
	print("centro da ponta: ", head_center)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(MAT_DIR))
	if force or not ResourceLoader.exists(TORCH_SCENE):
		_save(_torch(), TORCH_SCENE)
	if force or not ResourceLoader.exists(CORRIDOR_SCENE):
		_save(_corridor(), CORRIDOR_SCENE)
	quit()


func _save(root: Node, path: String) -> void:
	var packed := PackedScene.new()
	var err := packed.pack(root)
	if err == OK:
		err = ResourceSaver.save(packed, path)
	print("%s: %s" % [path, "ok" if err == OK else "erro %d" % err])
	root.free()


## Dono de todos os nós criados aqui (sem descer em cena instanciada).
func _own(node: Node, owner_node: Node) -> void:
	if node != owner_node:
		node.owner = owner_node
	if node != owner_node and node.scene_file_path != "":
		return
	for child in node.get_children():
		_own(child, owner_node)


# ---- a tocha -------------------------------------------------------------------

func _torch() -> Node3D:
	var root := Node3D.new()
	root.name = "Tocha"
	root.add_to_group(&"tochas", true)
	var model := (load(TORCH_MODEL) as PackedScene).instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)
	model.name = "Modelo"
	root.add_child(model)

	var light := OmniLight3D.new()
	light.name = "Luz"
	light.light_color = Color(1.0, 0.56, 0.24)
	light.light_energy = 0.07
	light.omni_range = 9.0
	light.omni_attenuation = 1.6
	light.shadow_enabled = true
	light.shadow_bias = 0.04
	light.shadow_normal_bias = 1.2
	# a chama tem ~10 cm de largura: sombra macia (PCSS)
	light.light_size = 0.1
	light.light_specular = 0.5
	light.position = head_center + Vector3(0, 0.12, 0)
	root.add_child(light)

	root.add_child(_sparks(head_center + Vector3(0, 0.05, 0)))
	var soot := _soot()
	if soot != null:
		root.add_child(soot)
	_own(root, root)
	return root


## Mancha de fuligem na parede acima da tocha (anos de fumaça de piche). Decalque que
## projeta para dentro da parede: Y local para fora dela, Z local para baixo.
func _soot() -> Decal:
	var path := TEX_DIR + "fuligem.png"
	if not ResourceLoader.exists(path):
		return null
	var d := Decal.new()
	d.name = "Fuligem"
	d.texture_albedo = load(path)
	d.size = Vector3(0.62, 0.5, 1.15)
	d.modulate = Color(1, 1, 1, 0.9)
	d.albedo_mix = 1.0
	d.upper_fade = 0.0
	d.lower_fade = 0.0
	d.transform = Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0)), Vector3(head_center.x, head_center.y + 0.5, 0.0))
	return d


## Fagulhas: o piche estala e solta pontos de brasa que sobem com a chama, desaceleram e
## caem. Poucas por tocha (partículas do Godot, sem ler a simulação: são pequenas e rápidas).
func _sparks(at: Vector3) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "Fagulhas"
	p.amount = 14
	p.lifetime = 1.6
	p.randomness = 0.6
	p.preprocess = 2.0
	p.local_coords = false
	p.position = at
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-0.8, -0.6, -0.8), Vector3(1.6, 2.0, 1.6))
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	m.emission_sphere_radius = 0.04
	m.direction = Vector3.UP
	m.spread = 30.0
	m.initial_velocity_min = 0.4
	m.initial_velocity_max = 1.6
	# a pluma quente carrega a brasa para cima; o arrasto a freia e ela se apaga no caminho
	m.gravity = Vector3(0, 0.25, 0)
	m.damping_min = 0.6
	m.damping_max = 1.6
	m.turbulence_enabled = true
	m.turbulence_noise_strength = 0.8
	m.turbulence_noise_scale = 0.35
	m.turbulence_influence_min = 0.15
	m.turbulence_influence_max = 0.4
	m.scale_min = 0.5
	m.scale_max = 1.3
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.25, 0.7, 1.0])
	ramp.colors = PackedColorArray([Color(1.0, 0.85, 0.5, 1.0), Color(1.0, 0.55, 0.18, 1.0), Color(0.8, 0.22, 0.05, 0.8), Color(0.3, 0.05, 0.0, 0.0)])
	var ramp_tex := GradientTexture1D.new()
	ramp_tex.gradient = ramp
	m.color_ramp = ramp_tex
	p.process_material = m
	var quad := QuadMesh.new()
	quad.size = Vector2(0.005, 0.005)
	var draw := ShaderMaterial.new()
	draw.shader = load(SPARK_SHADER)
	# sem isso o salvamento grava o parâmetro como null
	draw.set_shader_parameter(&"glow", 7.0)
	quad.material = draw
	p.draw_pass_1 = quad
	return p


# ---- o corredor ------------------------------------------------------------------

func _corridor() -> Node3D:
	var root := Node3D.new()
	root.name = "Corredor"
	root.set_script(load("res://scripts/scene/corridor.gd"))

	var camera := Camera3D.new()
	camera.name = "Camera"
	camera.set_script(load("res://scripts/scene/free_camera.gd"))
	camera.fov = 62.0
	camera.near = 0.05
	camera.far = 200.0
	# da entrada, olhando o corredor: as três primeiras tochas perto, as outras somem ao fundo
	var eye := Vector3(X0 + 0.6, 1.55, 0.55)
	camera.transform = Transform3D(Basis.looking_at(Vector3(X0 + 9.0, 1.45, -0.15) - eye, Vector3.UP), eye)
	root.add_child(camera)

	var env := WorldEnvironment.new()
	env.name = "WorldEnvironment"
	root.add_child(env)
	var studio := DirectionalLight3D.new()
	studio.name = "StudioKey"
	studio.visible = false
	root.add_child(studio)
	var hud := CanvasLayer.new()
	hud.name = "HUD"
	root.add_child(hud)

	var hall := Node3D.new()
	hall.name = "Salao"
	root.add_child(hall)
	_build_hall(hall)

	var torch_root := Node3D.new()
	torch_root.name = "Tochas"
	root.add_child(torch_root)
	var torch_scene: PackedScene = load(TORCH_SCENE)
	for k in LAYOUT.size():
		var x: float = LAYOUT[k][0]
		var side: int = LAYOUT[k][1]
		var torch: Node3D = torch_scene.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)
		torch.name = "Tocha%d" % k
		# a tocha olha para o meio do corredor: na parede de z positivo ela gira 180°
		var basis := Basis.IDENTITY if side < 0 else Basis(Vector3.UP, PI)
		torch.transform = Transform3D(basis, Vector3(x, MOUNT_Y, side * WIDTH * 0.5))
		torch_root.add_child(torch)
	_own(root, root)
	return root


func _material(kind: String, tint: Color) -> Material:
	var path := MAT_DIR + kind + ".tres"
	var m := ORMMaterial3D.new()
	var albedo := TEX_DIR + kind + "_albedo.png"
	if ResourceLoader.exists(albedo):
		m.albedo_texture = load(albedo)
		var normal := TEX_DIR + kind + "_normal.png"
		if ResourceLoader.exists(normal):
			m.normal_enabled = true
			m.normal_texture = load(normal)
			m.normal_scale = 1.3
		var orm := TEX_DIR + kind + "_orm.png"
		if ResourceLoader.exists(orm):
			m.orm_texture = load(orm)
	else:
		m.albedo_color = tint
		m.roughness = 0.92
	# coordenadas do mundo: um ladrilho de textura cobre 2 m
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE * 0.5
	m.uv1_triplanar_sharpness = 4.0
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	ResourceSaver.save(m, path)
	return load(path)


func _box(parent: Node3D, node_name: String, center: Vector3, size: Vector3, material: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = material
	mi.position = center
	parent.add_child(mi)


func _build_hall(hall: Node3D) -> void:
	var wall := _material("parede", Color(0.36, 0.33, 0.30))
	var floor_m := _material("piso", Color(0.30, 0.28, 0.26))
	var ceiling := _material("teto", Color(0.22, 0.21, 0.20))
	var t := 0.4
	var mid_x := X0 + LENGTH * 0.5
	_box(hall, "Piso", Vector3(mid_x, -t * 0.5, 0), Vector3(LENGTH + 2 * t, t, WIDTH + 2 * t), floor_m)
	_box(hall, "Teto", Vector3(mid_x, HEIGHT + t * 0.5, 0), Vector3(LENGTH + 2 * t, t, WIDTH + 2 * t), ceiling)
	_box(hall, "ParedeA", Vector3(mid_x, HEIGHT * 0.5, -WIDTH * 0.5 - t * 0.5), Vector3(LENGTH + 2 * t, HEIGHT, t), wall)
	_box(hall, "ParedeB", Vector3(mid_x, HEIGHT * 0.5, WIDTH * 0.5 + t * 0.5), Vector3(LENGTH + 2 * t, HEIGHT, t), wall)
	_box(hall, "Fundo", Vector3(X0 + LENGTH + t * 0.5, HEIGHT * 0.5, 0), Vector3(t, HEIGHT, WIDTH), wall)
	_box(hall, "Entrada", Vector3(X0 - t * 0.5, HEIGHT * 0.5, 0), Vector3(t, HEIGHT, WIDTH), wall)
	# pilastras nas duas paredes e um arco de pedra no teto a cada BAY metros
	var x := X0 + BAY
	var i := 0
	while x < X0 + LENGTH - 0.5:
		for side in [-1, 1]:
			_box(hall, "Pilastra%d%s" % [i, "A" if side < 0 else "B"], Vector3(x, HEIGHT * 0.5, side * (WIDTH * 0.5 - 0.09)), Vector3(0.55, HEIGHT, 0.18), wall)
		_box(hall, "Arco%d" % i, Vector3(x, HEIGHT - 0.14, 0), Vector3(0.55, 0.28, WIDTH), wall)
		x += BAY
		i += 1
