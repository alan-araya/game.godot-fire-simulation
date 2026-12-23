extends SceneTree
## Laboratório do AnyFire: mostra um perfil num estúdio escuro e grava quadros.
##
##   godot --path . --script tools/anyfire/lab.gd -- --profile=torch --mode=both --times=2,2.1,2.2 --out=D:/pasta/nome
##
## --mode=volume|card|both   both põe os dois lado a lado (3D à esquerda, 2D à direita)
## --move=swing|circle|fly   balança o emissor (inércia da chama) · --size= · --dist= (m) · --height= (m do alvo)
## --x= --y=                 posição do fogo (m) · --day luz de dia · --floor · --profile-ms (tempo de GPU no fim) · --q=0..3
## --wind=<m/s>              vento constante para a direita
## --sheet=<colunas>         junta os quadros numa folha só, recortando --crop=<fração do meio>
## --set=chave=valor,...     muda o perfil sem editar o arquivo
## --obj=res://modelo.glb    em vez de um fogo solto, um objeto com AnyFireBurnable, aceso embaixo
##   --vanish=a,b --fireproof=a,b --burn=chave=valor,... (propriedades do AnyFireBurnable)
## --prefab=gas_burner       um prefab do addon inteiro, com o modelo; --yaw= --elev= (graus) · --key=<energia da luz>

var args := {}
var fires: Array[AnyFire] = []
var base: Array[Vector3] = []
var clock := 0.0
var times: Array[float] = []
var shots: Array[Image] = []
var frames := 0
var cam: Camera3D
var ms := {}


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	for t in str(args.get("times", "3")).split(","):
		times.append(float(t))
	AnyFireServer.quality = int(args.get("q", "2")) as AnyFireServer.Quality
	AnyFireServer.wind = Vector3(float(args.get("wind", "0")), 0, 0)
	_build.call_deferred()


func _build() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var day := args.has("day")
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.32, 0.42, 0.55) if day else Color(0.012, 0.012, 0.016)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.7, 0.85) if day else Color(0.05, 0.06, 0.09)
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.0
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.glow_hdr_threshold = 1.2
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)
	if day:
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = Vector3(-38, -40, 0)
		sun.light_energy = 1.4
		sun.shadow_enabled = true
		world.add_child(sun)
	var profile := (load("res://addons/anyfire/profiles/%s.tres" % args.get("profile", "torch")) as AnyFireProfile).duplicate() as AnyFireProfile
	for kv in str(args.get("set", "")).split(",", false):
		var p := kv.split("=")
		var old: Variant = profile.get(p[0])
		profile.set(p[0], float(p[1]) if not old is Vector3 else old * float(p[1]))
	var size := float(args.get("size", "1"))
	var h := float(args.get("height", str(profile.volume_size.y * 0.3))) * size
	var dist := float(args.get("dist", str(profile.volume_size.y * 1.7))) * size
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(60, 60) * size
	floor_mesh.mesh = plane
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.32, 0.29, 0.26)
	fm.roughness = 0.9
	floor_mesh.material_override = fm
	floor_mesh.position.y = 0.0 if args.has("floor") or args.has("obj") else -profile.volume_size.y * 0.35 * size
	world.add_child(floor_mesh)
	if args.has("obj"):
		_build_object(world, profile, dist, h)
		return
	if args.has("prefab"):
		_build_prefab(world, dist, h)
		return
	var mode := str(args.get("mode", "volume"))
	var modes: Array = [AnyFire.Mode.VOLUME, AnyFire.Mode.CARD] if mode == "both" else [AnyFire.Mode.CARD if mode == "card" else AnyFire.Mode.VOLUME]
	var gap := profile.volume_size.x * 0.62 * size
	for i in modes.size():
		var f := AnyFire.new()
		f.profile = profile
		f.mode = modes[i]
		f.size = size
		f.seed = 7
		if args.has("rot"):
			f.rotation_degrees = Vector3(0, float(args.rot), 0)
		f.floor_enabled = args.has("floor")
		f.position = Vector3((i - (modes.size() - 1) * 0.5) * 2.0 * gap + float(args.get("x", "0")), float(args.get("y", "0")), 0.0)
		f.floor_offset = -f.position.y
		world.add_child(f)
		fires.append(f)
		base.append(f.position)
	cam = Camera3D.new()
	cam.fov = 45.0
	world.add_child(cam)
	cam.look_at_from_position(Vector3(0.0, h * 1.15, dist), Vector3(0.0, h, 0.0))
	cam.current = true
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)


var burnable: AnyFireBurnable


func _build_prefab(world: Node3D, dist: float, h: float) -> void:
	var node: Node3D = (load("res://addons/anyfire/prefabs/%s.tscn" % args.prefab) as PackedScene).instantiate()
	world.add_child(node)
	for f: AnyFire in node.find_children("*", "AnyFire", true, false):
		if args.has("set"):
			f.profile = f.profile.duplicate()
			for kv in str(args.set).split(",", false):
				var p := kv.split("=")
				var old: Variant = f.profile.get(p[0])
				f.profile.set(p[0], float(p[1]) if not old is Vector3 else old * float(p[1]))
		if args.get("mode", "volume") == "volume":
			f.mode = AnyFire.Mode.VOLUME
		fires.append(f)
		base.append(f.position)
	var key := SpotLight3D.new()
	key.light_energy = float(args.get("key", "1.5"))
	key.light_color = Color(1.0, 0.93, 0.84)
	key.spot_range = dist * 6.0
	key.spot_angle = 30.0
	key.shadow_enabled = true
	world.add_child(key)
	key.look_at_from_position(Vector3(-dist, h + dist * 1.4, dist * 0.8), Vector3(0, h, 0))
	cam = Camera3D.new()
	cam.fov = 45.0
	cam.near = 0.01
	world.add_child(cam)
	var yaw := deg_to_rad(float(args.get("yaw", "25")))
	var elev := deg_to_rad(float(args.get("elev", "20")))
	cam.look_at_from_position(Vector3(sin(yaw) * cos(elev), sin(elev), cos(yaw) * cos(elev)) * dist + Vector3(0, h, 0), Vector3(0, h, 0))
	cam.current = true


func _build_object(world: Node3D, profile: AnyFireProfile, dist: float, h: float) -> void:
	var obj: Node3D = (load(args.obj) as PackedScene).instantiate()
	world.add_child(obj)
	burnable = AnyFireBurnable.new()
	burnable.vanishing = PackedStringArray(str(args.get("vanish", "")).split(",", false))
	burnable.fireproof = PackedStringArray(str(args.get("fireproof", "")).split(",", false))
	if args.has("profile"):
		burnable.profile = profile
	for kv in str(args.get("burn", "")).split(",", false):
		var p := kv.split("=")
		burnable.set(p[0], float(p[1]))
	obj.add_child(burnable)
	var t0 := Time.get_ticks_msec()
	burnable.build()
	var b := burnable._box
	print("OBJETO %s · campo %s de %.3f m · %d ms" % [b.size, burnable._cells, burnable._cell, Time.get_ticks_msec() - t0])
	var p0 := Vector3(b.position.x + b.size.x * 0.35, b.position.y + b.size.y * 0.12, b.end.z)
	burnable.ignite(p0, maxf(b.size.length() * 0.12, 0.15))
	cam = Camera3D.new()
	cam.fov = 45.0
	world.add_child(cam)
	if not args.has("dist"):
		dist = b.size.length() * 2.1
	h = b.size.y * 0.75
	var yaw := deg_to_rad(float(args.get("yaw", "25")))
	cam.look_at_from_position(Vector3(sin(yaw) * dist, h * 1.2, cos(yaw) * dist), Vector3(0.0, h, 0.0))
	cam.current = true


func _process(delta: float) -> bool:
	if burnable != null and fires.is_empty() and burnable.fire != null:
		fires.append(burnable.fire)
		base.append(Vector3.ZERO)
	if fires.is_empty():
		return false
	frames += 1
	clock += delta
	for i in fires.size():
		match str(args.get("move", "")):
			"swing":
				fires[i].position = base[i] + Vector3(sin(clock * 5.0) * 0.28, absf(cos(clock * 5.0)) * 0.05, 0.0)
			"circle":
				fires[i].position = base[i] + Vector3(cos(clock * 4.0) * 0.25, sin(clock * 4.0) * 0.12, sin(clock * 4.0) * 0.25)
			"fly":
				# atravessa a tela da esquerda para a direita, de frente (-Z) para onde vai
				var speed := float(args.get("speed", "12"))
				fires[i].rotation.y = -PI / 2.0
				fires[i].position = base[i] + Vector3((clock - float(args.get("at", "1"))) * speed, 0, 0)
	_measure()
	if shots.size() < times.size() and clock >= times[shots.size()]:
		var img := root.get_texture().get_image()
		shots.append(img)
		if shots.size() == times.size():
			_finish()
			return true
	return false


func _measure() -> void:
	var rd := RenderingServer.get_rendering_device()
	if rd == null or clock < 1.5:
		return
	var n := rd.get_captured_timestamps_count()
	for i in range(0, n - 1):
		var name := rd.get_captured_timestamp_name(i)
		if name.begins_with("anyfire:") and not name.ends_with("_end"):
			var t := (rd.get_captured_timestamp_gpu_time(i + 1) - rd.get_captured_timestamp_gpu_time(i)) / 1e6
			var acc: Array = ms.get(name, [0.0, 0])
			ms[name] = [acc[0] + t, acc[1] + 1]


func _finish() -> void:
	var out := str(args.get("out", "D:/Godot Global/GodotFireDemo/shots/af/lab"))
	DirAccess.make_dir_recursive_absolute(out.get_base_dir())
	var crop := float(args.get("crop", "1"))
	for i in shots.size():
		if crop < 1.0:
			var s := shots[i].get_size()
			var c := Vector2i(int(s.y * crop * float(args.get("aspect", "1"))), int(s.y * crop))
			shots[i] = shots[i].get_region(Rect2i((s - c) / 2, c))
	var cols := int(args.get("sheet", "0"))
	if cols > 0:
		var s := shots[0].get_size()
		var rows := ceili(shots.size() / float(cols))
		var sheet := Image.create_empty(s.x * cols, s.y * rows, false, shots[0].get_format())
		for i in shots.size():
			sheet.blit_rect(shots[i], Rect2i(Vector2i.ZERO, s), Vector2i((i % cols) * s.x, (i / cols) * s.y))
		var w := int(args.get("width", "1600"))
		if sheet.get_width() > w:
			sheet.resize(w, sheet.get_height() * w / sheet.get_width(), Image.INTERPOLATE_LANCZOS)
		sheet.save_png(out + ".png")
	else:
		for i in shots.size():
			shots[i].save_png("%s_%d.png" % [out, i])
	for k in ms:
		print("GPU %s: %.2f ms por quadro" % [k, ms[k][0] / ms[k][1]])
	for f in fires:
		print("FOGO %s emissao=%.5f fuligem=%.5f luz=%.2f · %s" % [f.representation(), f.emission(), f._soot, f._lights[0].light_energy if not f._lights.is_empty() else 0.0, f._cells])
	if burnable != null:
		print("QUEIMA consumido=%.2f queimando=%.3f" % [burnable.consumed, burnable.burning])
	print("FPS %.1f · %s" % [frames / clock, AnyFireServer.get_instance(root).report()])
