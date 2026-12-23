class_name Corridor
extends FireApp
## Corredor de castelo com tochas de parede: a raiz de `scenes/corredor.tscn` (tecla Tab troca
## com o dragão; F6 no editor ou `godot --path . scenes/corredor.tscn` abre direto).
##
## O salão (nó Salao) e as tochas (filhas de Tochas, cada uma uma instância de
## `scenes/tocha.tscn`) são nós da cena: mova, gire, apague ou duplique tochas no editor. Cada
## tocha visível em Tochas (até 16) ganha um bloco da simulação; a câmera é uma FreeCamera
## (WASD + mouse) presa dentro do piso e do teto do salão.
##
## Todas as tochas queimam numa simulação só. A grade é dividida em blocos lado a lado em x
## (FireSim.tiles), um por tocha, num canto do mundo que a câmera não vê (SIM_ORIGIN). Cada
## bloco tem a mesma ponta (um Burnable simulado uma vez; o volume de distância dele se
## repete em todos os blocos), mas o seu próprio fogo, porque a turbulência depende da
## posição na grade. Assim dez tochas custam um único conjunto de passes de GPU.
##
##   - o raymarch desenha cada bloco no lugar da sua tocha (FireVolumeEffect.instances)
##   - as pontas que aparecem são cópias da malha do Burnable (mesmo material, mesmo estado)
##   - a luz de cada tocha (nó Luz) segue a emissão e o centro do seu bloco
##     (FireSim.tile_emission), lidos de volta da GPU sem esperar: pisca e se mexe com a chama
##
## Referencial de uma tocha: a parede é o plano z = 0, a tocha sai para +z, +y para cima,
## origem no centro da chapa de fixação (o mesmo dos modelos em assets/models/tocha/).
## A tocha tem de estar sem escala: o raymarch só aceita transformação rígida.
##
## Escudos de aço polido (filhos de Escudos, instâncias de `scenes/escudo_aco.tscn`): teste de
## sombra e reflexo. Cada um faz sombra das luzes das tochas e reflete o corredor (SSR e a sonda
## de reflexo dele) e a chama simulada (o material refaz o raymarch ao longo do raio refletido,
## com as mesmas instâncias: _setup_steel). `--reflexo=<ganho>` (0 desliga a chama refletida),
## `--ssr=0`, `--sondas=0`, `--sonda-sempre`, `--escudos=0`, `--cam=escudo` (`--escudo=k` escolhe qual), `--cam=sombra`.

const TORCH_SCENE := "res://scenes/tocha.tscn"
const HEAD_PREFAB := "res://scenes/burnables/tocha_ponta.tscn"
## o volume das instâncias do raymarch tem lugar para 16 blocos
const MAX_TORCHES := 16

## Bloco da grade em volta da ponta: 48 × 96 × 48 cm, da parede para fora, com a ponta a 20 cm
## do chão do bloco (o fogo sobe; acima dele sobra espaço para a fumaça).
const TILE_SIZE := Vector3(0.48, 0.96, 0.48)

## Grade de um bloco (células de gás) por preset: 64 × 128 × 64 no inferno = 7,5 mm por célula.
const TILE_CELLS := {
	"potato": Vector3i(24, 48, 24), "low": Vector3i(32, 64, 32), "medium": Vector3i(40, 80, 40),
	"high": Vector3i(48, 96, 48), "ultra": Vector3i(56, 112, 56), "inferno": Vector3i(64, 128, 64),
	"cataclysm": Vector3i(80, 160, 80),
}
## Passos do raymarch por bloco atravessado (o bloco tem ~1,2 m na diagonal).
const TILE_STEPS := {
	"potato": 32, "low": 48, "medium": 64, "high": 80, "ultra": 96, "inferno": 112, "cataclysm": 128,
}
## A grade das tochas mora aqui, longe do corredor: só o raymarch a mostra, no lugar de cada tocha.
const SIM_ORIGIN := Vector3(0.0, 0.0, -80.0)

## Ajustes do solver para uma chama de ~30 cm (o padrão é o fogo de metros do dragão).
## Comparações em shots/corredor (v05, v06): com a turbulência do dragão escalada só pela
## frequência do ruído a chama sai lisa como a de uma vela; a tocha precisa de redemoinhos
## fortes (línguas que se soltam) e de combustível que dure mais (chama mais alta).
## Em 22/12/2026 entrou o balanço (`sway`): um empurrão lateral lento que sobe pela chama e a
## dobra em S. Com ele a turbulência caiu de 19 para 11 (menos desfiado, línguas mais longas).
const TORCH_U := {
	"buoyancy": 11.0, "weight": 0.05, "drag": 0.6, "wind": 0.0, "push": 0.0,
	"confine": 26.0, "turbulence": 11.0, "sway": 10.0, "sway_rate": 1.5, "subgrid": 2.2, "viscosity": 0.0008,
	"burn_rate": 3.2, "heat": 0.9, "cool": 1.8, "soot_yield": 2.6, "soot_fade": 0.45,
	"expansion": 0.8, "jet_front": 0.0, "jet_tail": 0.0, "impact": 0.0,
}
## Aparência do volume na tocha: corpo de chama mais opaco (borda mais definida) e a
## frente de chama mais viva.
## A fumaça de piche é escura: pouca luz do fogo nela, senão vira um halo rosado em volta
## da chama (comparação em shots/corredor/v13).
const TORCH_LOOK := {
	"flame_body": 7.0, "emit_gain": 2.0, "front_boost": 0.3,
	"fire_on_smoke": 0.7, "smoke_albedo": 0.2, "hold_hue": 0.35,
}

## brilho das luzes das tochas (painel; --luz)
@export var light_gain := 1.0
## A luz anda com o centro da chama (a sombra na parede acompanha o fogo). Luz que anda
## refaz o mapa de sombra a cada quadro: só as tochas a menos de follow_range metros da
## câmera andam; as outras ficam paradas (o Godot guarda a sombra delas) e só piscam.
@export var follow_range := 7.0
## folga entre a câmera e o piso, o teto e as paredes
@export var camera_margin := 0.22

@onready var torch_root: Node3D = $Tochas
@onready var hall: Node3D = $Salao
@onready var shield_root: Node3D = get_node_or_null("Escudos")

var torches: Array[Node3D] = []
var lights: Array[OmniLight3D] = []
var heads: Array[MeshInstance3D] = []
## Centro da ponta no referencial da tocha (medido no modelo em measure_head).
var head_center := Vector3(0.0, 0.31, 0.23)
var tile_local_min := Vector3.ZERO
## O espaço livre do salão (do piso ao teto, de parede a parede), medido nos nós de Salao.
var hall_box := AABB(Vector3(-4.0, 0.0, -1.6), Vector3(32.0, 2.75, 3.2))
var _emission_avg := PackedFloat32Array()
var _xforms: Array[Transform3D] = []
## materiais de aço dos escudos (um só recurso compartilhado, na prática)
var _steel: Array[ShaderMaterial] = []
## sondas de reflexo dos escudos: capturadas de novo quando as chamas já acenderam
## (nos primeiros quadros a luz das tochas segue uma emissão ainda zero e o corredor está escuro)
var _probes: Array[ReflectionProbe] = []
var _probe_clock := 0.0
const PROBE_RECAPTURE := Vector2(2.5, 3.0)


func _init() -> void:
	scene = "corredor"


## Quality da simulação para n tochas: grade em blocos, caixa longe da cena, solver da tocha.
static func sim_quality(quality: Dictionary, n: int) -> Dictionary:
	var q := quality.duplicate()
	var cells: Vector3i = TILE_CELLS.get(quality.name, TILE_CELLS.high)
	q["grid"] = Vector3i(cells.x * n, cells.y, cells.z)
	q["tiles"] = n
	q["box_min"] = SIM_ORIGIN
	q["box_size"] = Vector3(TILE_SIZE.x * n, TILE_SIZE.y, TILE_SIZE.z)
	q["noise_freq"] = 40.0
	q["noise_rate"] = 5.0
	q["body_scale"] = 0.2
	q["wind_dir"] = Vector3(1, 0, 0)
	q["u"] = TORCH_U.duplicate()
	q["tile_light"] = true
	if not quality.has("steps_forced"):
		q["steps"] = TILE_STEPS.get(quality.name, 80)
	return q


## As tochas da cena (filhas visíveis de Tochas, na ordem da árvore), limitadas por --tochas.
## As que sobram saem da cena antes de a grade ser criada.
func _scene_quality(q: Dictionary) -> Dictionary:
	var found: Array[Node3D] = []
	for child in torch_root.get_children():
		if child is Node3D and (child as Node3D).visible:
			found.append(child)
	if found.is_empty():
		push_warning("Corredor: nenhuma tocha em Tochas; pondo uma na parede da entrada.")
		var t: Node3D = (load(TORCH_SCENE) as PackedScene).instantiate()
		t.position = Vector3(hall_box.position.x + 2.0, 1.62, hall_box.position.z)
		torch_root.add_child(t)
		found.append(t)
	var n := clampi(int(args.get("tochas", found.size())), 1, mini(found.size(), MAX_TORCHES))
	if found.size() > MAX_TORCHES:
		push_warning("Corredor: %d tochas na cena; só as %d primeiras acendem." % [found.size(), MAX_TORCHES])
	for k in found.size():
		if k < n:
			torches.append(found[k])
		else:
			found[k].queue_free()
	return sim_quality(q, torches.size())


func _scene_uses_rt() -> bool:
	# a grade fica longe da cena: a sombra vem das luzes das tochas
	return false


func _scene_default_gi() -> float:
	# a luz do fogo nos materiais lê a caixa do dragão; aqui quem ilumina são as luzes das tochas
	return 0.0


func _scene_build_world() -> void:
	world.build_indoor(self, world_environment, null, studio_key, quality)
	if str(args.get("ssil", "1")) == "0":
		world.environment.ssil_enabled = false
	if str(args.get("ssao", "1")) == "0":
		world.environment.ssao_enabled = false
	world.set_indoor_fog(float(args.get("nevoa", world.indoor_fog)))
	# reflexo em espaço de tela: o aço polido dos escudos reflete as paredes e as tochas
	var env := world.environment
	env.ssr_enabled = str(args.get("ssr", "1")) != "0"
	env.ssr_max_steps = 96
	env.ssr_fade_in = 0.12
	env.ssr_fade_out = 2.0
	env.ssr_depth_tolerance = 0.15


## Monta a ponta que queima, as cópias dela nas tochas, as instâncias do raymarch e as luzes.
func _scene_build() -> void:
	head_center = measure_head()
	tile_local_min = head_center + Vector3(-TILE_SIZE.x * 0.5, -0.2, -head_center.z)
	_measure_hall()

	# a ponta que queima, no bloco 0 da grade (longe da cena; a original não aparece)
	body = (load(HEAD_PREFAB) as PackedScene).instantiate()
	body.position = SIM_ORIGIN - tile_local_min
	add_child(body)
	body.setup(kit, sim, null)
	body.set_active(true)
	body.set_render_layers(0)
	body_key = "tocha"
	bodies["tocha"] = body
	hud.set_body(body.burn_material.hud_name, body.burn_material.done_message)

	var to_tile0 := Transform3D(Basis.IDENTITY, tile_local_min - SIM_ORIGIN)
	var list: Array[Dictionary] = []
	for k in torches.size():
		var torch := torches[k]
		var xf := torch.global_transform.orthonormalized()
		_xforms.append(xf)
		# a ponta: cópia da malha do Burnable, levada do bloco 0 para esta tocha
		var head := MeshInstance3D.new()
		head.name = "Ponta"
		head.mesh = body.body_mesh()
		head.material_override = body.body_material()
		head.transform = to_tile0
		torch.add_child(head)
		heads.append(head)
		var light := torch.get_node_or_null("Luz") as OmniLight3D
		if light == null:
			light = OmniLight3D.new()
			light.name = "Luz"
			light.light_color = Color(1.0, 0.56, 0.24)
			light.omni_range = 9.0
			light.shadow_enabled = true
			light.position = head_center + Vector3(0, 0.12, 0)
			torch.add_child(light)
		lights.append(light)
		list.append({"xform": xf * Transform3D(Basis.IDENTITY, tile_local_min - SIM_ORIGIN - Vector3(TILE_SIZE.x * k, 0, 0)), "tile": k})
	volume.instances = list
	_setup_steel()
	_emission_avg.resize(torches.size())
	_emission_avg.fill(0.0)

	light_gain = float(args.get("luz", light_gain))
	follow_range = float(args.get("luz-segue", follow_range))
	# a tocha é pequena: a fumaça só recebe a luz do próprio fogo, sem luar
	volume.look.moon_on_smoke = 0.0
	for k: String in TORCH_LOOK:
		volume.look[k] = TORCH_LOOK[k]

	camera.cinematic_path = cinematic
	if camera is FreeCamera:
		camera.confine = true
		camera.bounds = hall_box.grow(-camera_margin)


## Escudos de aço: a chama refletida lê o gás da simulação com as instâncias do raymarch.
func _setup_steel() -> void:
	# --escudos=0: tira os escudos (comparar custo e imagem)
	if shield_root != null and str(args.get("escudos", "1")) == "0":
		shield_root.queue_free()
		shield_root = null
	if shield_root == null:
		return
	var probes := str(args.get("sondas", "1")) != "0"
	for node in shield_root.find_children("*", "", true, false):
		if node is ReflectionProbe:
			(node as ReflectionProbe).visible = probes
			_probes.append(node)
			# --sonda-sempre: refaz a sonda a cada quadro (o reflexo pisca com as tochas; caro)
			if args.has("sonda-sempre"):
				(node as ReflectionProbe).update_mode = ReflectionProbe.UPDATE_ALWAYS
		elif node is MeshInstance3D:
			var mat := (node as MeshInstance3D).material_override as ShaderMaterial
			if mat != null and not _steel.has(mat):
				_steel.append(mat)
	var f := volume._pack_instances()
	var inst: Array[Vector4] = []
	for i in MAX_TORCHES * 4:
		var o := 4 + i * 4
		inst.append(Vector4(f[o], f[o + 1], f[o + 2], f[o + 3]))
	for mat in _steel:
		mat.set_shader_parameter("fire_gas", sim.gas_texture)
		mat.set_shader_parameter("fire_count", int(f[0]))
		mat.set_shader_parameter("fire_inst", inst)
		mat.set_shader_parameter("fire_tile", Vector3(f[1], f[2], f[3]))
		mat.set_shader_parameter("fire_box_min", sim.box_min)
		mat.set_shader_parameter("fire_box_size", sim.box_size)
		mat.set_shader_parameter("fire_steps", int(args.get("reflexo-passos", "40")))
		mat.set_shader_parameter("fire_reflect", float(args.get("reflexo", "1")))
	_update_steel_look()


## A aparência da chama refletida acompanha a do raymarch (painel G).
func _update_steel_look() -> void:
	var look := volume.look
	for mat in _steel:
		mat.set_shader_parameter("fire_look", Vector4(look.thickness, look.edge, look.flame_body, look.emit_gain))
		mat.set_shader_parameter("fire_look2", Vector4(look.front_boost, look.hold_hue, 0.0, 0.0))


func _scene_dispose() -> void:
	# o material é um recurso compartilhado: não pode ficar com a textura da grade que morreu
	for mat in _steel:
		mat.set_shader_parameter("fire_gas", null)
		mat.set_shader_parameter("fire_count", 0)
	_steel.clear()


## O espaço livre do salão: de Piso (em cima dele) até Teto (embaixo dele), entre ParedeA e ParedeB.
func _measure_hall() -> void:
	var floor_node := hall.get_node_or_null("Piso") as MeshInstance3D
	var ceiling := hall.get_node_or_null("Teto") as MeshInstance3D
	var wall_a := hall.get_node_or_null("ParedeA") as MeshInstance3D
	var wall_b := hall.get_node_or_null("ParedeB") as MeshInstance3D
	if floor_node == null or ceiling == null or wall_a == null or wall_b == null:
		return
	var f := floor_node.global_transform * floor_node.get_aabb()
	var c := ceiling.global_transform * ceiling.get_aabb()
	var a := wall_a.global_transform * wall_a.get_aabb()
	var b := wall_b.global_transform * wall_b.get_aabb()
	var z0 := minf(a.end.z, b.end.z)
	var z1 := maxf(a.position.z, b.position.z)
	var lo := Vector3(f.position.x, f.end.y, minf(z0, z1))
	var hi := Vector3(f.end.x, c.position.y, maxf(z0, z1))
	hall_box = AABB(lo, hi - lo)
	# as paredes das pontas (Entrada e Fundo) ficam dentro do piso: o piso passa da parede
	var entry := hall.get_node_or_null("Entrada") as MeshInstance3D
	var back := hall.get_node_or_null("Fundo") as MeshInstance3D
	if entry != null and back != null:
		var e := entry.global_transform * entry.get_aabb()
		var k := back.global_transform * back.get_aabb()
		hall_box.position.x = minf(e.end.x, k.end.x)
		hall_box.end.x = maxf(e.position.x, k.position.x)


## Centro da ponta no referencial da tocha, medido no modelo do prefab.
static func measure_head() -> Vector3:
	if not ResourceLoader.exists(HEAD_PREFAB):
		return Vector3(0.0, 0.31, 0.23)
	var probe: Node3D = (load(HEAD_PREFAB) as PackedScene).instantiate()
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for mi: MeshInstance3D in Burnable._model_meshes(probe):
		var xf := _relative_xform(mi, probe)
		var aabb: AABB = xf * mi.mesh.get_aabb()
		lo = lo.min(aabb.position)
		hi = hi.max(aabb.end)
	probe.free()
	return (lo + hi) * 0.5 if lo.x < INF else Vector3(0.0, 0.31, 0.23)


static func _relative_xform(node: Node3D, root: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n: Node = node
	while n != null and n != root:
		if n is Node3D:
			xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf


## Passeio automático (--passeio[=início]): teclas e mouse simulados com Input.parse_input_event,
## para testar a câmera livre e gravar vídeo. [fim do trecho em s, teclas, mouse x e y em px/s]
const TOUR: Array = [
	[2.0, [KEY_W], 0.0, 0.0],
	[3.2, [], -265.0, -40.0],
	[4.6, [KEY_W], 0.0, 0.0],
	[7.0, [], 0.0, 0.0],
	[8.0, [], 318.0, 48.0],
	[9.0, [KEY_D], 0.0, 0.0],
	[12.0, [KEY_W, KEY_SHIFT], 0.0, 0.0],
	[12.5, [], 0.0, 0.0],
	[14.1, [], 892.0, 0.0],
	[16.5, [KEY_S], 0.0, 0.0],
]
var _tour_keys: Array = []
var _tour_looking := false


func _scene_process_early(real_dt: float) -> void:
	if args.has("passeio"):
		_tour(_clock - float(args.passeio if str(args.passeio) != "1" else "3"), real_dt)


func _tour(t: float, dt: float) -> void:
	var seg: Array = []
	for s: Array in TOUR:
		if t >= 0.0 and t < float(s[0]):
			seg = s
			break
	var keys: Array = seg[1] if not seg.is_empty() else []
	for k: Key in _tour_keys:
		if not keys.has(k):
			_tour_key(k, false)
	for k: Key in keys:
		if not _tour_keys.has(k):
			_tour_key(k, true)
	_tour_keys = keys.duplicate()
	var look := not seg.is_empty() and (float(seg[2]) != 0.0 or float(seg[3]) != 0.0)
	if look != _tour_looking:
		_tour_looking = look
		var mb := InputEventMouseButton.new()
		mb.button_index = MOUSE_BUTTON_RIGHT
		mb.button_mask = MOUSE_BUTTON_MASK_RIGHT if look else 0
		mb.pressed = look
		Input.parse_input_event(mb)
	if look:
		var mm := InputEventMouseMotion.new()
		mm.relative = Vector2(float(seg[2]), float(seg[3])) * dt
		mm.button_mask = MOUSE_BUTTON_MASK_RIGHT
		Input.parse_input_event(mm)


func _tour_key(k: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = k
	e.keycode = k
	e.pressed = down
	Input.parse_input_event(e)


## Um passo de simulação: sem dragão, só a ponta da tocha, que se mantém acesa sozinha.
func _scene_step() -> void:
	body.apply_to_sim(sim)
	if sim.frame % 2 == 0:
		body.update(SIM_DT * 2.0, sim_time, 0.0, Vector3.RIGHT)
	RenderingServer.call_on_render_thread(sim.step)


## Uma vez por frame: luz de cada tocha pela emissão do seu bloco.
func _scene_process(dt: float, _steps: int) -> void:
	var tile_w := TILE_SIZE.x
	for k in torches.size():
		var e: float = sim.tile_emission[k] if k < sim.tile_emission.size() else 0.0
		# média lenta da emissão: a luz pisca em torno dela, sem depender do valor absoluto
		if _emission_avg[k] <= 0.0:
			_emission_avg[k] = e
		_emission_avg[k] = lerpf(_emission_avg[k], e, minf(1.0, dt * 0.5))
		var ratio := e / maxf(_emission_avg[k], 1e-5)
		var glow := clampf(ratio, 0.4, 1.8) * minf(1.0, _emission_avg[k] / 0.6 + 0.15)
		lights[k].light_energy = 0.07 * light_gain * glow
		# o centro da emissão (coordenadas da grade) levado para a tocha
		var c: Vector3 = sim.tile_center[k] if k < sim.tile_center.size() else Vector3.ZERO
		var near_camera: bool = camera.global_position.distance_to(_xforms[k].origin) < follow_range
		if e > 1e-4 and near_camera:
			var local := c - SIM_ORIGIN - Vector3(tile_w * k, 0, 0) + tile_local_min
			# nunca dentro da ponta nem longe demais da chama
			local.y = maxf(local.y, head_center.y + 0.08)
			local = head_center + (local - head_center).limit_length(0.25)
			lights[k].position = local
	_update_steel_look()
	# a captura única das sondas foi feita com as tochas ainda apagadas: refaz uma vez, já acesas
	if not args.has("sonda-sempre") and _probe_clock < PROBE_RECAPTURE.y:
		_probe_clock += dt
		var mode := ReflectionProbe.UPDATE_ALWAYS if _probe_clock >= PROBE_RECAPTURE.x and _probe_clock < PROBE_RECAPTURE.y \
			else ReflectionProbe.UPDATE_ONCE
		for probe in _probes:
			if probe.update_mode != mode:
				probe.update_mode = mode


func _scene_panel() -> void:
	hud.panel.add_section("Torches", [
		{"label": "torch light", "lo": 0.0, "hi": 4.0,
			"getter": func() -> float: return light_gain,
			"setter": func(v: float) -> void: light_gain = v},
	])


func _scene_profile() -> void:
	var parts := PackedStringArray()
	for k in sim.tiles:
		parts.append("%.2f@(%.2f,%.2f,%.2f)" % [sim.tile_emission[k], sim.tile_center[k].x, sim.tile_center[k].y, sim.tile_center[k].z])
	print("TOCHAS emissão por bloco: %s" % " ".join(parts))


## Posições de câmera (--cam=): corredor, tocha, perto, fundo, cinema, grade. Sem --cam fica a
## posição do nó Camera na cena.
func _apply_camera_arg(cam_name: String) -> void:
	var t0 := _xforms[0]
	var head0 := t0 * head_center
	var mid_z := hall_box.get_center().z
	match cam_name:
		"tocha":
			# a primeira tocha de perto, um pouco de lado, com a parede atrás
			camera.place(head0 + t0.basis * Vector3(0.75, 0.05, 0.85), head0 + Vector3(0, 0.12, 0))
		"perto":
			camera.place(head0 + t0.basis * Vector3(0.3, 0.0, 0.42), head0 + Vector3(0, 0.1, 0))
		"fundo":
			camera.place(Vector3(hall_box.end.x - 1.0, 1.7, mid_z + 0.6), Vector3(hall_box.position.x + 2.0, 1.5, mid_z))
		"corredor":
			# da entrada, olhando o corredor: as três primeiras tochas perto, as outras somem ao fundo
			camera.place(Vector3(hall_box.position.x + 0.6, 1.55, mid_z + 0.55), Vector3(hall_box.position.x + 9.0, 1.45, mid_z - 0.15))
		"escudo":
			_camera_on_shield(int(args.get("escudo", "2")))
		"sombra":
			# de lado para o escudo (--escudo=k, padrão 1): a sombra dele na parede, pela tocha vizinha
			if shield_root != null and shield_root.get_child_count() > 0:
				var sx := (shield_root.get_child(clampi(int(args.get("escudo", "1")), 0, shield_root.get_child_count() - 1)) as Node3D).global_transform
				camera.place(sx * Vector3(1.7, -0.2, 2.5), sx * Vector3(-0.45, -0.2, 0.0))
		"cinema":
			camera.cinematic = true
		"grade":
			# depuração: olha a própria grade (longe do corredor), sem a transformação das
			# instâncias, com a ponta original visível
			volume.instances = []
			body.set_render_layers(1)
			camera.confine = false
			var c := SIM_ORIGIN + Vector3(TILE_SIZE.x * 0.5, 0.35, TILE_SIZE.z * 0.5)
			camera.place(c + Vector3(0.0, 0.05, 0.9), c)


## Câmera de onde se vê, no escudo k, o reflexo da chama da tocha mais próxima do outro lado.
func _camera_on_shield(k: int) -> void:
	if shield_root == null or shield_root.get_child_count() == 0:
		return
	var shield := shield_root.get_child(clampi(k, 0, shield_root.get_child_count() - 1)) as Node3D
	var model := shield.get_node_or_null("Modelo") as Node3D
	var face: Transform3D = model.global_transform if model != null else shield.global_transform
	var c := face.origin
	var n := face.basis.z.normalized()
	# a chama mais próxima do outro lado do corredor (na frente do escudo)
	var best := Vector3.ZERO
	var best_d := INF
	for xf in _xforms:
		var flame := xf * (head_center + Vector3(0, 0.12, 0))
		if (flame - c).dot(n) > 0.5 and c.distance_to(flame) < best_d:
			best_d = c.distance_to(flame)
			best = flame
	if best_d == INF:
		camera.place(c + n * 2.0, c)
		return
	# a luz vem da chama, bate no centro e sai refletida: a câmera fica nessa direção (no
	# plano horizontal), na altura de quem está de pé
	var out := (c - best).normalized().bounce(n)
	out.y = 0.0
	var eye := c + out.normalized() * 2.1
	eye.y = 1.6
	var inner := hall_box.grow(-camera_margin - 0.05)
	eye = eye.clamp(inner.position, inner.end)
	camera.place(eye, c)


## Câmera cinema: anda devagar pelo corredor, passando perto das tochas.
func cinematic(time: float) -> Array:
	var x0 := hall_box.position.x
	var span := hall_box.size.x - 3.0
	var mid_z := hall_box.get_center().z
	var s := fmod(time * 0.45, span * 2.0)
	var x := x0 + 1.2 + (s if s < span else span * 2.0 - s)
	var dir := 1.0 if s < span else -1.0
	var pos := Vector3(x, 1.5 + sin(time * 0.31) * 0.2, mid_z + sin(time * 0.17) * 0.6)
	var look := Vector3(x + dir * 4.0, 1.45, mid_z - sin(time * 0.13) * 0.8)
	return [pos, look]
