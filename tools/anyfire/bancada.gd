extends SceneTree
## Bancada do desenho dos volumes: N fogos com semente fixa, simulação congelada no instante
## --at, e o tempo de GPU da cena medido por 90 quadros. Serve para comparar versões do shader.
##
##   godot --path . --script tools/anyfire/bancada.gd -- --profile=explosion --n=4 --at=1.2 --out=D:/x.png
##   [--dist=14] [--gap=2.5] [--q=2] [--size=1] [--day] [--param=nome=valor,...] (uniforms do shader)
##   --variants="a:step_scale=1|b:step_scale=0.5,max_steps=200"  mede e fotografa cada uma no MESMO estado
##   --bars  barras finas na frente e no meio do fogo, para ver o contorno dos objetos (bars=0 numa variante as esconde)

var args := {}
var fires: Array[AnyFire] = []
var clock := 0.0
var frozen := 0
var sum := 0.0
var sim := 0.0
var sims := 0
var base := 0.0
var variants: PackedStringArray
var current := 0
var results: Array = []
var bars := Node3D.new()


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	AnyFireServer.quality = int(args.get("q", "2")) as AnyFireServer.Quality
	AnyFireServer.max_cells = 40_000_000
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_build.call_deferred()


func _build() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.32, 0.42, 0.55) if args.has("day") else Color(0.02, 0.022, 0.03)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.7, 0.85)
	env.ambient_light_energy = 0.5 if args.has("day") else 0.05
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)
	if args.has("day"):
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = Vector3(-38, -40, 0)
		world.add_child(sun)
	var p := load("res://addons/anyfire/profiles/%s.tres" % args.get("profile", "explosion")) as AnyFireProfile
	var s := float(args.get("size", "1"))
	var n := int(args.get("n", "4"))
	for i in n:
		var f := AnyFire.new()
		f.profile = p
		f.mode = AnyFire.Mode.VOLUME
		f.seed = 7 + i
		f.size = s
		f.light_enabled = false
		f.sparks_enabled = false
		f.floor_enabled = true
		if n > 1:
			f.position = Vector3((i % 2 - 0.5) * 1.5, 0, -i) * float(args.get("gap", "2.5"))
		if p.turns_with_node:
			f.rotation_degrees.y = 90
		world.add_child(f)
		fires.append(f)
	var cam := Camera3D.new()
	cam.fov = 55
	world.add_child(cam)
	var h := p.volume_size.y * 0.35 * s
	cam.look_at_from_position(Vector3(0, h * 1.1, float(args.get("dist", "14"))), Vector3(0, h, 0))
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	world.add_child(bars)
	if args.has("bars"):
		_build_bars(p.volume_size * s, h)


## Barras em pé, deitadas e tortas; metade na frente da caixa, metade no meio dela.
func _build_bars(box: Vector3, h: float) -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.25, 0.25, 0.28)
	for i in 14:
		var m := BoxMesh.new()
		m.size = Vector3(box.x * 0.012, box.y * 1.5, box.x * 0.012)
		m.material = mat
		var b := MeshInstance3D.new()
		b.mesh = m
		b.position = Vector3((i / 13.0 - 0.5) * box.x * 0.9, h, box.z * (0.55 if i % 2 else 0.0))
		b.rotation.z = [0.0, 0.3, -0.7, PI * 0.5][i % 4]
		bars.add_child(b)


func _apply(list: String) -> void:
	for kv in list.split(",", false):
		var p := kv.split("=")
		if p[0] == "bars":
			bars.visible = p[1] == "1"
			continue
		for f in fires:
			var old: Variant = f._box_material.get_shader_parameter(p[0])
			f._box_material.set_shader_parameter(p[0], p[1] == "1" if old is bool else (int(p[1]) if old is int else float(p[1])))


func _process(delta: float) -> bool:
	if fires.is_empty():
		return false
	clock += delta
	var vp := root.get_viewport_rid()
	if frozen == 0:
		if AnyFireServer.get_instance(root).time >= float(args.get("at", "1.2")):
			AnyFireServer.paused = true
			frozen = 1
			variants = str(args.get("variants", "base:" + str(args.get("param", "")))).split("|", false)
			_apply(variants[0].get_slice(":", 1))
		return false
	frozen += 1
	if frozen > 20 and frozen <= 110:
		sum += RenderingServer.viewport_get_measured_render_time_gpu(vp)
	if frozen == 111:
		var name := variants[current].get_slice(":", 0)
		if args.has("out"):
			root.get_texture().get_image().save_png(str(args.out).get_basename() + ("_%s.png" % name if variants.size() > 1 else ".png"))
		results.append([name, sum / 90.0])
		sum = 0.0
		current += 1
		if current < variants.size():
			_apply(variants[current].get_slice(":", 1))
			frozen = 1
			return false
		for f in fires:
			f._box.visible = false
	if frozen > 130:
		base += RenderingServer.viewport_get_measured_render_time_gpu(vp)
	if frozen == 190:
		for r in results:
			print("BANCADA %s n=%d %s: volumes %.2f ms · resto %.2f ms · celulas %s de %.3f m (%.1f px)" % [args.get("profile", "explosion"), fires.size(), r[0], r[1] - base / 60.0, base / 60.0,
				fires[0]._cells, fires[0]._cell, fires[0]._cell_pixels()])
		return true
	return false
