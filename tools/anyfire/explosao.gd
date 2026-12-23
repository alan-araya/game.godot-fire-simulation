extends SceneTree
## Bancada das explosões: detona um prefab com passo fixo e grava os quadros nos instantes pedidos.
##
##   godot --path . --fixed-fps 60 --resolution 960x720 --script tools/anyfire/explosao.gd -- \
##         --times=0.02,0.05,0.1,0.2,0.4,0.8,1.5,3 --sheet=4 --out=D:/pasta/nome
##
## --prefab=explosion|explosive_barrel   o que detona (padrão explosion)
## --noite                   noite (padrão: dia, o ambiente da cena de exemplo)
## --size= --y=<altura>      tamanho e altura da explosão · --dist= --alvo=<altura do alvo> --yaw= --elev=
## --set=chave=valor,...     muda o perfil do fogo · --exp=chave=valor,... propriedades da AnyFireExplosion
## --sheet=<colunas>         junta os quadros numa folha · --width=<px da folha>
## --video=<pasta>           grava todos os quadros (até o último instante) em <pasta>/q_0000.jpg
## --espera=<s>              tempo antes de detonar (padrão 0.5) · --profile-ms  tempo de GPU no fim
## --luz                     imprime, em cada quadro gravado, quanta luz o fogo dá e de que altura
##
## Use sempre --fixed-fps 60: sem ele o instante do quadro depende da máquina.

const DAY := preload("res://scenes/anyfire/ambientes/dia.tres")
const GROUND := preload("res://scenes/anyfire/ambientes/chao_concrete_dia.tres")

var args := {}
var world: Node3D
var cam: Camera3D
var thing: Node3D
var clock := 0.0
var start := 0.5
var times: Array[float] = []
var shots: Array[Image] = []
var video := ""
var frame := 0
var ms := {}
var worst := 0.0


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	for t in str(args.get("times", "0.02,0.05,0.1,0.2,0.4,0.8,1.5,3")).split(","):
		times.append(float(t))
	start = float(args.get("espera", "0.5"))
	video = str(args.get("video", ""))
	AnyFireServer.quality = int(args.get("q", "2")) as AnyFireServer.Quality
	_build.call_deferred()


func _num(key: String, base: float) -> float:
	return float(args.get(key, str(base)))


func _build() -> void:
	world = Node3D.new()
	root.add_child(world)
	var night := args.has("noite")
	var we := WorldEnvironment.new()
	we.environment = DAY.duplicate()
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-36, 48, 0)
	sun.light_color = Color(1.0, 0.95, 0.86)
	sun.light_energy = 1.5
	sun.shadow_enabled = true
	if night:
		we.environment.background_mode = Environment.BG_COLOR
		we.environment.background_color = Color(0.006, 0.008, 0.014)
		we.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		we.environment.ambient_light_color = Color(0.10, 0.13, 0.2)
		we.environment.ambient_light_energy = 0.35
		we.environment.fog_enabled = false
		sun.light_color = Color(0.6, 0.72, 1.0)
		sun.light_energy = 0.05
	world.add_child(we)
	world.add_child(sun)
	var ground := StaticBody3D.new()
	var form := CollisionShape3D.new()
	form.shape = WorldBoundaryShape3D.new()
	ground.add_child(form)
	var mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(700, 700)
	# num quadro só, o Compatibility não faz a sombra das luzes pontuais
	plane.subdivide_width = 7
	plane.subdivide_depth = 7
	mesh.mesh = plane
	mesh.material_override = GROUND
	ground.add_child(mesh)
	world.add_child(ground)
	var size := _num("size", 1.0)
	var dist := _num("dist", 14.0)
	var at := _num("alvo", 2.6)
	var yaw := deg_to_rad(_num("yaw", 0.0))
	var elev := deg_to_rad(_num("elev", 3.0))
	cam = Camera3D.new()
	cam.fov = 45.0
	world.add_child(cam)
	cam.look_at_from_position(Vector3(sin(yaw) * cos(elev), sin(elev), cos(yaw) * cos(elev)) * dist + Vector3(0, at, 0), Vector3(0, at, 0))
	cam.current = true
	thing = (load("res://addons/anyfire/prefabs/%s.tscn" % args.get("prefab", "explosion")) as PackedScene).instantiate()
	if thing is AnyFireExplosion:
		thing.autoplay = false
		thing.size = size
		thing.free_when_finished = false
	elif thing is AnyFireExplosiveBarrel:
		thing.explosion_size = size
	for kv in str(args.get("exp", "")).split(",", false):
		var p := kv.split("=")
		thing.set(p[0], str_to_var(p[1]))
	thing.position.y = _num("y", 0.0 if thing is AnyFireExplosiveBarrel else 0.15)
	world.add_child(thing)
	for f: AnyFire in thing.find_children("*", "AnyFire", true, false):
		_tune(f)
	AnyFireServer.prewarm(world, load("res://addons/anyfire/profiles/explosion.tres"), 1)
	if video != "":
		DirAccess.make_dir_recursive_absolute(video)


func _tune(f: AnyFire) -> void:
	if not args.has("set"):
		return
	f.profile = f.profile.duplicate()
	for kv in str(args.set).split(",", false):
		var p := kv.split("=")
		var old: Variant = f.profile.get(p[0])
		f.profile.set(p[0], float(p[1]) if not old is Vector3 else old * float(p[1]))


func _process(delta: float) -> bool:
	if cam == null:
		return false
	var before := clock
	clock += delta
	if before < start and clock >= start:
		thing.call("explode")
	var t := clock - start
	_measure(t)
	if t < 0.0:
		return false
	if video != "":
		root.get_texture().get_image().save_jpg("%s/q_%04d.jpg" % [video, frame], 0.92)
		frame += 1
	if shots.size() < times.size() and t >= times[shots.size()]:
		shots.append(root.get_texture().get_image())
		if args.has("luz"):
			for f: AnyFire in thing.find_children("Fire", "AnyFire", true, false):
				print("LUZ t=%.2f emissão=%.2f alvos=%s" % [t, f._emission, str(f._light_target)])
	if shots.size() == times.size():
		_finish()
		return true
	return false


func _measure(t: float) -> void:
	var rd := RenderingServer.get_rendering_device()
	if rd == null or not args.has("profile-ms") or t < 0.0:
		return
	var n := rd.get_captured_timestamps_count()
	var total := 0.0
	for i in range(0, n - 1):
		var name := rd.get_captured_timestamp_name(i)
		if name.begins_with("anyfire:") and not name.ends_with("_end"):
			var d := (rd.get_captured_timestamp_gpu_time(i + 1) - rd.get_captured_timestamp_gpu_time(i)) / 1e6
			total += d
			var acc: Array = ms.get(name, [0.0, 0])
			ms[name] = [acc[0] + d, acc[1] + 1]
	worst = maxf(worst, total)


func _finish() -> void:
	var out := str(args.get("out", ProjectSettings.globalize_path("res://shots/explosao")))
	DirAccess.make_dir_recursive_absolute(out.get_base_dir())
	var cols := int(args.get("sheet", "0"))
	if cols > 0:
		var s := shots[0].get_size()
		var rows := ceili(shots.size() / float(cols))
		var sheet := Image.create_empty(s.x * cols, s.y * rows, false, shots[0].get_format())
		for i in shots.size():
			sheet.blit_rect(shots[i], Rect2i(Vector2i.ZERO, s), Vector2i((i % cols) * s.x, (i / cols) * s.y))
		var w := int(args.get("width", "1920"))
		if sheet.get_width() > w:
			sheet.resize(w, sheet.get_height() * w / sheet.get_width(), Image.INTERPOLATE_LANCZOS)
		sheet.save_jpg(out + ".jpg", 0.93)
	else:
		for i in shots.size():
			shots[i].save_jpg("%s_%02d.jpg" % [out, i], 0.94)
	for k in ms:
		print("GPU %s: %.2f ms por quadro" % [k, ms[k][0] / ms[k][1]])
	if not ms.is_empty():
		print("GPU pior quadro da simulação: %.2f ms" % worst)
	print("OK %d quadros em %s" % [shots.size(), out])
