extends SceneTree
## Monta os prefabs do addon (addons/anyfire/prefabs), os objetos que queimam e os ambientes
## com nós de verdade. As cenas de exemplo e o menu ficam em gerar_cenas.gd, que usa estas
## ajudas. Rode uma vez; depois edite as cenas no editor.
##
##   godot --headless --path . --script tools/cenas/gerar_anyfire.gd [-- --forcar] [--so=prefabs|objetos|ambientes|cenas|menu|<nome>]
##
## Sem --forcar, não sobrescreve arquivo que já existe.

const PROPS := "res://addons/anyfire/props/"
const PRE := "res://addons/anyfire/prefabs/"
const PROF := "res://addons/anyfire/profiles/"
const SND := "res://addons/anyfire/sounds/"
const MOD := "res://assets/models/anyfire/"
const TEX := "res://assets/textures/anyfire/"
const CENAS := "res://scenes/anyfire/"

var force := false
var only := ""


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--forcar":
			force = true
		elif a.begins_with("--so="):
			only = a.substr(5)
	for d in [PRE, CENAS, CENAS + "ambientes", CENAS + "objetos"]:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(d))
	_ambientes()
	_prefabs()
	_objetos()
	(load("res://tools/cenas/gerar_cenas.gd") as GDScript).new().run(self)
	quit()


# ---- ajudas -------------------------------------------------------------------------------

func want(path: String, group: String) -> bool:
	var n := path.get_file().get_basename()
	if only != "" and only != group and only != n:
		return false
	if ResourceLoader.exists(path) and not force:
		print("já existe: ", path)
		return false
	return true


func add(parent: Node, node: Node, node_name: String, pos := Vector3.ZERO, rot := Vector3.ZERO) -> Node:
	node.name = node_name
	parent.add_child(node)
	node.owner = parent if parent.owner == null else parent.owner
	if node is Node3D:
		(node as Node3D).position = pos
		(node as Node3D).rotation_degrees = rot
	return node


func inst(parent: Node, path: String, node_name: String, pos := Vector3.ZERO, rot := Vector3.ZERO, scale_ := 1.0) -> Node3D:
	if not ResourceLoader.exists(path):
		push_warning("falta " + path)
		return add(parent, Node3D.new(), node_name, pos, rot)
	# com o estado de edição a cena salva só o que mudou; sem ele a malha do GLB vai junto, em texto
	var n := (load(path) as PackedScene).instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE) as Node3D
	add(parent, n, node_name, pos, rot)
	if scale_ != 1.0:
		n.scale = Vector3.ONE * scale_
	return n


func save(root: Node, path: String) -> void:
	var p := PackedScene.new()
	var err := p.pack(root)
	if err == OK:
		err = ResourceSaver.save(p, path)
	print(("ok  " if err == OK else "ERRO %d " % err) + path)
	root.free()


func fire(parent: Node, profile: String, pos: Vector3, sound := "", node_name := "Fire") -> AnyFire:
	var f := AnyFire.new()
	f.profile = load(PROF + profile + ".tres")
	if sound != "":
		f.loop_sound = load(SND + sound + ".wav")
	add(parent, f, node_name, pos)
	return f


func embers(parent: Node, f: AnyFire, model: Node3D, names: Array, set_: Dictionary, node_name := "Embers") -> void:
	var e := AnyFireEmbers.new()
	add(parent, e, node_name)
	e.fire = f
	var list: Array[MeshInstance3D] = []
	parent.set_editable_instance(model, true)
	for n: String in names:
		list.append(model.get_node(n) as MeshInstance3D)
	e.meshes = list
	for k: String in set_:
		e.set(k, set_[k])


func solid(parent: Node, shape: Shape3D, pos := Vector3.ZERO, node_name := "Solido", rot := Vector3.ZERO) -> StaticBody3D:
	var b := StaticBody3D.new()
	add(parent, b, node_name, pos, rot)
	var c := CollisionShape3D.new()
	c.shape = shape
	add(b, c, "Forma")
	return b


func box(size: Vector3) -> BoxShape3D:
	var s := BoxShape3D.new()
	s.size = size
	return s


func cyl(r: float, h: float) -> CylinderShape3D:
	var s := CylinderShape3D.new()
	s.radius = r
	s.height = h
	return s


# ---- prefabs do addon ---------------------------------------------------------------------------

func _prefab(root: Node, root_name: String, prop := "") -> Node3D:
	root.name = root_name
	return inst(root, PROPS + prop, "Model") if prop != "" else null


func _prefabs() -> void:
	var p := PRE + "hand_torch.tscn"
	if want(p, "prefabs"):
		var r := Node3D.new()
		var m := _prefab(r, "HandTorch", "hand_torch/hand_torch.glb")
		# em movimento a chama deita e passa rente à grade, que faria uma sombra gigante na parede
		r.set_editable_instance(m, true)
		(m.get_child(0) as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var f := fire(r, "torch", Vector3(0, 0.4, 0), "torch_loop")
		f.volume_distance = 5.0
		save(r, p)
	p = PRE + "campfire.tscn"
	if want(p, "prefabs"):
		var r := Node3D.new()
		var m := _prefab(r, "Campfire", "campfire/campfire.glb")
		var f := fire(r, "campfire", Vector3(0, 0.12, 0), "campfire_loop")
		f.floor_enabled = true
		f.floor_offset = -0.12
		f.volume_distance = 12.0
		embers(r, f, m, ["Logs", "Ash"], {"noise_size": 0.06, "coverage": 0.42, "falloff": 0.3, "energy": 5.0})
		save(r, p)
	p = PRE + "brazier.tscn"
	if want(p, "prefabs"):
		var r := Node3D.new()
		var m := _prefab(r, "Brazier", "brazier/brazier.glb")
		var f := fire(r, "brazier", Vector3(0, 0.93, 0), "campfire_loop")
		f.sound_db = -4.0
		f.volume_distance = 9.0
		embers(r, f, m, ["Coals"], {"noise_size": 0.05, "coverage": 0.62, "energy": 5.0})
		save(r, p)
	p = PRE + "candles.tscn"
	if want(p, "prefabs"):
		var r := Node3D.new()
		var m := _prefab(r, "Candles", "candles/candles.glb")
		var tips := {"Tall": Vector3(-0.1178, 0.2, -0.0012), "Mid": Vector3(0.0022, 0.13, -0.0012), "Short": Vector3(0.1178, 0.07, -0.0012)}
		for k: String in tips:
			var f := fire(r, "candle", tips[k], "", "Fire" + k)
			f.volume_distance = 0.9
			f.sleep_distance = 40.0
			f.wind_scale = 0.25
			embers(r, f, m, ["Candle" + k], {"color": Color(1.0, 0.42, 0.12), "energy": 0.9, "noise_amount": 0.0, "falloff": 0.022, "cool_time": 0.6}, "Wax" + k)
		save(r, p)
	p = PRE + "fire_barrel.tscn"
	if want(p, "prefabs"):
		var r := Node3D.new()
		var m := _prefab(r, "FireBarrel", "fire_barrel/fire_barrel.glb")
		var f := fire(r, "barrel_fire", Vector3(0, 0.8, 0), "bigfire_loop")
		f.sound_db = -2.0
		f.volume_distance = 11.0
		embers(r, f, m, ["Wood", "Drum"], {"noise_size": 0.09, "coverage": 0.45, "falloff": 0.17, "energy": 5.0})
		save(r, p)
	p = PRE + "crystal_brazier.tscn"
	if want(p, "prefabs"):
		var r := Node3D.new()
		var m := _prefab(r, "CrystalBrazier", "crystal_brazier/crystal_brazier.glb")
		var f := fire(r, "arcane", Vector3(0, 0.98, 0), "arcane_loop")
		f.volume_distance = 9.0
		embers(r, f, m, ["Runes"], {"color": Color(0.25, 0.6, 1.0), "energy": 2.4, "noise_amount": 0.55, "noise_size": 0.12, "coverage": 0.7, "speed": 0.35, "cool_time": 2.0})
		save(r, p)
	p = PRE + "gas_burner.tscn"
	if want(p, "prefabs"):
		var r := Node3D.new()
		_prefab(r, "GasBurner", "gas_burner/gas_burner.glb")
		var f := fire(r, "gas_burner", Vector3(0, 0.0665, 0), "gas_loop")
		f.rotation_degrees.y = 180.0 / 28.0      # as chamas saem dos furos do modelo
		f.volume_distance = 2.6
		save(r, p)
	p = PRE + "flamethrower.tscn"
	if want(p, "prefabs"):
		var r := Node3D.new()
		_prefab(r, "Flamethrower", "flamethrower/flamethrower.glb")
		var f := fire(r, "flamethrower", Vector3(0, 0.078, -0.86), "flamethrower_loop")
		f.mode = AnyFire.Mode.VOLUME
		f.ignites = 5.0
		save(r, p)
	p = PRE + "rocket_nozzle.tscn"
	if want(p, "prefabs"):
		var r := Node3D.new()
		_prefab(r, "RocketNozzle", "rocket_nozzle/rocket_nozzle.glb")
		var f := fire(r, "rocket", Vector3(0.62, 1.1, 0), "rocket_loop")
		f.rotation_degrees = Vector3(0, -90, 0)
		f.mode = AnyFire.Mode.VOLUME
		save(r, p)
	p = PRE + "ground_fire.tscn"
	if want(p, "prefabs"):
		var r := Node3D.new()
		_prefab(r, "GroundFire")
		var f := fire(r, "ground_fire", Vector3(0, 0.04, 0), "brush_loop")
		f.floor_enabled = true
		f.floor_offset = -0.04
		f.volume_distance = 14.0
		save(r, p)
	p = PRE + "smoke_column.tscn"
	if want(p, "prefabs"):
		var r := Node3D.new()
		_prefab(r, "SmokeColumn")
		var f := fire(r, "smoke_column", Vector3(0, 0.1, 0))
		f.floor_enabled = true
		f.floor_offset = -0.1
		f.volume_distance = 25.0
		save(r, p)
	p = PRE + "explosion.tscn"
	if want(p, "prefabs"):
		var r := AnyFireExplosion.new()
		_prefab(r, "Explosion")
		var f := fire(r, "explosion", Vector3(0, 0.35, 0))
		f.mode = AnyFire.Mode.VOLUME
		f.emitting = false
		f.floor_enabled = true
		f.floor_offset = -0.35
		var s := MeshInstance3D.new()
		var ball := SphereMesh.new()
		ball.radius = 1.0
		ball.height = 2.0
		s.mesh = ball
		s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var sm := ShaderMaterial.new()
		sm.shader = load("res://addons/anyfire/shaders/anyfire_shockwave.gdshader")
		s.material_override = sm
		s.visible = false
		add(r, s, "Shock")
		var a := AudioStreamPlayer3D.new()
		var takes := AudioStreamRandomizer.new()         # três tomadas: a cadeia não soa como eco
		for k in 3:
			takes.add_stream(k, load(SND + "explosion_%d.wav" % (k + 1)))
		takes.playback_mode = AudioStreamRandomizer.PLAYBACK_RANDOM_NO_REPEATS
		a.stream = takes
		a.unit_size = 14.0
		a.max_db = 0.0
		a.max_distance = 260.0
		a.attenuation_filter_cutoff_hz = 6000.0
		add(r, a, "Sound")
		var d := Decal.new()
		d.texture_albedo = load(PROPS + "scorch.png")
		d.size = Vector3(4.6, 1.2, 4.6)
		d.upper_fade = 0.6
		d.lower_fade = 0.6
		d.visible = false
		add(r, d, "Scorch")
		save(r, p)
	p = PRE + "fireball.tscn"
	if want(p, "prefabs"):
		var r := AnyFireProjectile.new()
		_prefab(r, "Fireball")
		r.impact = load(PRE + "explosion.tscn")
		var f := fire(r, "fireball", Vector3.ZERO, "fireball_loop")
		f.mode = AnyFire.Mode.VOLUME
		save(r, p)
	p = PRE + "explosive_barrel.tscn"
	if want(p, "prefabs"):
		var r := AnyFireExplosiveBarrel.new()
		_prefab(r, "ExplosiveBarrel", "explosive_barrel/explosive_barrel.glb")
		r.mass = 18.0
		r.explosion = load(PRE + "explosion.tscn")
		r.debris = load(PROPS + "explosive_barrel/barrel_debris.glb")
		var c := CollisionShape3D.new()
		c.shape = cyl(0.29, 0.88)
		add(r, c, "Shape", Vector3(0, 0.44, 0))
		save(r, p)


# ---- objetos que queimam (modelo + AnyFireBurnable) ------------------------------------------------

func _burnable(path: String, root_name: String, glb: String, set_: Dictionary) -> void:
	var p := CENAS + "objetos/" + path + ".tscn"
	if not want(p, "objetos"):
		return
	var r := Node3D.new()
	r.name = root_name
	inst(r, MOD + glb, "Modelo")
	_burn(r, set_)
	save(r, p)


func _burn(r: Node, set_: Dictionary) -> void:
	var b := AnyFireBurnable.new()
	b.profile = load(PROF + "burning_object.tres")
	for k: String in set_:
		b.set(k, set_[k])
	add(r, b, "Queima")


func _objetos() -> void:
	var leaves := PackedStringArray(["Leaves"])
	var straw := PackedStringArray(["Straw"])
	_burnable("arvore", "Arvore", "oak_tree/oak_tree.glb", {"vanishing": leaves, "burn_time": 16.0, "spread_speed": 0.3, "flame_scale": 0.7, "field_detail": 56, "flame_room": Vector2(1.6, 1.9)})
	_burnable("arvore_seca", "ArvoreSeca", "dead_tree/dead_tree.glb", {"burn_time": 30.0, "spread_speed": 0.28, "flame_scale": 0.55, "field_detail": 64, "flame_room": Vector2(1.5, 1.9)})
	_burnable("caixote", "Caixote", "crates/crates.glb", {"burn_time": 28.0, "spread_speed": 0.1, "flame_room": Vector2(2.2, 3.2), "char_size": 0.045})
	_burnable("caixote_pequeno", "CaixotePequeno", "crates/crate_small.glb", {"burn_time": 22.0, "spread_speed": 0.09, "flame_room": Vector2(2.2, 3.4), "char_size": 0.035})
	_burnable("lenha", "Lenha", "woodpile/woodpile.glb", {"burn_time": 45.0, "spread_speed": 0.1, "flame_room": Vector2(1.9, 3.0), "char_size": 0.05})
	_burnable("feno", "Feno", "haystack/haystack.glb", {"vanishing": PackedStringArray(["Hay"]), "burn_time": 15.0, "spread_speed": 0.45, "climb": 2.0, "flame_scale": 0.8, "flame_room": Vector2(1.7, 2.6)})
	_burnable("carroca", "Carroca", "cart/cart.glb", {"vanishing": straw, "fireproof": PackedStringArray(["Iron"]), "burn_time": 30.0, "spread_speed": 0.16, "flame_scale": 0.85, "flame_room": Vector2(1.6, 3.0), "char_size": 0.05})
	_burnable("cerca", "Cerca", "fence/fence.glb", {"burn_time": 26.0, "spread_speed": 0.12, "flame_room": Vector2(1.5, 2.6), "char_size": 0.045})
	_burnable("alvo", "Alvo", "target_dummy/target_dummy.glb", {"vanishing": straw, "burn_time": 14.0, "spread_speed": 0.3, "flame_scale": 0.9, "flame_room": Vector2(1.9, 2.3), "char_size": 0.05})
	_burnable("casa", "Casa", "cottage/cottage.glb", {"vanishing": PackedStringArray(["Roof"]), "fireproof": PackedStringArray(["Stone", "Chimney", "Walls"]), "burn_time": 34.0, "spread_speed": 0.32, "flame_scale": 0.52, "field_detail": 64, "flame_room": Vector2(1.45, 2.3), "char_size": 0.09, "ember_time": 25.0})
	# caixote solto: corpo rígido que queima enquanto rola
	var p := CENAS + "objetos/caixote_solto.tscn"
	if want(p, "objetos"):
		var r := RigidBody3D.new()
		r.name = "CaixoteSolto"
		r.mass = 8.0
		inst(r, MOD + "crates/crate_small.glb", "Modelo")
		var c := CollisionShape3D.new()
		c.shape = box(Vector3.ONE * 0.5)
		add(r, c, "Forma", Vector3(0, 0.25, 0))
		_burn(r, {"burn_time": 20.0, "spread_speed": 0.12, "flame_room": Vector2(2.6, 3.6), "char_size": 0.035})
		save(r, p)


# ---- ambientes ---------------------------------------------------------------------------------

func _ambientes() -> void:
	for kind: String in ["noite", "entardecer", "dia", "estudio"]:
		var p := CENAS + "ambientes/" + kind + ".tres"
		if want(p, "ambientes"):
			ResourceSaver.save(_ambiente(kind), p)
			print("ok  ", p)


func _ambiente(kind: String) -> Environment:
	var e := Environment.new()
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	e.tonemap_agx_contrast = 1.25
	e.tonemap_agx_white = 16.29
	e.adjustment_enabled = true
	e.adjustment_saturation = 1.12
	e.glow_enabled = true
	e.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	e.glow_intensity = 0.34
	e.glow_hdr_threshold = 1.15
	e.glow_hdr_luminance_cap = 10.0
	for i in 7:
		e.set_glow_level(i, 0.55 if i < 5 else 0.0)
	e.ssao_enabled = true
	e.ssao_radius = 0.7
	e.ssao_intensity = 1.6
	if kind == "estudio":
		e.background_mode = Environment.BG_COLOR
		e.background_color = Color(0.008, 0.008, 0.011)
		e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		e.ambient_light_color = Color(0.42, 0.47, 0.6)
		e.ambient_light_energy = 0.07
		e.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
		e.volumetric_fog_enabled = true
		e.volumetric_fog_density = 0.008
		e.volumetric_fog_length = 24.0
		e.volumetric_fog_ambient_inject = 0.0
		return e
	var s := Sky.new()
	e.background_mode = Environment.BG_SKY
	e.sky = s
	if kind == "noite":
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/sky/night_sky.gdshader")
		s.sky_material = m
		s.radiance_size = Sky.RADIANCE_SIZE_32
		e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		e.ambient_light_color = Color(0.36, 0.45, 0.72)
		e.ambient_light_energy = 0.09
		e.background_energy_multiplier = 0.45
		e.fog_enabled = true
		e.fog_light_color = Color(0.3, 0.27, 0.36)
		e.fog_light_energy = 0.06
		e.fog_density = 0.014
		e.fog_sky_affect = 0.0
		e.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
		e.volumetric_fog_enabled = true
		e.volumetric_fog_density = 0.006
		e.volumetric_fog_albedo = Color(0.75, 0.78, 0.85)
		e.volumetric_fog_length = 40.0
		e.volumetric_fog_ambient_inject = 0.0
		return e
	var m := ProceduralSkyMaterial.new()
	s.sky_material = m
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.fog_enabled = true
	e.fog_sky_affect = 0.0
	if kind == "entardecer":
		m.sky_top_color = Color(0.1, 0.14, 0.28)
		m.sky_horizon_color = Color(0.72, 0.42, 0.3)
		m.sky_curve = 0.13
		m.ground_bottom_color = Color(0.05, 0.05, 0.07)
		m.ground_horizon_color = Color(0.45, 0.28, 0.22)
		m.sun_angle_max = 18.0
		m.sun_curve = 0.12
		m.sky_energy_multiplier = 1.0
		e.ambient_light_energy = 0.75
		e.fog_light_color = Color(0.5, 0.34, 0.3)
		e.fog_light_energy = 0.5
		e.fog_density = 0.004
	else:
		m.sky_top_color = Color(0.2, 0.36, 0.62)
		m.sky_horizon_color = Color(0.62, 0.7, 0.78)
		m.ground_bottom_color = Color(0.2, 0.19, 0.18)
		m.ground_horizon_color = Color(0.55, 0.56, 0.56)
		e.ambient_light_energy = 0.8
		e.tonemap_exposure = 0.95
		e.fog_light_color = Color(0.62, 0.68, 0.75)
		e.fog_density = 0.0035
	return e
