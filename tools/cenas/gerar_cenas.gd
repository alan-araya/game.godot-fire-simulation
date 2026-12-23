extends RefCounted
## As cenas de exemplo do AnyFire e o menu. Chamado por gerar_anyfire.gd (`g` são as ajudas dele).

const PRE := "res://addons/anyfire/prefabs/"
const PROPS := "res://addons/anyfire/props/"
const MOD := "res://assets/models/anyfire/"
const TEX := "res://assets/textures/anyfire/"
const CENAS := "res://scenes/anyfire/"
const OAK := "oak_tree/oak_tree.glb"
const DEAD := "dead_tree/dead_tree.glb"
const PILLAR := "ruin_pillar/ruin_pillar.glb"
const ROCKS := "rocks/rocks.glb"

var g: Object


func run(helper: Object) -> void:
	g = helper
	_tocha()
	_fogueira()
	_bola()
	_explosao()
	_objetos()
	_casa()
	_lanca()
	_galeria()
	_cem()
	_menu()


# ---- peças comuns -----------------------------------------------------------------------------

func _demo(id: String, script: String, title: String, text: String, ambient: String) -> FireDemo:
	var r := (load("res://scripts/demos/" + script + ".gd") as GDScript).new() as FireDemo
	r.name = id.to_pascal_case()
	r.id = id
	r.title = title
	r.text = text
	var w := WorldEnvironment.new()
	w.environment = load(CENAS + "ambientes/" + ambient + ".tres")
	g.add(r, w, "WorldEnvironment")
	return r


func _camera(r: Node, from: Vector3, to: Vector3, limits := Vector2(1.0, 30.0), right_button := false, free := false) -> void:
	var c := Camera3D.new()
	c.set_script(load("res://scripts/scene/free_camera.gd" if free else "res://scripts/scene/orbit_camera.gd"))
	c.fov = 55.0
	c.near = 0.03
	c.far = 400.0
	g.add(r, c, "Camera")
	c.transform = Transform3D(Basis.looking_at(to - from, Vector3.UP), from)
	if not free:
		c.set("target", to)
		c.set("min_distance", limits.x)
		c.set("max_distance", limits.y)
		if right_button:
			c.set("orbit_button", MOUSE_BUTTON_RIGHT)
	c.current = true


func _sun(r: Node, node_name: String, basis: Basis, color: Color, energy: float, reach := 60.0) -> void:
	var l := DirectionalLight3D.new()
	l.light_color = color
	l.light_energy = energy
	l.shadow_enabled = true
	l.directional_shadow_max_distance = reach
	l.shadow_blur = 1.2
	g.add(r, l, node_name)
	l.transform = Transform3D(basis, Vector3(0, 8, 0))


func _moon(r: Node) -> void:
	# a mesma direção da lua do céu (night_sky.gdshader)
	_sun(r, "Lua", Basis.looking_at(-Vector3(-0.55, 0.5, -0.67), Vector3.UP), Color("9db4ff"), 0.34)


## Luz fraca, sem sombra, do lado da câmera: sem ela o que está contra a lua fica preto.
func _fill(r: Node, energy: float) -> void:
	_sun(r, "Preenchimento", Basis.from_euler(Vector3(deg_to_rad(-32), deg_to_rad(24), 0)), Color("a9b8e6"), energy)
	(r.get_node("Preenchimento") as DirectionalLight3D).shadow_enabled = false


func _ground_mat(tex: String, meters: float, suffix := "", tint := Color.WHITE) -> ORMMaterial3D:
	var path := CENAS + "ambientes/chao_" + tex + suffix + ".tres"
	if ResourceLoader.exists(path):
		return load(path)
	var m := ORMMaterial3D.new()
	m.albedo_texture = load(TEX + tex + "_albedo.png")
	m.orm_texture = load(TEX + tex + "_orm.png")
	m.normal_enabled = true
	m.normal_texture = load(TEX + tex + "_normal.png")
	# a luz do fogo vem rasante: com o relevo inteiro o chão vira areia grossa
	m.normal_scale = 0.45
	m.albedo_color = tint
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE / meters
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	ResourceSaver.save(m, path)
	return load(path)


func _floor(r: Node, mat: Material, size := 700.0) -> void:
	var m := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * size
	# num quadro só, o Compatibility não faz a sombra das luzes pontuais
	plane.subdivide_width = 7
	plane.subdivide_depth = 7
	m.mesh = plane
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	g.add(r, m, "Chao")
	g.solid(r, WorldBoundaryShape3D.new(), Vector3.ZERO, "ChaoSolido")


func _block(r: Node, node_name: String, size: Vector3, mat: Material, pos: Vector3, yaw := 0.0, is_solid := true) -> void:
	var w := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	w.mesh = bm
	w.material_override = mat
	g.add(r, w, node_name, pos, Vector3(0, yaw, 0))
	if is_solid:
		g.solid(r, g.box(size), pos, node_name + "Solido", Vector3(0, yaw, 0))


func _grass(r: Node, count: int, radius: float, clear_: float, tint := Color.WHITE) -> void:
	var m := MultiMeshInstance3D.new()
	m.set_script(load("res://scripts/demos/espalhar.gd"))
	m.set("source", load(MOD + "grass/grass_tuft.glb"))
	m.set("count", count)
	m.set("radius", radius)
	m.set("clear_radius", clear_)
	m.set("tint", tint)
	g.add(r, m, "Capim")


## [modelo, posição, giro, escala]
func _backdrop(r: Node, list: Array) -> void:
	var f := Node3D.new()
	g.add(r, f, "Fundo")
	for i in list.size():
		var a: Array = list[i]
		g.inst(f, MOD + a[0], "Fundo%d" % i, a[1], Vector3(0, a[2], 0), a[3])


func _obj(parent: Node, file: String, node_name: String, pos: Vector3, yaw := 0.0) -> Node3D:
	return g.inst(parent, CENAS + "objetos/" + file + ".tscn", node_name, pos, Vector3(0, yaw, 0))


func _group(r: Node, node_name: String, pos := Vector3.ZERO) -> Node3D:
	var n := Node3D.new()
	g.add(r, n, node_name, pos)
	return n


func _wind(r: Node, strength: float, gusts: float, yaw: float) -> void:
	var v := AnyFireWind.new()
	v.strength = strength
	v.gusts = gusts
	v.visible = false
	g.add(r, v, "Vento", Vector3(0, 1, 0), Vector3(0, yaw, 0))


func _stone() -> Material:
	return load("res://assets/materials/corredor/parede.tres")


# ---- cenas ------------------------------------------------------------------------------------

func _tocha() -> void:
	var p := CENAS + "tocha.tscn"
	if not g.want(p, "cenas"):
		return
	var r := _demo("tocha", "tocha", "Hand torch", "The same torch, simulated twice: a 3D volume and a 2D fluid on a card that faces the camera. Both have inertia, so the flame trails behind.", "estudio")
	_camera(r, Vector3(0.0, 1.62, 2.75), Vector3(0, 1.6, 0), Vector2(0.7, 6.0))
	(r.get_node("Camera") as Camera3D).h_offset = -0.22      # abre espaço para o texto à esquerda
	_floor(r, _ground_mat("dirt", 3.0), 40.0)
	_fill(r, 0.1)
	_block(r, "Parede", Vector3(12, 5, 0.4), _stone(), Vector3(0, 2.5, -2.4), 0.0, false)
	for i in 2:
		var h := _group(r, ["Mao3D", "Mao2D"][i], Vector3(-0.5 + i, 1.2, 0))
		g.inst(h, PRE + "hand_torch.tscn", "Tocha")
	g.save(r, p)


func _fogueira() -> void:
	var p := CENAS + "fogueira.tscn"
	if not g.want(p, "cenas"):
		return
	var r := _demo("fogueira", "fogueira", "Campfire", "The fire lights its own smoke and the embers ride the hot air.", "noite")
	_camera(r, Vector3(2.4, 1.35, 3.6), Vector3(0, 0.75, 0), Vector2(1.0, 14.0))
	_moon(r)
	_floor(r, _ground_mat("meadow", 4.0))
	_grass(r, 2600, 11.0, 1.15, Color(0.8, 0.85, 0.75))
	g.inst(r, PRE + "campfire.tscn", "Fogueira")
	g.inst(r, MOD + ROCKS, "Pedras", Vector3(-2.6, 0, -1.7), Vector3(0, 40, 0), 0.8)
	_obj(r, "lenha", "Lenha", Vector3(2.6, 0, -1.9), 20.0)
	_backdrop(r, [[OAK, Vector3(-6.5, 0, -6), 20.0, 1.25], [OAK, Vector3(5.2, 0, -7.5), 140.0, 1.4], [DEAD, Vector3(-1.0, 0, -8.5), 60.0, 1.3],
		[OAK, Vector3(9.5, 0, -1.5), 220.0, 1.2], [OAK, Vector3(-9.5, 0, 1.0), 300.0, 1.35], [DEAD, Vector3(8, 0, 6.5), 10.0, 1.1],
		[OAK, Vector3(-7.0, 0, 8.0), 75.0, 1.2], [OAK, Vector3(1.5, 0, 11.0), 190.0, 1.3]])
	_wind(r, 1.3, 0.7, -110.0)
	g.save(r, p)


func _bola() -> void:
	var p := CENAS + "bola_de_fogo.tscn"
	if not g.want(p, "cenas"):
		return
	var r := _demo("bola", "bola_de_fogo", "Fireball", "The ball is a simulated volume that flies with its trail. Where it lands it explodes, pushes the crates and lights whatever burns.", "noite")
	_camera(r, Vector3(0.0, 2.1, 6.4), Vector3(0, 1.15, -1.5), Vector2(3.0, 14.0), true)
	_moon(r)
	_floor(r, _ground_mat("dirt", 3.0))
	_group(r, "Mao", Vector3(-1.5, 1.3, 4.6))
	var t := _group(r, "Alvos")
	_obj(t, "alvo", "Alvo1", Vector3(-2.6, 0, -3.2), 15.0)
	_obj(t, "alvo", "Alvo2", Vector3(2.9, 0, -4.2), -20.0)
	_obj(t, "feno", "Feno", Vector3(5.2, 0, -1.6))
	var pile := [Vector3(-0.55, 0, 0), Vector3(0, 0, 0), Vector3(0.55, 0, 0), Vector3(-0.28, 0.505, 0), Vector3(0.28, 0.505, 0), Vector3(0, 1.01, 0)]
	for i in pile.size():
		_obj(t, "caixote_solto", "Caixote%d" % i, pile[i] + Vector3(0, 0, -2.6), [4.0, -6.0, 9.0, -3.0, 7.0, 12.0][i])
	g.inst(r, MOD + PILLAR, "Coluna1", Vector3(-5.2, 0, -4.6), Vector3(0, 30, 0), 1.3)
	g.inst(r, MOD + PILLAR, "Coluna2", Vector3(0.3, 0, -7.2), Vector3(0, 200, 0), 1.5)
	g.solid(r, g.cyl(0.4, 2.8), Vector3(-5.2, 1.4, -4.6), "Coluna1Solida")
	g.solid(r, g.cyl(0.45, 3.2), Vector3(0.3, 1.6, -7.2), "Coluna2Solida")
	g.solid(r, g.box(Vector3(0.9, 1.75, 0.45)), Vector3(-2.6, 0.9, -3.2), "Alvo1Solido", Vector3(0, 15, 0))
	g.solid(r, g.box(Vector3(0.9, 1.75, 0.45)), Vector3(2.9, 0.9, -4.2), "Alvo2Solido", Vector3(0, -20, 0))
	g.solid(r, g.cyl(0.95, 1.6), Vector3(5.2, 0.8, -1.6), "FenoSolido")
	g.inst(r, PRE + "brazier.tscn", "Braseiro1", Vector3(-4.2, 0, -0.6))
	g.inst(r, PRE + "brazier.tscn", "Braseiro2", Vector3(3.9, 0, 1.2))
	_backdrop(r, [[DEAD, Vector3(-8, 0, -9), 20.0, 1.4], [DEAD, Vector3(7.5, 0, -10), 160.0, 1.5], [ROCKS, Vector3(4.4, 0, -7.4), 70.0, 1.4]])
	g.save(r, p)


func _explosao() -> void:
	var p := CENAS + "explosao.tscn"
	if not g.want(p, "cenas"):
		return
	var r := _demo("explosao", "explosao", "Explosion", "Fuel barrels on a test range. One sets off the next; the smoke catches the sun and shades itself.", "dia")
	_camera(r, Vector3(-6.5, 2.4, 12.5), Vector3(0, 2.2, -0.5), Vector2(4.0, 40.0), true)
	_sun(r, "Sol", Basis.from_euler(Vector3(deg_to_rad(-36), deg_to_rad(-48), 0)), Color(1.0, 0.95, 0.86), 1.5, 80.0)
	var concrete := _ground_mat("concrete", 4.0, "_dia", Color(0.5, 0.5, 0.5))
	_floor(r, concrete)
	var b := _group(r, "Barris")
	var spots := [Vector3(0, 0, 0), Vector3(0.75, 0, 0.35), Vector3(3.9, 0, -2.6), Vector3(4.6, 0, -2.0), Vector3(-3.8, 0, -4.2), Vector3(-1.0, 0, -8.5), Vector3(-0.3, 0, -9.0), Vector3(8.5, 0, -7.0)]
	for i in spots.size():
		g.inst(b, PRE + "explosive_barrel.tscn", "Barril%d" % i, spots[i], Vector3(0, i * 57.0, 0))
	var t := _group(r, "Alvos")
	var crates := [Vector3(1.9, 0, -0.9), Vector3(2.4, 0, -0.9), Vector3(2.15, 0.505, -0.9), Vector3(-2.2, 0, -2.4), Vector3(-2.7, 0, -2.7)]
	for i in crates.size():
		_obj(t, "caixote_solto", "Caixote%d" % i, crates[i], i * 13.0)
	_block(r, "Barreira0", Vector3(3.0, 1.1, 0.45), concrete, Vector3(-7, 0.55, -7), 25.0)
	_block(r, "Barreira1", Vector3(3.0, 1.1, 0.45), concrete, Vector3(5.5, 0.55, -11), -8.0)
	_block(r, "Barreira2", Vector3(3.0, 1.1, 0.45), concrete, Vector3(11, 0.55, -4), 70.0)
	g.save(r, p)


func _objetos() -> void:
	var p := CENAS + "objetos.tscn"
	if not g.want(p, "cenas"):
		return
	var r := _demo("objetos", "objetos", "Burning objects", "Ordinary models with an AnyFireBurnable node inside. The fire spreads over the surface, climbs, chars wood and eats leaves and straw.", "entardecer")
	_camera(r, Vector3(-2.5, 2.6, 10.5), Vector3(0.2, 1.7, 0), Vector2(2.0, 26.0), true)
	# baixo e vindo da esquerda da câmera: os objetos têm de aparecer antes de pegar fogo
	_sun(r, "Sol", Basis.from_euler(Vector3(deg_to_rad(-17), deg_to_rad(-62), 0)), Color(1.0, 0.66, 0.42), 1.0)
	_floor(r, _ground_mat("meadow", 4.0))
	_grass(r, 3600, 14.0, 0.0)
	var o := _group(r, "Objetos")
	_obj(o, "arvore", "Arvore", Vector3(-4.6, 0, -2.6), 30.0)
	_obj(o, "feno", "Feno", Vector3(-1.3, 0, -0.6))
	_obj(o, "carroca", "Carroca", Vector3(2.0, 0, -1.8), -28.0)
	_obj(o, "lenha", "Lenha", Vector3(4.6, 0, 0.4), -50.0)
	_obj(o, "caixote", "Caixote", Vector3(1.4, 0, 1.6), 18.0)
	_obj(o, "arvore_seca", "ArvoreSeca", Vector3(6.4, 0, -4.4), 80.0)
	for i in 3:
		_obj(o, "cerca", "Cerca%d" % i, Vector3(-3.2 + i * 2.0, 0, -5.6 + [0.0, 0.1, -0.1][i]), [2.0, -3.0, 4.0][i])
	_backdrop(r, [[OAK, Vector3(-12, 0, -12), 0.0, 1.5], [OAK, Vector3(-3, 0, -17), 90.0, 1.7], [OAK, Vector3(9, 0, -15), 200.0, 1.6], [OAK, Vector3(16, 0, -8), 280.0, 1.4], [ROCKS, Vector3(8.6, 0, 2.6), 30.0, 0.9]])
	g.save(r, p)


func _casa() -> void:
	var p := CENAS + "casa.tscn"
	if not g.want(p, "cenas"):
		return
	var r := _demo("casa", "objetos", "The house", "Start the fire wherever you like, or press Space to light the door. The thatched roof burns the most; stone and plaster stay.", "noite")
	_camera(r, Vector3(-6.5, 2.4, 11.5), Vector3(0, 2.6, 0), Vector2(4.0, 30.0), true)
	_moon(r)
	_fill(r, 0.22)
	_floor(r, _ground_mat("meadow", 4.0))
	_grass(r, 4200, 15.0, 0.0, Color(0.8, 0.85, 0.75))
	var o := _group(r, "Objetos")
	_obj(o, "casa", "Casa", Vector3.ZERO)
	_obj(o, "lenha", "Lenha", Vector3(1.6, 0, 3.1), 6.0)
	_obj(o, "carroca", "Carroca", Vector3(5.4, 0, 2.6), 35.0)
	var posts := [Vector3(-6.2, 0, 4.4), Vector3(-4.2, 0, 5.0), Vector3(4.0, 0, 5.6), Vector3(6.0, 0, 5.4)]
	for i in 4:
		_obj(o, "cerca", "Cerca%d" % i, posts[i], [-18.0, -14.0, 4.0, -6.0][i])
	_obj(o, "arvore", "Arvore", Vector3(-6.6, 0, -3.4), 120.0)
	r.set("sparks", [Vector3(-0.8, 0.9, 2.2)] as Array[Vector3])
	r.set("space_hint", "light the door")
	r.set("ignite_radius", 0.5)
	r.set("water_radius", 1.6)
	_backdrop(r, [[OAK, Vector3(8.5, 0, -8), 0.0, 1.6], [OAK, Vector3(-3, 0, -13), 90.0, 1.7], [OAK, Vector3(-14, 0, -7), 200.0, 1.5], [DEAD, Vector3(12, 0, -1), 280.0, 1.4]])
	g.save(r, p)


## Sólido para o fluido, um pouco menor que o modelo: o gás ainda encosta na pele dele.
func _fluid_solid(parent: Node, node_name: String, shape: AnyFireCollider.Shape, size: Vector3, pos: Vector3, yaw := 0.0) -> void:
	var c := AnyFireCollider.new()
	c.shape = shape
	c.size = size
	c.radius = size.x * 0.5
	g.add(parent, c, node_name, pos, Vector3(0, yaw, 0))


func _lanca() -> void:
	var p := CENAS + "lanca_chamas.tscn"
	if not g.want(p, "cenas"):
		return
	var r := _demo("lanca", "lanca_chamas", "Flamethrower", "The stream is a real fluid: it hits things, spreads sideways and ignites what it touches.", "noite")
	_camera(r, Vector3(1.1, 1.95, 4.75), Vector3(0.35, 1.05, -1.6), Vector2(2.0, 16.0), true)
	_moon(r)
	_fill(r, 0.2)
	_floor(r, _ground_mat("dirt", 3.0, "_escuro", Color(0.55, 0.53, 0.52)))
	var h := _group(r, "Lanca", Vector3(0, 1.25, 2.6))
	g.inst(h, PRE + "flamethrower.tscn", "Flamethrower", Vector3(0, -0.08, 0))
	var box_ := AnyFireCollider.Shape.BOX
	var caps := AnyFireCollider.Shape.CAPSULE
	var o := _group(r, "Objetos")
	_obj(o, "alvo", "Alvo", Vector3(-2.5, 0, -1.9), 14.0)
	_fluid_solid(o, "AlvoFogo", caps, Vector3(0.36, 1.5, 0.36), Vector3(-2.5, 0.95, -1.9))
	_obj(o, "feno", "Feno", Vector3(-0.9, 0, -4.3), 30.0)
	_fluid_solid(o, "FenoFogo", caps, Vector3(1.0, 1.2, 1.0), Vector3(-0.9, 0.55, -4.3))
	_obj(o, "caixote", "Caixote", Vector3(2.5, 0, -2.4), 20.0)
	_fluid_solid(o, "CaixoteFogo", box_, Vector3(0.68, 0.7, 0.68), Vector3(2.5, 0.4, -2.4), 20.0)
	_obj(o, "caixote_pequeno", "CaixotePequeno", Vector3(2.55, 0.81, -2.4), 45.0)
	_obj(o, "carroca", "Carroca", Vector3(4.3, 0, -1.7), 250.0)
	var sweep: Array[NodePath] = [^"Objetos/Alvo", ^"Objetos/Feno", ^"Objetos/Caixote", ^"Objetos/Carroca"]
	r.set("sweep", sweep)
	g.inst(r, MOD + PILLAR, "Coluna", Vector3(0.75, 0, -2.2), Vector3(0, 30, 0), 1.1)
	g.solid(r, g.cyl(0.38, 2.4), Vector3(0.75, 1.2, -2.2), "ColunaSolida")
	_fluid_solid(r, "ColunaFogo", caps, Vector3(0.72, 2.7, 0.72), Vector3(0.75, 1.15, -2.2))
	var size := Vector3(9.0, 2.2, 0.4)
	_block(r, "Mureta", size, _stone(), Vector3(0, 1.1, -6.4))
	_fluid_solid(r, "MuretaFogo", box_, size, Vector3(0, 1.1, -6.4))
	g.save(r, p)


## nó, prefab, título, texto, altura do olhar, distância, altura e raio do pedestal, espaço
## antes dele, inclinação da câmera, de que lado ela olha (negativo: da esquerda), contraluz
const ITEMS := [
	["Tocha", "hand_torch", "Torch", "torch.tres · 3D up close, a 2D card from afar", 1.35, 1.9, 0.62, 0.26, 0.0, 0.16, 0.35, 0.17],
	["Vela", "candles", "Candles", "candle.tres · laminar flames 3 cm tall; the wax glows from inside", 1.1, 0.62, 0.95, 0.24, 4.0, 0.16, 0.35, 0.17],
	["Braseiro", "brazier", "Brazier", "brazier.tres · coals that cool down slowly", 1.15, 2.7, 0.0, 0.0, 4.0, 0.16, 0.35, 0.17],
	["Fogueira", "campfire", "Campfire", "campfire.tres · ground, embers and smoke", 0.65, 3.3, 0.0, 0.0, 5.0, 0.16, 0.35, 0.17],
	["Tambor", "fire_barrel", "Burning drum", "barrel_fire.tres · thick black oil smoke", 1.35, 3.4, 0.0, 0.0, 5.5, 0.16, 0.35, 0.3],
	["Arcano", "crystal_brazier", "Arcane fire", "arcane.tres · any colour you like (TINTED palette)", 1.25, 2.6, 0.0, 0.0, 5.0, 0.16, 0.35, 0.17],
	["Fogareiro", "gas_burner", "Gas burner", "gas_burner.tres · 28 holes, each with a flame of its own", 1.02, 0.46, 0.95, 0.24, 4.0, 0.42, 0.35, 0.17],
	["FogoRasteiro", "ground_fire", "Ground fire", "ground_fire.tres · a line of fire on the ground", 0.55, 4.2, 0.0, 0.0, 6.0, 0.16, 0.35, 0.17],
	["LancaChamas", "flamethrower", "Flamethrower", "flamethrower.tres · burning fuel that flies, falls and turns with the node", 1.2, 7.6, 0.0, 0.0, 14.0, 0.14, -0.4, 0.17],
	["Foguete", "rocket_nozzle", "Rocket engine", "rocket.tres · colours from a gradient", 1.15, 5.6, 0.0, 0.0, 18.0, 0.14, -0.4, 0.17],
	["Fumaca", "smoke_column", "Smoke column", "smoke_column.tres · only smoke, no fire", 2.3, 6.6, 0.0, 0.0, 18.0, 0.1, 0.35, 1.5],
]


## Pedestal de concreto escuro: base, fuste e tampo com a quina boleada.
func _pedestal(n: Node, high: float, radius: float) -> void:
	var mat := _ground_mat("concrete", 0.9, "_pedestal", Color(0.2, 0.2, 0.215))
	mat.normal_scale = 0.3
	ResourceSaver.save(mat, CENAS + "ambientes/chao_concrete_pedestal.tres")
	var profile := [[radius * 1.16, 0.0, 0.05], [radius * 0.92, 0.05, high - 0.085], [radius * 1.04, high - 0.035, 0.035]]
	for i in profile.size():
		var a: Array = profile[i]
		var m := MeshInstance3D.new()
		var c := CylinderMesh.new()
		c.bottom_radius = a[0]
		c.top_radius = a[0]
		c.height = a[2]
		c.radial_segments = 64
		c.rings = 1
		m.mesh = c
		m.material_override = mat
		g.add(n, m, ["Base", "Fuste", "Tampo"][i], Vector3(0, a[1] + a[2] * 0.5, 0))


func _galeria() -> void:
	var p := CENAS + "galeria.tscn"
	if not g.want(p, "cenas"):
		return
	var r := _demo("galeria", "galeria", "Gallery", "The prefabs in addons/anyfire/prefabs, ready to drag into your project.", "estudio")
	_camera(r, Vector3(0.5, 1.5, 3.0), Vector3(0, 1.2, 0), Vector2(0.18, 9.0))
	_floor(r, _ground_mat("concrete", 4.0, "_escuro", Color(0.6, 0.6, 0.62)), 500.0)
	# a fumaça só recebe luz direcional: um fio dela, vindo de trás, desenha o volume
	_sun(r, "Contraluz", Basis.from_euler(Vector3(deg_to_rad(-40), deg_to_rad(150), 0)), Color(0.72, 0.8, 1.0), 0.17)
	var it := _group(r, "Itens")
	var x := 0.0
	for a: Array in ITEMS:
		x += a[8]
		var n := _group(it, a[0], Vector3(x, 0, 0))
		n.set_meta("titulo", a[2])
		n.set_meta("texto", a[3])
		n.set_meta("foco", a[4])
		n.set_meta("dist", a[5])
		n.set_meta("altura", a[9])
		n.set_meta("lado", a[10])
		n.set_meta("contraluz", a[11])
		var high: float = a[6]
		var at := Vector3(0, high, 0)
		var rot := Vector3.ZERO
		match a[0]:
			"Tocha":
				at.y += 0.16
			"LancaChamas":
				at = Vector3(-4.4, 1.3, 0)
				rot = Vector3(0, -90, 0)
			"Foguete":
				at = Vector3(-3.0, 0, 0)
		g.inst(n, PRE + a[1] + ".tscn", "Prefab", at, rot)
		if high > 0.0:
			_pedestal(n, high, a[7])
		# luz de vitrine: de cima, de lado, morna; só a do item em foco fica acesa (galeria.gd)
		var spot := SpotLight3D.new()
		var reach: float = clampf(a[5], 0.9, 3.4)
		spot.light_color = Color(1.0, 0.9, 0.78)
		spot.light_energy = 1.6
		spot.spot_range = reach * 4.0
		spot.spot_angle = 26.0
		spot.spot_angle_attenuation = 1.4
		spot.shadow_enabled = true
		g.add(n, spot, "Luz")
		var from := Vector3(-0.75, 1.5, 0.7) * reach + Vector3(0, a[4], 0)
		spot.transform = Transform3D(Basis.looking_at(Vector3(0, a[4] - 0.1 * reach, 0) - from, Vector3.UP), from)
	g.save(r, p)


func _cem() -> void:
	var p := CENAS + "cem_tochas.tscn"
	if not g.want(p, "cenas"):
		return
	var r := _demo("cem", "cem_tochas", "Hundred torches", "An avenue lit only by simulated fire. Near the camera each torch is a 3D volume, far away a 2D card, with a cross-fade in between.", "noite")
	_camera(r, Vector3(0.6, 1.75, 14.0), Vector3(0, 1.35, 6.0), Vector2.ZERO, false, true)
	_moon(r)
	_floor(r, _ground_mat("dirt", 3.0))
	_group(r, "Tochas")
	_backdrop(r, [[DEAD, Vector3(-9, 0, -6), 20.0, 1.6], [DEAD, Vector3(9.5, 0, -14), 160.0, 1.7], [PILLAR, Vector3(-7, 0, -22), 30.0, 1.6], [PILLAR, Vector3(7, 0, -24), 120.0, 1.8], [ROCKS, Vector3(8.5, 0, 3), 10.0, 1.2]])
	g.save(r, p)


# ---- menu --------------------------------------------------------------------------------------

func _menu() -> void:
	var p := "res://scenes/menu.tscn"
	if not g.want(p, "menu"):
		return
	var r := Control.new()
	r.name = "Menu"
	r.set_script(load("res://scripts/ui/menu.gd"))
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	var stage := _group(r, "Palco")
	var w := WorldEnvironment.new()
	w.environment = load(CENAS + "ambientes/estudio.tres")
	g.add(stage, w, "WorldEnvironment")
	var c := Camera3D.new()
	c.fov = 42.0
	c.near = 0.03
	g.add(stage, c, "Camera", Vector3(0, 0.6, 2.5))
	c.unique_name_in_owner = true
	var holder := _group(stage, "Mao", Vector3(0.0, 0.36, 0))      # a chama fica acima do painel da direita
	g.inst(holder, PROPS + "hand_torch/hand_torch.glb", "Modelo")
	var f: AnyFire = g.fire(holder, "torch", Vector3(0, 0.4, 0), "", "Fogo")
	f.mode = AnyFire.Mode.VOLUME
	f.unique_name_in_owner = true

	var scroll := ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.offset_left = 44
	scroll.offset_top = 122
	scroll.offset_right = -330
	scroll.offset_bottom = -64
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	g.add(r, scroll, "Rolagem")
	var margin := MarginContainer.new()          # espaço para o brilho do foco não ser cortado
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side: String in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 5)
	g.add(scroll, margin, "Margem")
	var grid := GridContainer.new()
	grid.columns = 4
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 14)
	g.add(margin, grid, "Grid")
	grid.unique_name_in_owner = true
	var title := Estilo.label("ANYFIRE", 54, Estilo.TEXT, Estilo.serif(12))
	title.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	title.position = Vector2(46, 14)
	g.add(r, title, "Titulo")
	var sub := Estilo.label("Real-time simulated fire for Godot 4.8", 21, Estilo.DIM)
	sub.position = Vector2(50, 82)
	g.add(r, sub, "Subtitulo")
	var side_box := VBoxContainer.new()
	side_box.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	side_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	side_box.offset_left = -304
	side_box.offset_right = -44
	side_box.offset_top = -70
	side_box.offset_bottom = -70
	g.add(r, side_box, "Lado")
	side_box.name = "Side"
	side_box.unique_name_in_owner = true
	var keys := HBoxContainer.new()
	keys.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	keys.offset_left = 48
	keys.offset_right = -44
	keys.offset_top = -50
	keys.offset_bottom = -14
	keys.add_theme_constant_override("separation", 26)
	g.add(r, keys, "Keys")
	keys.unique_name_in_owner = true
	g.save(r, p)
