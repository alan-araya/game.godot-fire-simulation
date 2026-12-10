extends Node3D
## Cena, laço principal, entrada e argumentos de linha de comando.
##
## Argumentos (depois de `--`):
##   --q=<preset>          potato | low | medium | high | ultra | inferno
##   --autofire=<s>        começa a cuspir fogo aos s segundos (e não para)
##   --fire-for=<s>        com --autofire: solta depois de s segundos de fogo
##   --cam=<nome>          front | side | rock | alvo | top | cinema
##   --alvo=<nome>         corpo que queima na partida: rocha | tora | escudo (tecla T troca)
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
##   --set=chave=valor[,chave=valor]            muda parâmetros do solver (FireSim.u) na partida
##   --tonemap=aces|agx      curva de tone mapping (padrão agx)
##   --auto-exposure=<0..1>  adaptação do olho (padrão 1; 0 = exposição fixa)
##   --lens=0                desliga o modelo de lente (aberração, risco, cor da fuligem, espalhamento)
##   --fullscreen            tela cheia (F11 alterna)
##   --rt=0                                    desliga a sombra por ray tracing (para comparar)
##   --no-dragon --no-embers --no-rock --no-volume --no-sim   desliga um sistema (para isolar um problema)

const SIM_DT := FireConfig.SIM_DT
## Corpos que queimam, na ordem da tecla T. Cada um é um prefab (Burnable + modelo +
## BurnableMaterial) carregado na primeira vez que é escolhido.
const BURNABLES := {
	"rocha": "res://scenes/burnables/rocha.tscn",
	"tora": "res://scenes/burnables/tora.tscn",
	"escudo": "res://scenes/burnables/escudo.tscn",
}

@onready var camera: OrbitCamera = $Camera
@onready var world_environment: WorldEnvironment = $WorldEnvironment
@onready var moon: DirectionalLight3D = $Moon
@onready var impact_light: OmniLight3D = $ImpactLight
@onready var jet_light: OmniLight3D = $JetLight
@onready var studio_key: DirectionalLight3D = $StudioKey
@onready var hud_layer: CanvasLayer = $HUD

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
var embers: Embers
var dragon: Dragon
var hud: Hud

var firing := false
var studio := false

# envelope do sopro e estado do jato
var fire_level := 0.0
var fire_mid := 0.0
var impact := 0.0
var jet_front := 0.0
var jet_tail := 0.0
## quanto a garganta "aqueceu" com o sopro: alimenta a fumaça que sai da boca ao parar
var throat_heat := 0.0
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


func _ready() -> void:
	args = _parse_args()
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

	# o HUD entra primeiro, com a tela de abertura, enquanto os shaders compilam
	hud = Hud.new()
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
	if str(args.get("rt", "1")) == "0":
		rt.supported = false
	sim = FireSim.new(kit, quality, rt)
	if not sim.ready:
		push_error("Dracarys: a simulação não iniciou (veja os erros de shader acima).")
		return

	# texturas da simulação para os materiais (uniforms globais de shader)
	RenderingServer.global_shader_parameter_set(&"fire_light_near", sim.light_texture.get_rid())
	RenderingServer.global_shader_parameter_set(&"fire_light_far", sim.light_far_texture.get_rid())
	RenderingServer.global_shader_parameter_set(&"fire_noise", sim.noise_texture.get_rid())
	RenderingServer.global_shader_parameter_set(&"fire_lut", sim.lut_texture.get_rid())
	RenderingServer.global_shader_parameter_set(&"fire_light_vis", sim.vis_texture.get_rid())
	RenderingServer.global_shader_parameter_set(&"fire_rt_strength", sim.rt_strength)
	_gi_gain = float(args.get("gi", 2.2))
	RenderingServer.global_shader_parameter_set(&"fire_gi_gain", _gi_gain)
	RenderingServer.global_shader_parameter_set(&"fire_studio", 0.0)
	RenderingServer.global_shader_parameter_set(&"fire_breath", 0.0)

	world = WorldEnv.new()
	world.tonemapper = str(args.get("tonemap", "agx"))
	world.auto_exposure = float(args.get("auto-exposure", 1.0))
	world.agx_exposure = float(args.get("agx-exposure", world.agx_exposure))
	world.agx_contrast = float(args.get("agx-contrast", world.agx_contrast))
	world.build(self, world_environment, moon, studio_key, quality)
	world.setup_camera(camera)
	if args.has("fullscreen"):
		get_window().mode = Window.MODE_FULLSCREEN
	_setup_lights()

	dragon = Dragon.new()
	add_child(dragon)
	dragon.setup()
	dragon.register_rt(rt)
	dragon.visible = not args.has("no-dragon")

	embers = Embers.new()
	add_child(embers)
	embers.setup(sim, quality)
	embers.visible = not args.has("no-embers")
	_switch_body(str(args.get("alvo", "rocha")))

	volume = FireVolumeEffect.new()
	volume.setup(sim, quality)
	volume.cam_near = camera.near
	volume.cam_far = camera.far
	if str(args.get("lens", "1")) == "0":
		volume.lens = {"chroma": 0.0, "streak": 0.0, "soot_tint": 0.0, "phase_g": 0.0}
	for pair in str(args.get("look", "")).split(",", false):
		var lv := pair.split("=")
		if lv.size() == 2 and volume.look.has(lv[0]):
			volume.look[lv[0]] = float(lv[1])
		else:
			push_warning("--look: parâmetro desconhecido: " + pair)
	var compositor := Compositor.new()
	compositor.compositor_effects = [volume]
	if not args.has("no-volume"):
		camera.compositor = compositor

	for pair in str(args.get("set", "")).split(",", false):
		var kv := pair.split("=")
		if kv.size() == 2 and sim.u.has(kv[0]):
			sim.u[kv[0]] = float(kv[1])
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

	print("Dracarys: preset %s%s · grade %dx%dx%d (%.1f M voxels) · solver %s · GPU %s · ray tracing %s · shaders em %d ms" % [
		quality.name, " (auto)" if quality.auto else "", sim.grid.x, sim.grid.y, sim.grid.z, sim.cells / 1e6, sim.solver,
		RenderingServer.get_video_adapter_name(), ("ligado (%d malhas)" % rt.items.size()) if rt.supported else "desligado",
		Time.get_ticks_msec() - t0])
	_booted = true


func _exit_tree() -> void:
	_booted = false
	set_process(false)
	if camera != null:
		camera.compositor = null
	if volume != null:
		volume.dispose()
	for key: StringName in [&"fire_light_near", &"fire_light_far", &"fire_light_vis", &"fire_noise", &"fire_lut"]:
		RenderingServer.global_shader_parameter_set(key, RID())
	# os materiais guardam Texture*RD: solte-as antes de liberar as texturas do RD
	if embers != null:
		embers.dispose()
	for b: Burnable in bodies.values():
		b.dispose()
	if sim != null:
		sim.dispose()
		sim = null
	if kit != null:
		kit.free_all()


func _on_quality_selected(preset: String) -> void:
	if preset == quality.name:
		return
	FireConfig.requested = preset
	_booted = false
	get_tree().reload_current_scene.call_deferred()


## Painel de ajustes (tecla G): fluido, aparência do gás e cena.
func _build_panel() -> void:
	var env := world.environment
	hud.panel.add_section("Fluido", TunablesPanel.items_for(sim.u, FireSim.TUNABLES))
	hud.panel.add_section("Aparência do gás", TunablesPanel.items_for(volume.look, FireVolumeEffect.TUNABLES))
	hud.panel.add_section("Brasas", [
		{"label": "volume dos emissores", "lo": 0.5, "hi": 2.0,
			"getter": func() -> float: return embers.emitter_volume,
			"setter": func(v: float) -> void: embers.emitter_volume = v},
	])
	var lens_items := TunablesPanel.items_for(volume.lens, FireVolumeEffect.LENS_TUNABLES)
	lens_items.append_array([
		{"label": "tone mapping (0 ACES · 1 AgX)", "lo": 0.0, "hi": 1.0,
			"getter": func() -> float: return 1.0 if world.tonemapper == "agx" else 0.0,
			"setter": func(v: float) -> void: world.set_tonemapper("agx" if v >= 0.5 else "aces")},
		{"label": "exposição automática", "lo": 0.0, "hi": 1.0,
			"getter": func() -> float: return world.auto_exposure,
			"setter": func(v: float) -> void: world.set_auto_exposure(v)},
	])
	hud.panel.add_section("Lente e cor", lens_items)
	hud.panel.add_section("Cena", [
		{"label": "luz do fogo na cena", "lo": 0.0, "hi": 8.0,
			"getter": func() -> float: return _gi_gain,
			"setter": func(v: float) -> void:
				_gi_gain = v
				RenderingServer.global_shader_parameter_set(&"fire_gi_gain", v)},
		{"label": "sombra do fogo (ray tracing)", "lo": 0.0, "hi": 1.0,
			"getter": func() -> float: return sim.rt_strength,
			"setter": func(v: float) -> void:
				sim.rt_strength = v if rt.supported else 0.0
				RenderingServer.global_shader_parameter_set(&"fire_rt_strength", sim.rt_strength)},
		{"label": "exposição", "lo": 0.2, "hi": 3.0,
			"getter": func() -> float: return env.tonemap_exposure * 0.6 * 1.8,
			"setter": func(v: float) -> void: env.tonemap_exposure = v / 0.6 / 1.8},
		{"label": "miragem de calor", "lo": 0.0, "hi": 0.05,
			"getter": func() -> float: return volume.post.haze,
			"setter": func(v: float) -> void: volume.post.haze = v},
		{"label": "bloom", "lo": 0.0, "hi": 2.0,
			"getter": func() -> float: return env.glow_intensity,
			"setter": func(v: float) -> void: env.glow_intensity = v},
		{"label": "bloom limiar", "lo": 0.0, "hi": 3.0,
			"getter": func() -> float: return env.glow_hdr_threshold,
			"setter": func(v: float) -> void: env.glow_hdr_threshold = v},
	])


func _parse_args() -> Dictionary:
	var out := {}
	for a in OS.get_cmdline_user_args():
		if not a.begins_with("--"):
			continue
		var body := a.substr(2)
		var eq := body.find("=")
		if eq < 0:
			out[body] = "1"
		else:
			out[body.substr(0, eq)] = body.substr(eq + 1)
	return out


func _setup_lights() -> void:
	# luzes pontuais do fogo: dão as sombras duras que o volume de luz não dá
	impact_light.light_color = Color("ff7a2a")
	impact_light.light_energy = 0.0
	impact_light.omni_range = 60.0
	impact_light.omni_attenuation = 1.8
	impact_light.shadow_enabled = true
	impact_light.shadow_bias = 0.08
	impact_light.light_specular = 0.6

	jet_light.light_color = Color("ff8a3a")
	jet_light.light_energy = 0.0
	jet_light.omni_range = 40.0
	jet_light.omni_attenuation = 1.8
	jet_light.shadow_enabled = false
	jet_light.light_specular = 0.6


func _apply_camera_arg(cam_name: String) -> void:
	match cam_name:
		"front":
			camera.place(Vector3(8.5, 2.4, 10.5), Vector3(-1.5, 2.6, 0.0))
		"side":
			camera.place(Vector3(-0.5, 3.4, 17.0), Vector3(-1.0, 2.8, 0.0))
		"rock":
			camera.place(Vector3(3.2, 2.0, 8.0), Vector3(2.2, 1.3, 0.0))
		"top":
			camera.place(Vector3(-1.0, 16.0, 9.0), Vector3(-1.0, 1.5, 0.0))
		"alvo":
			# a face do corpo que queima, do lado do dragão
			camera.place(Vector3(-1.2, 2.3, 4.2), Vector3(2.4, 1.3, 0.0))
		"ref":
			camera.place(Vector3(-3.0, 3.0, 13.5), Vector3(-2.0, 2.4, 0.0))
		"behind":
			camera.place(Vector3(-11.0, 10.5, 15.0), Vector3(-4.5, 1.2, 0.0))
		"dragon":
			camera.place(Vector3(-1.5, 4.2, 13.0), Vector3(-9.5, 3.4, 0.0))
		"head":
			camera.place(Vector3(-2.2, 3.6, 4.6), Vector3(-5.8, 3.4, 0.0))
		"cinema":
			camera.cinematic = true


func _set_studio(on: bool) -> void:
	studio = on
	studio_key.visible = on
	RenderingServer.global_shader_parameter_set(&"fire_studio", 1.0 if on else 0.0)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and not (event as InputEventKey).echo:
		var key := event as InputEventKey
		if key.physical_keycode == KEY_SPACE:
			firing = key.pressed
			get_viewport().set_input_as_handled()
		elif key.pressed:
			match key.physical_keycode:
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
					var window := get_window()
					window.mode = Window.MODE_WINDOWED if window.mode == Window.MODE_FULLSCREEN else Window.MODE_FULLSCREEN
				KEY_ESCAPE:
					get_tree().quit()


func _reset_body() -> void:
	body.reset()
	world.reset_scorch()


## Troca o corpo que queima. O anterior fica guardado como estava (meio queimado, quente).
func _switch_body(key: String) -> void:
	if not BURNABLES.has(key) or not ResourceLoader.exists(BURNABLES[key]):
		push_warning("Alvo desconhecido ou sem prefab: %s" % key)
		if body != null:
			return
		key = "rocha"
	if body != null:
		body.set_active(false)
	if not bodies.has(key):
		var t0 := Time.get_ticks_msec()
		var b: Burnable = (load(BURNABLES[key]) as PackedScene).instantiate()
		b.position = Vector3(FireConfig.ROCK_CENTER.x, 0.0, FireConfig.ROCK_CENTER.z)
		add_child(b)
		b.setup(kit, sim, rt)
		bodies[key] = b
		print("ALVO %s: %d vértices · montado em %d ms" % [key, b.vertex_count, Time.get_ticks_msec() - t0])
	body = bodies[key]
	body_key = key
	body.set_active(true)
	if args.has("no-rock"):
		body.visible = false
	hud.set_body(body.burn_material.hud_name, body.burn_material.done_message)


func _next_body() -> void:
	var keys: Array = BURNABLES.keys().filter(func(k: String) -> bool: return ResourceLoader.exists(BURNABLES[k]))
	_switch_body(keys[(keys.find(body_key) + 1) % keys.size()])


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and not args.has("autofire"):
		firing = false


static func _flicker(t: float, s: float) -> float:
	return 0.78 + 0.14 * sin(t * 31.7 + s) + 0.08 * sin(t * 57.3 + s * 2.1) + 0.06 * sin(t * 13.1 + s * 0.7)


## Um passo de simulação: sempre 1/60 s, não importa a taxa do monitor.
func _sim_step() -> void:
	var dt := SIM_DT
	var reach := FireConfig.JET_REACH
	var advance: float = sim.u.jet_speed * 0.6 * dt

	# a frente do sopro avança até a pedra; ao soltar, o corte viaja atrás dela
	if firing:
		jet_front = minf(reach + 1.5, jet_front + advance)
		jet_tail = 0.0
	elif jet_front > 0.0:
		jet_tail += advance
		if jet_tail >= jet_front + 1.0:
			jet_front = 0.0
			jet_tail = 0.0

	var impact_on := 1.0 if (jet_front >= reach - 0.4 and jet_tail < reach) else 0.0
	impact += (impact_on - impact) * minf(1.0, dt * 5.0)

	# garganta: aquece em ~1,5 s de sopro; ao soltar, o resto vira um fio de fumaça
	# que some em poucos segundos (só depois que a cauda do jato deixou a boca)
	if firing:
		throat_heat = minf(1.0, throat_heat + dt / 1.5)
	else:
		throat_heat *= exp(-dt / 1.3)
	sim.u.mouth_smoke = 0.0 if firing else throat_heat * smoothstep(0.3, 1.2, jet_tail if jet_front > 0.0 else 9.0)

	sim.u.jet_front = jet_front
	sim.u.jet_tail = jet_tail
	sim.u.impact = impact * (0.2 if body.done else 1.0)
	sim.mouth = dragon.mouth_position
	sim.jet_dir = dragon.jet_direction
	body.apply_to_sim(sim)

	# o corpo atualiza a 30 Hz
	if sim.frame % 2 == 0:
		body.update(dt * 2.0, sim_time, impact, sim.jet_dir)
	RenderingServer.call_on_render_thread(sim.step)

	sim_time += dt
	_sim_steps += 1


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

	# envelope visual do sopro (mandíbula, luzes)
	var goal := 1.0 if firing else 0.0
	fire_level += (goal - fire_level) * minf(1.0, real_dt * (7.0 if goal > fire_level else 4.0))
	fire_mid += (fire_level - fire_mid) * minf(1.0, real_dt * 5.0)

	dragon.update(real_dt, sim_time, fire_level)
	RenderingServer.global_shader_parameter_set(&"fire_breath", fire_level)

	# no máximo um passo por frame: se a GPU não segura 60 fps, o fogo anda em câmera
	# lenta em vez de dobrar o custo e derrubar o fps de vez. Um segundo passo só
	# cobre um soluço isolado (frame de menos de 22 ms com tempo acumulado).
	_acc = minf(_acc + real_dt, SIM_DT * 3.0)
	var steps := 0
	var max_steps := 2 if raw_dt < 0.022 else 1
	var cpu0 := Time.get_ticks_usec()
	while _acc >= SIM_DT * 0.9 and steps < max_steps and not args.has("no-sim"):
		_sim_step()
		_acc -= SIM_DT
		steps += 1
	if steps > 0:
		# cena de sombra: corpo do dragão a cada 3 frames, TLAS com as poses atuais todo frame
		if rt.supported:
			if _frame % 3 == 0:
				RenderingServer.call_on_render_thread(rt.update_vertices.bind(dragon.rt_body_id(), dragon.rt_body_vertices()))
			RenderingServer.call_on_render_thread(rt.build.bind(rt.capture_transforms()))
		RenderingServer.call_on_render_thread(sim.relight)
	_cpu_sim_ms = lerpf(_cpu_sim_ms, (Time.get_ticks_usec() - cpu0) / 1000.0, 0.1)

	embers.update(steps * SIM_DT, fire_level, impact, sim.mouth, sim.jet_dir, sim.u.jet_speed, body)

	var t := sim_time
	RenderingServer.global_shader_parameter_set(&"fire_time", t)
	world.set_scorch(minf(1.0, body.exposure * 0.06))

	# luzes do fogo
	var jet_dir := sim.jet_dir
	var p := FireConfig.ROCK_CENTER - jet_dir * 1.9
	p.y += 0.9
	impact_light.position = p
	impact_light.light_energy = (impact * 90.0 + body.glow * 14.0) / PI * _flicker(t, 0.0)
	var q := sim.mouth + jet_dir * 3.0
	q.y += 0.5
	jet_light.position = q
	jet_light.light_energy = fire_mid * 55.0 / PI * _flicker(t, 2.3)

	if args.has("impact-light"):
		impact_light.light_energy = float(args["impact-light"])
	camera.update(real_dt, t)
	volume.post_time = fmod(t, 100.0)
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
			print("ALVO %s consumido=%.3f calor médio=%.3f pico=%.3f (%d °C) aceso=%.3f fumaça=%.2f brilho=%.2f impacto=%.2f" % [
				body_key, body.melted, body.avg_heat, body.peak_heat, roundi(body.peak_celsius()), body.burning, body.smoke, body.glow, impact])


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
