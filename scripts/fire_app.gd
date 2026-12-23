class_name FireApp
extends Node3D
## Base das cenas com fogo simulado: `scenes/main.tscn` (o dragão, `main.gd`) e
## `scenes/corredor.tscn` (o corredor do castelo, `scene/corridor.gd`). Cuida do que as duas
## têm em comum: argumentos de linha de comando, preset, GPU, simulação, raymarch, HUD,
## painel de ajustes, medição e screenshots. Cada cena completa com os ganchos `_scene_*`.
##
## A cena raiz precisa ter os nós Camera, WorldEnvironment, StudioKey e HUD.
##
## Argumentos (depois de `--`):
##   --q=<preset>          potato | low | medium | high | ultra | inferno
##   --cena=<nome>         cena da partida: dragao | corredor, ou uma do AnyFire (SceneCatalog); Tab troca, Esc volta ao menu
##   --tochas=<n>          no corredor: quantas tochas acesas (as n primeiras de Tochas; padrão todas)
##   --luz=<ganho>         no corredor: brilho das luzes das tochas (padrão 1)
##   --luz-segue=<m>       no corredor: só a luz das tochas a menos de m metros da câmera anda com a chama
##   --ssil=0              no corredor: sem luz indireta em espaço de tela (para medir)
##   --nevoa=<densidade>   no corredor: poeira no ar iluminada pelas tochas (névoa volumétrica; 0 desliga)
##   --autofire=<s>        começa a cuspir fogo aos s segundos (e não para)
##   --fire-for=<s>        com --autofire: solta depois de s segundos de fogo
##   --cam=<nome>          front | side | rock | alvo | atras | perfil | boneco | top | cinema
##                         no corredor: corredor | tocha | fundo | perto | cinema | grade
##   --alvo=<nome>         corpo que queima na partida: rocha | tora | escudo | boneco (tecla T troca)
##   --giro=<graus>        giro inicial do alvo que gira (o boneco: 0 de frente, 90 de lado)
##   --giro-vel=<graus/s>  gira o alvo sozinho (teste); Q e E giram na mão
##   --eventos             o receptor do fogo do alvo (o boneco) imprime cada evento (atingido, faixa, aceso)
##   --studio              liga a luz de estúdio
##   --hud=0               esconde o HUD
##   --shot=<png>          grava um screenshot; --shot-after=<s> (padrão 6); --quit-after-shot
##   --shot-times=t1,t2,...  com --shot: grava um screenshot em cada instante (<png>_<t>.png)
##   --solver=mac|colocada   grade da velocidade: escalonada (faces) ou colocada (centro, original)
##   --gasvel=faces|centro   (só MAC) de onde o gás lê a velocidade: faces (fiel) ou centro (barato)
##   --jacobi=<n>            troca o número de iterações do solver de pressão (para comparar)
##   --maccormack=0          advecção do gás semi-Lagrangiana simples, sem a correção MacCormack
##   --steps=<n>             passos do raymarch por pixel (padrão: o do preset)
##   --look=chave=valor[,..] muda a aparência do volume (FireVolumeEffect.look) na partida
##   --gi=<ganho>            luz do fogo nos materiais (dragão, pedra, chão; padrão 2,2; 0 desliga)
##   --diag                  com --profile: imprime também a divergência antes/depois da projeção
##   --profile=<s>         imprime fps, passos/s e tempo de GPU por etapa a cada s segundos
##   --quit-after=<s>      fecha sozinho
##   --vsync=<0..3>        modo de vsync · --max-fps=<n> limite de quadros
## Só para teste automático:
##   --switch-to=<preset> --switch-after=<s>   troca de preset em execução
##   --window=<LxA> --window-after=<s>         redimensiona a janela
##   --reset-after=<s>                         recomeça o corpo (tecla R)
##   --next-after=<s>                          troca para o próximo corpo (tecla T)
##   --cena-after=<s>                          troca de cena (tecla Tab), uma vez
##   --set=chave=valor[,chave=valor]            muda parâmetros do solver (FireSim.u) na partida
##   --tonemap=aces|agx      curva de tone mapping (padrão agx)
##   --auto-exposure=<0..1>  adaptação do olho (padrão 1; 0 = exposição fixa)
##   --lens=0                desliga o modelo de lente (aberração, risco, cor da fuligem, espalhamento)
##   --fullscreen            tela cheia (F11 alterna)
##   --rt=0                                    desliga a sombra por ray tracing (para comparar)
##   --input=<roteiro>                         mouse e teclas simulados (ver EntradaSimulada)
##   --no-dragon --no-embers --no-rock --no-volume --no-sim   desliga um sistema (para isolar um problema)

const SIM_DT := FireConfig.SIM_DT

## OrbitCamera (dragão) ou FreeCamera (corredor): as duas têm place(), update(), cinematic.
@onready var camera = $Camera
@onready var world_environment: WorldEnvironment = $WorldEnvironment
@onready var studio_key: DirectionalLight3D = $StudioKey
@onready var hud_layer: CanvasLayer = $HUD

## Nome da cena (`id` em SceneCatalog); a subclasse define em _init.
var scene := "dragao"
var args: Dictionary = {}
var quality: Dictionary
var kit: GpuKit
var sim: FireSim
var rt: RtScene
var volume: FireVolumeEffect
var world: WorldEnv
var body: Burnable
var body_key := ""
var bodies := {}
var hud: Hud

var firing := false
var studio := false
var sim_time := 0.0

var _acc := 0.0
var _frame := 0
var _clock := 0.0
var _booted := false

# medição
var fps := 0.0
var sim_rate := 0.0
var _fps_frames := 0
var _fps_time := 0.0
var _sim_steps := 0
var _profile_every := 0.0
var _profile_clock := 0.0
var _shot_done := false
var _shot_times: Array[float] = []
var _shot_index := 0
var _shot_busy := false
var _cpu_sim_ms := 0.0
var _gi_gain := 2.2
var _dbg_process_ms := 0.0
var _dbg_t0 := 0


# ---- ganchos de cada cena ----------------------------------------------------

## Ajusta o preset antes de criar a simulação (o corredor divide a grade em blocos).
func _scene_quality(q: Dictionary) -> Dictionary:
	return q


## Esta cena usa a sombra do fogo por ray tracing?
func _scene_uses_rt() -> bool:
	return true


## Ganho padrão da luz do fogo nos materiais (fire_gi).
func _scene_default_gi() -> float:
	return 2.2


## Céu, luzes de ambiente e pós-processamento (WorldEnv).
func _scene_build_world() -> void:
	pass


## Monta o que queima e o resto da cena; a simulação e o raymarch já existem.
func _scene_build() -> void:
	pass


## Antes dos passos de simulação deste frame.
func _scene_process_early(_real_dt: float) -> void:
	pass


## Um passo de simulação (sempre 1/60 s): fontes do corpo e sim.step.
func _scene_step() -> void:
	pass


## Depois dos passos (ainda antes de sim.relight).
func _scene_after_steps(_steps: int) -> void:
	pass


## Depois da simulação, uma vez por frame: luzes, partículas.
func _scene_process(_real_dt: float, _steps: int) -> void:
	pass


## Seções do painel de ajustes só desta cena.
func _scene_panel() -> void:
	pass


## Linhas extras do --profile.
func _scene_profile() -> void:
	pass


## Posição de câmera pelo nome (--cam=).
func _apply_camera_arg(_cam_name: String) -> void:
	pass


## Tecla R.
func _reset_body() -> void:
	body.reset()


## Tecla T (só o dragão troca de alvo).
func _next_body() -> void:
	pass


# ---- partida -----------------------------------------------------------------

func _ready() -> void:
	args = _parse_args()
	if _redirect_to_requested_scene():
		return
	Idioma.ensure()
	Janela.fit(get_window(), Janela.LAB_PIXELS)
	EntradaSimulada.start(self, args)
	quality = FireConfig.resolve(FireConfig.requested if FireConfig.requested != "" else str(args.get("q", "")))
	if args.has("solver"):
		quality["solver"] = "colocada" if str(args.solver) == "colocada" else "mac"
	if args.has("gasvel"):
		quality["gas_velocity"] = "centro" if str(args.gasvel) == "centro" else "faces"
	if args.has("jacobi"):
		quality["jacobi"] = maxi(2, int(args.jacobi) & ~1)
	if str(args.get("maccormack", "1")) == "0":
		quality["mac"] = false
	if args.has("steps"):
		quality["steps"] = maxi(4, int(args.steps))
		quality["steps_forced"] = true
	quality = _scene_quality(quality)

	# o HUD entra primeiro, com a tela de abertura, enquanto os shaders compilam
	hud = Hud.new()
	hud.scene = scene
	hud_layer.add_child(hud)
	var grid: Vector3i = quality.grid
	hud.setup(quality, grid, grid.x * grid.y * grid.z, RenderingServer.get_video_adapter_name())
	hud.quality_selected.connect(_on_quality_selected)
	await get_tree().process_frame
	await get_tree().process_frame
	_profile_every = float(args.get("profile", 0.0))
	if args.has("vsync"):
		DisplayServer.window_set_vsync_mode(int(args.vsync) as DisplayServer.VSyncMode)
	# O projeto usa vsync "mailbox" (project.godot): com o vsync comum (FIFO) alguns
	# notebooks derrubam o clock da GPU e o fogo cai para 10 fps. Para não renderizar
	# quadros à toa nos presets leves, o limite é a taxa do monitor.
	var refresh := DisplayServer.screen_get_refresh_rate()
	Engine.max_fps = int(args["max-fps"]) if args.has("max-fps") else (roundi(refresh) if refresh > 1.0 else 60)

	kit = GpuKit.new()
	if not kit.ok:
		return
	var t0 := Time.get_ticks_msec()
	# ray tracing por hardware (opcional: --rt=0 desliga; sem suporte, segue sem sombra do fogo)
	rt = RtScene.new(kit)
	if str(args.get("rt", "1")) == "0" or not _scene_uses_rt():
		rt.supported = false
	sim = FireSim.new(kit, quality, rt)
	if not sim.ready:
		push_error("AnyFire: a simulação não iniciou (veja os erros de shader acima).")
		return

	# texturas da simulação para os materiais (uniforms globais de shader)
	RenderingServer.global_shader_parameter_set(&"fire_light_near", sim.light_texture.get_rid())
	RenderingServer.global_shader_parameter_set(&"fire_light_far", sim.light_far_texture.get_rid())
	RenderingServer.global_shader_parameter_set(&"fire_noise", sim.noise_texture.get_rid())
	RenderingServer.global_shader_parameter_set(&"fire_lut", sim.lut_texture.get_rid())
	RenderingServer.global_shader_parameter_set(&"fire_light_vis", sim.vis_texture.get_rid())
	RenderingServer.global_shader_parameter_set(&"fire_rt_strength", sim.rt_strength)
	_gi_gain = float(args.get("gi", _scene_default_gi()))
	RenderingServer.global_shader_parameter_set(&"fire_gi_gain", _gi_gain)
	RenderingServer.global_shader_parameter_set(&"fire_studio", 0.0)
	RenderingServer.global_shader_parameter_set(&"fire_breath", 0.0)

	world = WorldEnv.new()
	world.tonemapper = str(args.get("tonemap", "agx"))
	world.auto_exposure = float(args.get("auto-exposure", 1.0))
	world.agx_exposure = float(args.get("agx-exposure", world.agx_exposure))
	world.agx_contrast = float(args.get("agx-contrast", world.agx_contrast))
	_scene_build_world()
	world.setup_camera(camera)
	if args.has("fullscreen"):
		get_window().mode = Window.MODE_EXCLUSIVE_FULLSCREEN

	volume = FireVolumeEffect.new()
	volume.setup(sim, quality)
	volume.cam_near = camera.near
	volume.cam_far = camera.far
	if str(args.get("lens", "1")) == "0":
		volume.lens = {"chroma": 0.0, "streak": 0.0, "soot_tint": 0.0, "phase_g": 0.0}
	var compositor := Compositor.new()
	compositor.compositor_effects = [volume]
	if not args.has("no-volume"):
		camera.compositor = compositor

	_scene_build()

	for pair in str(args.get("look", "")).split(",", false):
		var lv := pair.split("=")
		if lv.size() == 2 and volume.look.has(lv[0]):
			volume.look[lv[0]] = float(lv[1])
		else:
			push_warning("--look: parâmetro desconhecido: " + pair)
	for pair in str(args.get("set", "")).split(",", false):
		var kv := pair.split("=")
		if kv.size() == 2 and sim.u.has(kv[0]):
			sim.u[kv[0]] = float(kv[1])
		elif kv.size() == 2 and kv[0] in ["body_scale", "noise_freq", "noise_rate"]:
			sim.set(kv[0], float(kv[1]))
		else:
			push_warning("--set: parâmetro desconhecido: " + pair)

	_apply_camera_arg(str(args.get("cam", "")))
	if args.has("studio"):
		_set_studio(true)
	if str(args.get("hud", "1")) == "0":
		hud_layer.visible = false
	_build_panel()
	if args.has("panel"):
		hud.toggle_panel()

	print("AnyFire: cena %s · preset %s%s · grade %dx%dx%d (%.1f M voxels) · solver %s · GPU %s · ray tracing %s · shaders em %d ms" % [
		scene, quality.name, " (auto)" if quality.auto else "", sim.grid.x, sim.grid.y, sim.grid.z, sim.cells / 1e6, sim.solver,
		RenderingServer.get_video_adapter_name(), ("ligado (%d malhas)" % rt.items.size()) if rt.supported else "desligado",
		Time.get_ticks_msec() - t0])
	_booted = true


## --cena na partida: se o arquivo aberto não é a cena pedida, troca antes de montar qualquer
## coisa. Vale só na primeira cena da execução (depois a tecla Tab manda).
func _redirect_to_requested_scene() -> bool:
	if FireConfig.scene_chosen:
		return false
	FireConfig.scene_chosen = true
	var wanted := str(args.get("cena", scene))
	if wanted == scene:
		return false
	var found := SceneCatalog.find(wanted)
	if found.is_empty():
		push_warning("--cena: cena desconhecida: " + wanted)
		return false
	get_tree().change_scene_to_file.call_deferred(found.path)
	return true


func _exit_tree() -> void:
	_booted = false
	set_process(false)
	if camera != null:
		camera.compositor = null
	if volume != null:
		volume.dispose()
	for key: StringName in [&"fire_light_near", &"fire_light_far", &"fire_light_vis", &"fire_noise", &"fire_lut"]:
		RenderingServer.global_shader_parameter_set(key, RID())
	_scene_dispose()
	# os materiais guardam Texture*RD: solte-as antes de liberar as texturas do RD
	for b: Burnable in bodies.values():
		b.dispose()
	if sim != null:
		sim.dispose()
		sim = null
	if kit != null:
		kit.free_all()


## Solta o que a cena guarda de textura do RD (antes de liberar a simulação).
func _scene_dispose() -> void:
	pass


## Tecla Tab: a próxima cena (outro arquivo .tscn; a árvore é trocada inteira).
func _next_scene() -> void:
	_booted = false
	get_tree().change_scene_to_file.call_deferred(SceneCatalog.next_path(scene))


func _on_quality_selected(preset: String) -> void:
	if preset == quality.name:
		return
	FireConfig.requested = preset
	_booted = false
	get_tree().reload_current_scene.call_deferred()


## Painel de ajustes (tecla G): fluido, aparência do gás e cena.
func _build_panel() -> void:
	var env := world.environment
	hud.panel.add_section("Fluid", TunablesPanel.items_for(sim.u, FireSim.TUNABLES))
	hud.panel.add_section("Gas look", TunablesPanel.items_for(volume.look, FireVolumeEffect.TUNABLES))
	_scene_panel()
	var lens_items := TunablesPanel.items_for(volume.lens, FireVolumeEffect.LENS_TUNABLES)
	lens_items.append_array([
		{"label": "tone mapping (0 ACES · 1 AgX)", "lo": 0.0, "hi": 1.0,
			"getter": func() -> float: return 1.0 if world.tonemapper == "agx" else 0.0,
			"setter": func(v: float) -> void: world.set_tonemapper("agx" if v >= 0.5 else "aces")},
		{"label": "auto exposure", "lo": 0.0, "hi": 1.0,
			"getter": func() -> float: return world.auto_exposure,
			"setter": func(v: float) -> void: world.set_auto_exposure(v)},
	])
	hud.panel.add_section("Lens and colour", lens_items)
	hud.panel.add_section("Scene", [
		{"label": "fire light on the scene", "lo": 0.0, "hi": 8.0,
			"getter": func() -> float: return _gi_gain,
			"setter": func(v: float) -> void:
				_gi_gain = v
				RenderingServer.global_shader_parameter_set(&"fire_gi_gain", v)},
		{"label": "fire shadows (ray tracing)", "lo": 0.0, "hi": 1.0,
			"getter": func() -> float: return sim.rt_strength,
			"setter": func(v: float) -> void:
				sim.rt_strength = v if rt.supported else 0.0
				RenderingServer.global_shader_parameter_set(&"fire_rt_strength", sim.rt_strength)},
		{"label": "exposure", "lo": 0.2, "hi": 3.0,
			"getter": func() -> float: return env.tonemap_exposure * 0.6 * 1.8,
			"setter": func(v: float) -> void: env.tonemap_exposure = v / 0.6 / 1.8},
		{"label": "heat haze", "lo": 0.0, "hi": 0.05,
			"getter": func() -> float: return volume.post.haze,
			"setter": func(v: float) -> void: volume.post.haze = v},
		{"label": "bloom", "lo": 0.0, "hi": 2.0,
			"getter": func() -> float: return env.glow_intensity,
			"setter": func(v: float) -> void: env.glow_intensity = v},
		{"label": "bloom threshold", "lo": 0.0, "hi": 3.0,
			"getter": func() -> float: return env.glow_hdr_threshold,
			"setter": func(v: float) -> void: env.glow_hdr_threshold = v},
	])


func _parse_args() -> Dictionary:
	var out := {}
	for a in OS.get_cmdline_user_args():
		if not a.begins_with("--"):
			continue
		var text := a.substr(2)
		var eq := text.find("=")
		if eq < 0:
			out[text] = "1"
		else:
			out[text.substr(0, eq)] = text.substr(eq + 1)
	return out


func _set_studio(on: bool) -> void:
	studio = on
	studio_key.visible = on
	RenderingServer.global_shader_parameter_set(&"fire_studio", 1.0 if on else 0.0)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and not (event as InputEventKey).echo and (event as InputEventKey).pressed:
		match (event as InputEventKey).physical_keycode:
			KEY_TAB:
				_next_scene()
			KEY_C:
				camera.cinematic = not camera.cinematic
			KEY_L:
				_set_studio(not studio)
			KEY_R:
				_reset_body()
			KEY_T:
				_next_body()
			KEY_G:
				hud.toggle_panel()
			KEY_H:
				hud.toggle_hidden()
			KEY_F11:
				Janela.toggle_fullscreen(get_window())
			KEY_ESCAPE:
				_booted = false
				get_tree().change_scene_to_file.call_deferred(SceneCatalog.MENU)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and not args.has("autofire"):
		firing = false


# ---- laço ----------------------------------------------------------------------

func _process(delta: float) -> void:
	if not _booted:
		return
	_dbg_t0 = Time.get_ticks_usec()
	var raw_dt := delta
	var real_dt := minf(raw_dt, 0.1)
	_clock += raw_dt
	_auto_inputs()
	if not _booted:
		return

	_scene_process_early(real_dt)

	# no máximo um passo por frame: se a GPU não segura 60 fps, o fogo anda em câmera
	# lenta em vez de dobrar o custo e derrubar o fps de vez. Um segundo passo só
	# cobre um soluço isolado (frame de menos de 22 ms com tempo acumulado).
	_acc = minf(_acc + real_dt, SIM_DT * 3.0)
	var steps := 0
	var max_steps := 2 if raw_dt < 0.022 else 1
	var cpu0 := Time.get_ticks_usec()
	while _acc >= SIM_DT * 0.9 and steps < max_steps and not args.has("no-sim"):
		_scene_step()
		sim_time += SIM_DT
		_sim_steps += 1
		_acc -= SIM_DT
		steps += 1
	if steps > 0:
		_scene_after_steps(steps)
		RenderingServer.call_on_render_thread(sim.relight)
	_cpu_sim_ms = lerpf(_cpu_sim_ms, (Time.get_ticks_usec() - cpu0) / 1000.0, 0.1)

	RenderingServer.global_shader_parameter_set(&"fire_time", sim_time)
	_scene_process(real_dt, steps)

	camera.update(real_dt, sim_time)
	volume.post_time = fmod(sim_time, 100.0)
	_frame += 1

	hud.fade_boot(raw_dt)
	hud.set_firing(firing)
	hud.set_body_state(1.0 - body.melted, body.peak_celsius())
	hud.set_done(body.done, raw_dt)

	_measure(raw_dt)
	_dbg_process_ms = (Time.get_ticks_usec() - _dbg_t0) / 1000.0
	_auto_shot()


func _auto_inputs() -> void:
	if args.has("autofire"):
		var start := float(args.autofire)
		var hold := float(args.get("fire-for", 1e9))
		firing = _clock >= start and _clock < start + hold
	if args.has("quit-after") and _clock >= float(args["quit-after"]):
		get_tree().quit()
	if args.has("window") and _clock >= float(args.get("window-after", 3.0)):
		var parts := str(args.window).split("x")
		args.erase("window")
		get_window().size = Vector2i(int(parts[0]), int(parts[1]))
	if args.has("reset-after") and _clock >= float(args["reset-after"]):
		args.erase("reset-after")
		_reset_body()
	if args.has("next-after") and _clock >= float(args["next-after"]):
		args.erase("next-after")
		_next_body()
	if args.has("cena-after") and _clock >= float(args["cena-after"]) and not FireConfig.scene_switched:
		FireConfig.scene_switched = true
		_next_scene()
		return
	if args.has("switch-to") and _clock >= float(args.get("switch-after", 4.0)) and FireConfig.requested == "":
		_on_quality_selected(str(args["switch-to"]))


func _measure(dt: float) -> void:
	_fps_frames += 1
	_fps_time += dt
	if _fps_time >= 0.5:
		fps = _fps_frames / _fps_time
		sim_rate = _sim_steps / _fps_time
		_fps_frames = 0
		_fps_time = 0.0
		_sim_steps = 0
		hud.set_stats(fps, sim_rate)
	if _profile_every > 0.0:
		if dt > 0.05 and _clock > 0.5:
			print("HITCH t=%.2fs quadro de %.0f ms (o _process anterior levou %.1f ms)" % [_clock, dt * 1000.0, _dbg_process_ms])
		_profile_clock += dt
		if _profile_clock >= _profile_every:
			_profile_clock = 0.0
			print("PERF t=%.1fs fps=%.1f sim=%.1f Hz frame=%.2f ms volume=%dx%d | %s" % [
				_clock, fps, sim_rate, 1000.0 / maxf(fps, 0.001), volume.volume_size.x, volume.volume_size.y, _gpu_times()])
			if args.has("diag"):
				var d := sim.measure_divergence()
				print("DIAG divergência RMS antes=%.3f depois=%.3f 1/s (sobra %.1f%%) · resíduo do Jacobi %.3f (%.1f%%) · %d células livres · %d iterações" % [
					d.before, d.after, 100.0 * d.after / maxf(d.before, 1e-9), d.solver, 100.0 * d.solver / maxf(d.before, 1e-9), d.cells, int(quality.jacobi)])
				var bv := sim.measure_body()
				print("DIAG corpo: voxels dentro=%d perto da pele=%d vazios=%d queimando=%d · distância %.3f a %.3f m · caixa %s + %s" % [
					bv.inside, bv.near, bv.empty, bv.burning, bv.min, bv.max, body.volume_min, body.volume_size])
			_scene_profile()
			print("ALVO %s consumido=%.3f calor médio=%.3f pico=%.3f (%d °C) aceso=%.3f fumaça=%.2f brilho=%.2f" % [
				body_key, body.melted, body.avg_heat, body.peak_heat, roundi(body.peak_celsius()), body.burning, body.smoke, body.glow])


## Tempo de GPU (ms) entre marcas consecutivas do último frame capturado.
## As marcas "fire:*" são nossas; as outras são do próprio Godot.
func _gpu_times() -> String:
	var rd := kit.rd
	var count := rd.get_captured_timestamps_count()
	var parts := PackedStringArray()
	for i in count - 1:
		var ms := float(rd.get_captured_timestamp_gpu_time(i + 1) - rd.get_captured_timestamp_gpu_time(i)) / 1e6
		var cpu := float(rd.get_captured_timestamp_cpu_time(i + 1) - rd.get_captured_timestamp_cpu_time(i)) / 1e3
		if ms >= 0.3 or cpu >= 0.3:
			parts.append("%s %.1f(cpu %.1f)" % [rd.get_captured_timestamp_name(i), ms, cpu])
	parts.append("cpu_sim %.1f" % _cpu_sim_ms)
	parts.append("process %.1f" % (Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0))
	return " · ".join(parts)


func _auto_shot() -> void:
	if _shot_done or not args.has("shot"):
		return
	if args.has("shot-times"):
		_auto_shot_series()
		return
	if _clock < float(args.get("shot-after", 6.0)):
		return
	_shot_done = true
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := str(args.shot)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err := image.save_png(path)
	print("SHOT %s (%dx%d) err=%d fps=%.1f sim=%.1f Hz" % [path, image.get_width(), image.get_height(), err, fps, sim_rate])
	if args.has("quit-after-shot"):
		get_tree().quit()


## Série de screenshots numa execução só (para acompanhar a simulação no tempo).
func _auto_shot_series() -> void:
	if _shot_times.is_empty():
		for t in str(args["shot-times"]).split(",", false):
			_shot_times.append(float(t))
	if _shot_busy or _shot_index >= _shot_times.size() or _clock < _shot_times[_shot_index]:
		return
	_shot_busy = true
	var stamp := _shot_times[_shot_index]
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := "%s_%05.1f.png" % [str(args.shot).get_basename(), stamp]
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	image.save_png(path)
	print("SHOT %s fps=%.1f sim=%.1f Hz derretida=%.2f" % [path.get_file(), fps, sim_rate, body.melted])
	_shot_index += 1
	_shot_busy = false
	if _shot_index >= _shot_times.size():
		_shot_done = true
		if args.has("quit-after-shot"):
			get_tree().quit()
