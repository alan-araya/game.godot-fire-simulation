class_name FireDemo
extends Node3D
## Base das cenas de exemplo do AnyFire (scenes/anyfire/*.tscn). O fogo está todo nos nós da
## cena (AnyFire, AnyFireBurnable e prefabs do addon); aqui ficam só a câmera, a interface, os
## atalhos comuns e o que serve para testar por linha de comando.
##
## A raiz precisa de um nó Camera (OrbitCamera ou FreeCamera).
##
## Argumentos (depois de `--`), além de --cena:
##   --q=low|medium|high|ultra        qualidade do AnyFire (padrão high)
##   --shot=<png> --shot-after=<s>    grava um screenshot · --shot-times=t1,t2,... grava vários
##   --quit-after-shot · --quit-after=<s>
##   --hud=0 · --cam=<x,y,z,ax,ay,az> posição e alvo da câmera
##   --profile=<s>                    imprime fps e o custo do fogo na GPU a cada s segundos
##   --auto                           a cena se comanda sozinha (vídeo e testes)
##   --slow=<fator>                   câmera lenta
##   --sem=luz,sombra,volume,fagulha  desliga partes do fogo (para medir)
##   --sombras=N · --filtro=0..5      quantos fogos fazem sombra e a qualidade do filtro dela
##   --lentos=<ms>                    imprime cada quadro mais demorado que isso, com a causa provável
##   --input=<roteiro>                mouse e teclas simulados (ver EntradaSimulada)

@export var id := ""
@export var title := ""
@export_multiline var text := ""

@onready var camera: Camera3D = $Camera

const QUALITY: Array[String] = ["low", "medium", "high", "ultra"]
## Filtro das sombras das luzes do fogo em cada qualidade.
const SHADOW_FILTER: Array[RenderingServer.ShadowQuality] = [
	RenderingServer.SHADOW_QUALITY_HARD, RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW,
	RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM, RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM]

var args := {}
var hud: DemoHud
var clock := 0.0
var auto := false
## Última posição do mouse que chegou por evento (vale também para o roteiro de --input).
var mouse := Vector2.INF
## Cena com muitos fogos acesos ao mesmo tempo, vistos de longe: sombra com o filtro mais barato.
## Ali o filtro é o que mais pesa, e só de perto (as velas) se vê o pontilhado dele.
var many_fires := false

var _layer: CanvasLayer
var _gpu := {}
var _gpu_ms := 0.0
var _hud_clock := 0.0
var _profile_clock := 0.0
var _times: Array[float] = []
var _shot := 0
var _frames := 0
var _frame_clock := 0.0
var _worst := 0.0
var _last_frame := 0
var _cpu := 0.0
var _draw_cpu := 0.0


# ---- ganchos de cada cena -----------------------------------------------------------------

## A cena já está na árvore; `args` e `hud` existem.
func _demo_ready() -> void:
	pass


func _demo_process(_delta: float) -> void:
	pass


## Tecla apertada; devolva true se tratou.
func _demo_key(_key: Key) -> bool:
	return false


## Atalhos da cena: [[tecla, texto], ...]
func _demo_hints() -> Array:
	return []


## Linha de situação do painel, já traduzida (tr); lida a cada quadro.
func _demo_status() -> String:
	return ""


# ---- partida --------------------------------------------------------------------------------

func _ready() -> void:
	args = SceneCatalog.args()
	Idioma.ensure()
	Janela.fit(get_window())
	EntradaSimulada.start(self, args)
	auto = args.has("auto")
	# sem --q vale a qualidade escolhida no menu
	match str(args.get("q", "")):
		"potato", "low":
			AnyFireServer.quality = AnyFireServer.Quality.LOW
		"medium":
			AnyFireServer.quality = AnyFireServer.Quality.MEDIUM
		"high":
			AnyFireServer.quality = AnyFireServer.Quality.HIGH
		"ultra", "inferno", "cataclysm", "cataclismo":
			AnyFireServer.quality = AnyFireServer.Quality.ULTRA
	AnyFireServer.time_scale = float(args.get("slow", "1"))
	AnyFireServer.max_volumes = 6
	var refresh := DisplayServer.screen_get_refresh_rate()
	Engine.max_fps = roundi(refresh) if refresh > 1.0 else 60
	var vp := get_viewport()
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA
	vp.use_debanding = true
	_layer = CanvasLayer.new()
	add_child(_layer)
	hud = DemoHud.new()
	_layer.add_child(hud)
	var hints := _demo_hints()
	hints.append_array([["Tab", "next scene"], ["H", "hide"], ["Esc", "menu"]])
	hud.setup(title, text, hints)
	_layer.visible = str(args.get("hud", "1")) != "0"
	for t in str(args.get("shot-times", args.get("shot-after", "6") if args.has("shot") else "")).split(",", false):
		_times.append(float(t))
	RenderingServer.viewport_set_measure_render_time(vp.get_viewport_rid(), true)
	_demo_ready()
	if args.has("sombras"):
		AnyFireServer.max_shadows = int(args.sombras)
	var filter := SHADOW_FILTER[mini(AnyFireServer.quality, AnyFireServer.Quality.MEDIUM) if many_fires else AnyFireServer.quality]
	if args.has("filtro"):
		filter = int(args.filtro) as RenderingServer.ShadowQuality
	RenderingServer.positional_soft_shadow_filter_set_quality(filter)
	if args.has("cam"):
		var c := str(args.cam).split_floats(",")
		if c.size() == 6:
			camera.place(Vector3(c[0], c[1], c[2]), Vector3(c[3], c[4], c[5]))
	print("AnyFire: cena %s · qualidade %s · GPU %s" % [id, AnyFireServer.Quality.keys()[AnyFireServer.quality], RenderingServer.get_video_adapter_name()])


func _exit_tree() -> void:
	AnyFireServer.time_scale = 1.0
	AnyFireServer.wind = Vector3.ZERO
	RenderingServer.positional_soft_shadow_filter_set_quality(ProjectSettings.get_setting("rendering/lights_and_shadows/positional_shadow/soft_shadow_filter_quality"))


func _input(event: InputEvent) -> void:
	if event is InputEventMouse:
		mouse = (event as InputEventMouse).position


func go(path: String) -> void:
	get_tree().change_scene_to_file.call_deferred(path)


func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	if _demo_key(k.physical_keycode):
		get_viewport().set_input_as_handled()
		return
	match k.physical_keycode:
		KEY_ESCAPE:
			go(SceneCatalog.MENU)
		KEY_TAB:
			go(SceneCatalog.next_path(id, -1 if k.shift_pressed else 1))
		KEY_H:
			_layer.visible = not _layer.visible
		KEY_F11:
			Janela.toggle_fullscreen(get_window())


func _process(delta: float) -> void:
	clock += delta
	if camera.has_method("update"):
		camera.call("update", delta, clock)
	_demo_process(delta)
	hud.set_status(_demo_status())
	# tempo de relógio: o delta encolhe com a câmera lenta e o Godot o limita a ~140 ms
	var now := Time.get_ticks_usec()
	_measure((now - _last_frame) / 1e6 if _last_frame > 0 else delta)
	_last_frame = now
	if _shot < _times.size() and clock >= _times[_shot]:
		var path := str(args.get("shot", "user://shot.png"))
		if args.has("shot-times"):
			path = path.get_basename() + "_%05.1f.png" % _times[_shot]
		get_viewport().get_texture().get_image().save_png(path)
		print("SHOT %s" % path)
		_shot += 1
		if _shot == _times.size() and args.has("quit-after-shot"):
			get_tree().quit()
	if args.has("quit-after") and clock > float(args["quit-after"]):
		get_tree().quit()


func _measure(delta: float) -> void:
	if args.has("sem"):
		var off := str(args.sem)
		if off.contains("sombra"):
			AnyFireServer.max_shadows = 0
		for f in AnyFireServer.get_instance(self).fires():
			if off.contains("luz"):
				f.light_scale = 0.0
			if off.contains("fagulha"):
				f.sparks_enabled = false
			if off.contains("volume") and f._box != null:
				f._box.transparency = 0.0
				f._box.layers = 0
	if args.has("lentos") and delta * 1000.0 > float(args.lentos) and clock > 0.5:
		var v := get_viewport().get_viewport_rid()
		print("LENTO t=%.2f quadro=%.0f ms · addon %.1f · desenho cpu %.1f · cena gpu %.1f · fogo gpu %.1f · processo %.1f · fisica %.1f" % [clock, delta * 1000.0,
			AnyFireServer.get_instance(self).cpu_ms, RenderingServer.viewport_get_measured_render_time_cpu(v) + RenderingServer.get_frame_setup_time_cpu(),
			RenderingServer.viewport_get_measured_render_time_gpu(v), _gpu_ms, Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0])
	_frames += 1
	_frame_clock += delta
	_cpu += AnyFireServer.get_instance(self).cpu_ms
	_draw_cpu += RenderingServer.viewport_get_measured_render_time_cpu(get_viewport().get_viewport_rid()) + RenderingServer.get_frame_setup_time_cpu()
	if clock > 2.0:
		_worst = maxf(_worst, delta)
	var rd := RenderingServer.get_rendering_device()
	if rd != null:
		var sum := 0.0
		for i in rd.get_captured_timestamps_count() - 1:
			var n := rd.get_captured_timestamp_name(i)
			if n.begins_with("anyfire:") and not n.ends_with("_end"):
				sum += (rd.get_captured_timestamp_gpu_time(i + 1) - rd.get_captured_timestamp_gpu_time(i)) / 1e6
		_gpu_ms = lerpf(_gpu_ms, sum, 0.06)
	_hud_clock += delta
	if _hud_clock > 0.4:
		var fps := _frames / maxf(_frame_clock, 1e-4)
		var r := AnyFireServer.get_instance(self).report()
		if rd != null:
			hud.set_stats(roundi(fps), "\n".join([
				tr("fire: %s ms of GPU per frame") % Idioma.num(_gpu_ms),
				tr("fires: %d · 3D: %d (%s M cells) · 2D: %d") % [r.fires, r.volumes, Idioma.num(r.cells / 1e6), r.cards],
				tr("%s quality") % tr(QUALITY[AnyFireServer.quality]) + " · " + RenderingServer.get_video_adapter_name()]))
		else:
			hud.set_stats(roundi(fps), "\n".join([
				tr("no compute shaders in this renderer:"),
				tr("flames drawn from noise, not simulated"),
				RenderingServer.get_video_adapter_name()]))
		if args.has("profile"):
			_profile_clock += _hud_clock
			if _profile_clock >= float(args.profile):
				_profile_clock = 0.0
				print("PERF t=%.1f fps=%.1f pior=%.0f ms cena=%.1f ms fogo=%.2f ms cpu=%.2f+%.2f+%.2f ms fogos=%d volumes=%d celulas=%.2fM cartoes=%d mem=%.0f MB" % [
					clock, fps, _worst * 1000.0, RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid()), _gpu_ms,
					_cpu / _frames, _draw_cpu / _frames, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, r.fires, r.volumes, r.cells / 1e6, r.cards, r.megabytes])
				_worst = 0.0
		_hud_clock = 0.0
		_frames = 0
		_frame_clock = 0.0
		_cpu = 0.0
		_draw_cpu = 0.0


# ---- ajudas para as cenas ---------------------------------------------------------------------

## O que está sob o cursor (dicionário do intersect_ray, vazio se nada).
func pick(at: Vector2 = Vector2.INF) -> Dictionary:
	var p := at if at != Vector2.INF else (mouse if mouse != Vector2.INF else get_viewport().get_mouse_position())
	var from := camera.project_ray_origin(p)
	var q := PhysicsRayQueryParameters3D.create(from, from + camera.project_ray_normal(p) * 200.0)
	return get_world_3d().direct_space_state.intersect_ray(q)


## Colisão exata (triângulos) nos modelos, para mirar e clicar. Feita ao abrir a cena, para não
## pesar no arquivo dela.
static func make_clickable(root: Node) -> void:
	for m: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if m.mesh != null:
			m.create_trimesh_collision()


## O AnyFireBurnable dentro de um nó (ou acima dele).
static func burnable_of(node: Node) -> AnyFireBurnable:
	var n := node
	while n != null:
		for c in n.get_children():
			if c is AnyFireBurnable:
				return c
		n = n.get_parent()
		if n is FireDemo:
			return null
	return null
