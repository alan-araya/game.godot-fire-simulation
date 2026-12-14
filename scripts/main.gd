extends FireApp
## Cena do dragão (`scenes/main.tscn`): o dragão cospe fogo num alvo que queima (tecla T troca
## entre pedra, tora, escudo e o boneco com escudo; Q e E giram o alvo que pode girar). O que é comum às cenas (argumentos, simulação, raymarch, HUD,
## medição) está em FireApp; a lista de argumentos de linha de comando também.

## Corpos que queimam, na ordem da tecla T. Cada um é um prefab (Burnable + modelo +
## BurnableMaterial) carregado na primeira vez que é escolhido.
const BURNABLES := {
	"rocha": "res://scenes/burnables/rocha.tscn",
	"tora": "res://scenes/burnables/tora.tscn",
	"escudo": "res://scenes/burnables/escudo.tscn",
	"boneco": "res://scenes/burnables/boneco.tscn",
}
## Velocidade do giro do alvo com Q e E (graus por segundo).
const SPIN_SPEED := 90.0

@onready var moon: DirectionalLight3D = $Moon
@onready var impact_light: OmniLight3D = $ImpactLight
@onready var jet_light: OmniLight3D = $JetLight

var embers: Embers
var dragon: Dragon

# envelope do sopro e estado do jato
var fire_level := 0.0
var fire_mid := 0.0
var impact := 0.0
var jet_front := 0.0
var jet_tail := 0.0
## quanto a garganta "aqueceu" com o sopro: alimenta a fumaça que sai da boca ao parar
var throat_heat := 0.0
## giro automático do alvo (graus/s, --giro-vel): teste do boneco girando
var auto_spin := 0.0


func _init() -> void:
	scene = "dragao"


func _scene_build_world() -> void:
	world.build(self, world_environment, moon, studio_key, quality)
	_setup_lights()


func _scene_build() -> void:
	dragon = Dragon.new()
	add_child(dragon)
	dragon.setup()
	dragon.register_rt(rt)
	dragon.visible = not args.has("no-dragon")

	embers = Embers.new()
	add_child(embers)
	embers.setup(sim, quality)
	embers.visible = not args.has("no-embers")
	auto_spin = float(args.get("giro-vel", "0"))
	_switch_body(str(args.get("alvo", "rocha")))


func _scene_dispose() -> void:
	if embers != null:
		embers.dispose()


func _scene_panel() -> void:
	hud.panel.add_section("Brasas", [
		{"label": "volume dos emissores", "lo": 0.5, "hi": 2.0,
			"getter": func() -> float: return embers.emitter_volume,
			"setter": func(v: float) -> void: embers.emitter_volume = v},
	])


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
		"atras":
			# o lado do alvo que não toma o jato (para ver se o fogo atravessa)
			camera.place(Vector3(15.5, 2.5, 0.4), Vector3(2.4, 1.7, 0.0))
		"boneco":
			# o alvo de três quartos, do lado do dragão mas fora do jato (cores do boneco)
			camera.place(Vector3(0.4, 1.8, 3.6), Vector3(2.3, 1.0, 0.0))
		"perfil":
			# de lado, na altura do alvo: a frente (o jato) à esquerda, o lado de trás à direita
			camera.place(Vector3(2.9, 1.7, 5.2), Vector3(2.6, 1.35, 0.0))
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


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and not (event as InputEventKey).echo and (event as InputEventKey).physical_keycode == KEY_SPACE:
		firing = (event as InputEventKey).pressed
		get_viewport().set_input_as_handled()
		return
	super(event)


func _reset_body() -> void:
	body.reset()
	world.reset_scorch()
	for child in body.get_children():
		if child is BonecoFireReceiver:
			(child as BonecoFireReceiver).restore()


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
		if args.has("giro"):
			b.set_yaw(deg_to_rad(float(args["giro"])))
		# --eventos: o receptor do fogo do alvo (o boneco) imprime cada evento
		if args.has("eventos"):
			for child in b.get_children():
				if child is FireReceiver:
					(child as FireReceiver).log_events = true
		bodies[key] = b
		print("ALVO %s: %d vértices (%d encostados em outra parte) · montado em %d ms" % [key, b.vertex_count, b.contact_vertices, Time.get_ticks_msec() - t0])
	body = bodies[key]
	body_key = key
	body.set_active(true)
	if args.has("no-rock"):
		body.visible = false
	hud.set_body(body.burn_material.hud_name, body.burn_material.done_message)


func _next_body() -> void:
	var keys: Array = BURNABLES.keys().filter(func(k: String) -> bool: return ResourceLoader.exists(BURNABLES[k]))
	_switch_body(keys[(keys.find(body_key) + 1) % keys.size()])


static func _flicker(t: float, s: float) -> float:
	return 0.78 + 0.14 * sin(t * 31.7 + s) + 0.08 * sin(t * 57.3 + s * 2.1) + 0.06 * sin(t * 13.1 + s * 0.7)


func _scene_process_early(real_dt: float) -> void:
	# envelope visual do sopro (mandíbula, luzes)
	var goal := 1.0 if firing else 0.0
	fire_level += (goal - fire_level) * minf(1.0, real_dt * (7.0 if goal > fire_level else 4.0))
	fire_mid += (fire_level - fire_mid) * minf(1.0, real_dt * 5.0)
	dragon.update(real_dt, sim_time, fire_level)
	RenderingServer.global_shader_parameter_set(&"fire_breath", fire_level)
	# Q e E giram o alvo (o boneco): de frente, de lado, de costas
	if body.rotatable:
		var spin := auto_spin
		if Input.is_physical_key_pressed(KEY_Q):
			spin += SPIN_SPEED
		if Input.is_physical_key_pressed(KEY_E):
			spin -= SPIN_SPEED
		if spin != 0.0:
			body.set_yaw(wrapf(body.yaw + deg_to_rad(spin) * real_dt, -PI, PI))


## Um passo de simulação: sempre 1/60 s, não importa a taxa do monitor.
func _scene_step() -> void:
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


func _scene_after_steps(_steps: int) -> void:
	# cena de sombra: corpo do dragão a cada 3 frames, TLAS com as poses atuais todo frame
	if rt.supported:
		if _frame % 3 == 0:
			RenderingServer.call_on_render_thread(rt.update_vertices.bind(dragon.rt_body_id(), dragon.rt_body_vertices()))
		RenderingServer.call_on_render_thread(rt.build.bind(rt.capture_transforms()))


func _scene_process(_real_dt: float, steps: int) -> void:
	embers.update(steps * SIM_DT, fire_level, impact, sim.mouth, sim.jet_dir, sim.u.jet_speed, body)
	var t := sim_time
	world.set_scorch(minf(1.0, body.exposure * 0.06))
	hud.set_parts(body.part_report() if body.parts.size() > 1 else ([] as Array[Dictionary]))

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


func _scene_profile() -> void:
	print("JATO impacto=%.2f frente=%.2f cauda=%.2f" % [impact, jet_front, jet_tail])
	if body.parts.size() > 1:
		var rows := PackedStringArray()
		for r: Dictionary in body.part_report():
			# °C da parte / °C do gás mais quente na pele (· sem fogo) / jato direto médio; * acesa
			rows.append("%s=%d°C%s/%s/%.2f" % [r.label, roundi(r.celsius), "*" if r.burning > 0.05 else "",
				str(roundi(r.fire_max_celsius)) if r.hit else "·", r.jet])
		print("PARTES giro=%d° %s" % [roundi(rad_to_deg(body.yaw)), " · ".join(rows)])
	if args.has("diag"):
		# temperatura e velocidade em x numa reta que atravessa o alvo na altura do jato
		var parts := PackedStringArray()
		for s: Array in sim.measure_axis(FireConfig.ROCK_CENTER + Vector3(0, 0.15, 0), -0.8, 1.6, 0.1):
			parts.append("%+.1f:%.2f/%.0f" % [s[0], s[1], s[2]])
		print("DIAG eixo x-%.1f (m: temperatura/u m/s): %s" % [FireConfig.ROCK_CENTER.x, " ".join(parts)])
