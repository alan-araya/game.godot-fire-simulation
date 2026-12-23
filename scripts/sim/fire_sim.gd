class_name FireSim
extends RefCounted
## Simulação de gás 3D na GPU: cadeia fixa de compute shaders, 60 passos/s.
##
##   gas  (resolução cheia)  r fuligem · g temperatura · b combustível · a taxa de queima
##   vel  (metade)           xyz velocidade (m/s) · w taxa de expansão do gás queimando
##   prs  (metade, R32F)     pressão (ping-pong do Jacobi: 4 bytes por célula)
##   rhs  (metade, RG32F)    r divergência · g máscara de sólido (a célula e os 6 vizinhos),
##                           gravada uma vez por passo e lida uma vez por célula no Jacobi
##   curl (metade)           vorticidade
##   light (1/4) / far (1/8) luz do fogo difundida · moon (metade) sombra do luar
##   vis  (1/4)              fração do fogo que cada célula enxerga (sombra por ray tracing)
##
## gás:        advecção MacCormack (RK2 + turbulência sub-grade) -> fontes/combustão
## velocidade: advecção -> fontes (jato, empuxo, vento, pedra) -> vorticidade ->
##             confinamento + turbulência + viscosidade -> divergência -> Jacobi -> projeção
##
## A estrutura (duas grades, MacCormack só no gás, pressão em 32 bits, fuligem
## nascendo do calor perdido) segue o estudo do projeto force-field-vfx-threejs (MIT).
##
## Todas as cadeias começam e terminam no índice 0 de cada par de texturas.

## volume de distância do corpo que queima (igual a VOL_RES em inc/body_common.glslinc)
const BODY_RES := Vector3i(64, 64, 64)

## Ajustes expostos no painel (tecla G): [chave, rótulo, mínimo, máximo]
const TUNABLES: Array = [
	["jet_speed", "jet speed", 5.0, 70.0], ["jet_r0", "radius at the mouth", 0.1, 1.0], ["jet_r1", "radius at the target", 0.3, 2.5],
	["fuel_rich", "fuel in the breath", 0.1, 1.5], ["burn_rate", "burn rate", 0.3, 8.0], ["heat", "heat released", 0.2, 3.0],
	["expansion", "gas expansion", 0.0, 6.0], ["cool", "cooling", 0.1, 5.0], ["soot_yield", "smoke from the fire", 0.0, 5.0],
	["soot_fade", "smoke fade", 0.0, 2.0], ["buoyancy", "buoyancy", 0.0, 12.0], ["wind", "wind", 0.0, 20.0],
	["push", "push after impact", 0.0, 20.0], ["confine", "swirls", 0.0, 80.0], ["turbulence", "turbulence", 0.0, 150.0],
	["subgrid", "fine tearing", 0.0, 20.0], ["viscosity", "viscosity", 0.0, 0.3], ["wrap", "wrap around the target", 0.0, 60.0],
	["mouth_smoke_gain", "mouth smoke when it stops", 0.0, 4.0],
]

var kit: GpuKit
var quality: Dictionary
var grid: Vector3i
var cells: int
var frame := 0
var ready := false

## Parâmetros do solver (valores do original).
var u: Dictionary = {
	# sopro
	"jet_front": 0.0,   # até onde a frente do sopro já chegou (m)
	"jet_tail": 0.0,    # de onde o sopro já foi cortado (m)
	"jet_speed": 34.0,
	"jet_r0": 0.4,
	"jet_r1": 1.05,
	"impact": 0.0,      # 1 enquanto o jato bate na pedra
	"fuel_rich": 0.7,   # quanto combustível o sopro carrega
	# combustão
	"burn_rate": 2.2,
	"heat": 0.9,
	"soot_yield": 1.5,
	"expansion": 1.6,
	"cool": 1.6,
	"soot_fade": 0.42,
	# forças
	"buoyancy": 3.4,
	"weight": 0.05,
	"drag": 0.6,
	"wind": 4.0,
	"sway": 0.0,          # balanço que sobe pela chama (m/s²): só as tochas do corredor usam
	"sway_rate": 1.2,
	"push": 4.0,
	"confine": 26.0,
	"subgrid": 8.0,
	"viscosity": 0.03,
	"turbulence": 55.0,
	"wrap": 22.0,
	# pedra
	"rock_radius": FireConfig.ROCK_RADIUS,  # raio da frente do corpo (da superfície até o centro, do lado da boca)
	"rock_smoke": 0.0,
	# boca
	"mouth_smoke": 0.0,       # envelope (0..1) calculado no main quando o sopro para
	"mouth_smoke_gain": 1.0,  # quanto dessa fumaça entra na simulação
}
var mouth: Vector3 = FireConfig.MOUTH_POS
var jet_dir: Vector3 = FireConfig.JET_DIR
var rock_center: Vector3 = FireConfig.ROCK_CENTER
## O corpo que queima, visto pela simulação (atualizado pelo main a partir do Burnable ativo).
## min/size: caixa do volume body_tex · margin: folga sólida (m) · bounce: ricochete do
## fluxo na pele · fuel/soot: gás e fuligem que a superfície em chamas solta · active: há corpo
var body := {
	"min": Vector3(-1, -1, -1), "size": Vector3(2, 2, 2), "margin": 0.0,
	"bounce": 0.0, "fuel": 0.0, "soot": 0.0, "wrap_gain": 1.0, "active": false,
}
var time := 0.0
## Caixa da simulação (mundo, metros). O dragão usa a de FireConfig; o corredor põe a
## grade das tochas longe da cena (o raymarch a desenha no lugar de cada tocha).
var box_min: Vector3 = FireConfig.BOX_MIN
var box_size: Vector3 = FireConfig.BOX_SIZE
## Largura (m) de um bloco quando a grade guarda vários fogos lado a lado em x (0 = um só).
var tile_w := 0.0
var tiles := 1
## Escala e ritmo do ruído da turbulência (1 = fogo do dragão).
var noise_freq := 1.0
var noise_rate := 1.0
## Fração das espessuras em volta do corpo (1 = corpos de metro como a pedra e a tora).
var body_scale := 1.0

# texturas (RIDs do RenderingDevice)
var gas: Array[RID] = []
var vel: Array[RID] = []
## só na grade escalonada: velocidade no centro das células (antes das forças, depois
## das fontes, depois do confinamento). centered[0] é o que brasas e materiais leem.
var centered: Array[RID] = []
## "mac" = velocidade nas faces (projeção exata) · "colocada" = no centro, como no original
var solver := "mac"
var prs: Array[RID] = []
var light: Array[RID] = []
var light_far: Array[RID] = []
var vis: Array[RID] = []
var gas_tmp: RID
var curl_tex: RID
var rhs_tex: RID
var moon_tex: RID
var light_src: RID
var body_tex: RID
var body_texture: Texture3DRD
var noise_tex: RID
var lut_rd: RID

# para materiais e partículas
var lut_texture: ImageTexture
var noise_texture: Texture3DRD
var light_texture: Texture3DRD
var light_far_texture: Texture3DRD
var vel_texture: Texture3DRD
var gas_texture: Texture3DRD
var vis_texture: Texture3DRD

## Cena de ray tracing (pode ser nula ou não suportada: aí a luz do fogo fica sem sombra).
var rt: RtScene
## 0 = luz do fogo sem sombra (como no original) · 1 = sombra total do ray tracing
var rt_strength := 0.0

var gas_passes: Array[GpuKit.Pass] = []
var vel_passes: Array[GpuKit.Pass] = []
var light_passes: Array[GpuKit.Pass] = []

## Por bloco (tocha): emissão total e centro da emissão (coordenadas da simulação),
## lidos de volta de forma assíncrona depois de cada relight. Só com quality.tile_light.
var tile_emission := PackedFloat32Array()
var tile_center := PackedVector3Array()
var _tile_pass: GpuKit.Pass
var _tile_buf: RID
var _tile_pending := false

var _params: RID
var _diag_pass: GpuKit.Pass
var _diag_buf: RID
var _wind_dir: Vector3


func _init(p_kit: GpuKit, p_quality: Dictionary, p_rt: RtScene = null) -> void:
	kit = p_kit
	quality = p_quality
	rt = p_rt
	solver = str(quality.get("solver", "mac"))
	if solver == "mac":
		# Com a projeção exata a expansão do gás age por inteiro (na grade colocada cerca
		# de metade se perdia) e os redemoinhos sobrevivem sozinhos: os valores do
		# original foram reduzidos olhando o resultado (ver docs/media/mac-comparacao.png).
		u.expansion = 0.8
		u.turbulence = 38.0
		u.confine = 18.0
	rt_strength = 0.85 if (rt != null and rt.supported) else 0.0
	grid = quality.grid
	cells = grid.x * grid.y * grid.z
	_wind_dir = Vector3(FireConfig.JET_DIR.x, 0.0, FireConfig.JET_DIR.z).normalized()
	# cena com outra caixa (corredor): quality traz a caixa, os blocos e os ajustes do solver
	box_min = quality.get("box_min", box_min)
	box_size = quality.get("box_size", box_size)
	tiles = int(quality.get("tiles", 1))
	tile_w = box_size.x / tiles if tiles > 1 else 0.0
	noise_freq = float(quality.get("noise_freq", 1.0))
	noise_rate = float(quality.get("noise_rate", 1.0))
	body_scale = float(quality.get("body_scale", 1.0))
	_wind_dir = quality.get("wind_dir", _wind_dir)
	var overrides: Dictionary = quality.get("u", {})
	for k: String in overrides:
		u[k] = overrides[k]

	var half := Vector3i(grid.x >> 1, grid.y >> 1, grid.z >> 1)
	var quarter := Vector3i(grid.x >> 2, grid.y >> 2, grid.z >> 2)
	var eighth := Vector3i(grid.x >> 3, grid.y >> 3, grid.z >> 3)

	# ---- campos ---------------------------------------------------------
	lut_texture = Blackbody.create_lut()
	lut_rd = RenderingServer.texture_get_rd_texture(lut_texture.get_rid())
	noise_tex = NoiseField.create(kit)

	gas = [_field(grid, "gasA"), _field(grid, "gasB")]
	gas_tmp = _field(grid, "gasTmp")
	vel = [_field(half, "velA"), _field(half, "velB")]
	if solver == "mac":
		vel.append(_field(half, "velC"))
		centered = [_field(half, "centerA"), _field(half, "centerB"), _field(half, "centerC")]
	prs = [_field(half, "prsA", GpuKit.F_R32F), _field(half, "prsB", GpuKit.F_R32F)]
	rhs_tex = _field(half, "rhs", GpuKit.F_RG32F)
	curl_tex = _field(half, "curl")
	moon_tex = _field(half, "moonT")
	light = [_field(quarter, "lightA"), _field(quarter, "lightB")]
	light_src = _field(quarter, "lightSrc")
	light_far = [_field(eighth, "farA"), _field(eighth, "farB")]
	vis = [_field(quarter, "visA"), _field(quarter, "visB")]

	# forma real do corpo que queima: distância com sinal num volume 3D, escrito pelo
	# corpo ativo (jump flooding a partir dos vértices) -> o fogo contorna o que sobrou dele
	body_tex = _field(BODY_RES, "body")
	body_texture = GpuKit.as_texture_3d(body_tex)

	noise_texture = GpuKit.as_texture_3d(noise_tex)
	light_texture = GpuKit.as_texture_3d(light[0])
	light_far_texture = GpuKit.as_texture_3d(light_far[0])
	vel_texture = GpuKit.as_texture_3d(centered[0] if solver == "mac" else vel[0])
	# o gás para materiais (o aço do corredor reflete a chama de verdade)
	gas_texture = GpuKit.as_texture_3d(gas[0])
	vis_texture = GpuKit.as_texture_3d(vis[0])

	_params = kit.uniform_buffer(_pack_params())

	_build_passes(half, quarter, eighth)
	ready = kit.ok


func _field(size: Vector3i, field_name: String, format: RenderingDevice.DataFormat = GpuKit.F_RGBA16F) -> RID:
	var rid := kit.texture_3d(size, format, field_name)
	kit.clear_3d(rid, size, format)
	return rid


func _build_passes(half: Vector3i, quarter: Vector3i, eighth: Vector3i) -> void:
	var lin := kit.linear_clamp
	var rep := kit.linear_repeat
	var g := GpuKit.groups_3d(grid)
	var v := GpuKit.groups_3d(half)
	var q4 := GpuKit.groups_3d(quarter)
	var q8 := GpuKit.groups_3d(eighth)
	var T := func(rid: RID) -> RDUniform: return GpuKit.tex(lin, rid)
	var noise := func() -> RDUniform: return GpuKit.tex(rep, noise_tex)
	var shape := func() -> RDUniform: return GpuKit.tex(lin, body_tex)
	var lut := func() -> RDUniform: return GpuKit.tex(lin, lut_rd)
	var ubo := func() -> RDUniform: return GpuKit.ubo(_params)

	# ---- gás ---------------------------------------------------------
	# Na grade escalonada o gás pode ler a velocidade direto das faces (3 amostras por
	# leitura) ou do campo já levado ao centro (1 amostra). Medido no inferno: o centro
	# custa 0,7 ms a menos por passo e o resultado visual é equivalente, então é o padrão.
	var gas_faces: bool = solver == "mac" and str(quality.get("gas_velocity", "centro")) == "faces"
	var gd := {"MAC": 1} if gas_faces else {}
	var gv: RID = centered[0] if (solver == "mac" and not gas_faces) else vel[0]
	if quality.mac:
		gas_passes.append(kit.make_pass("gas_forward", [ubo.call(), T.call(light_far[0]), T.call(gas[0]), T.call(gv), noise.call(), GpuKit.img(gas_tmp)], g, gd, "gasForward"))
		gas_passes.append(kit.make_pass("gas_correct", [ubo.call(), T.call(light_far[0]), T.call(gas[0]), T.call(gas_tmp), T.call(gv), noise.call(), GpuKit.img(gas[1])], g, gd, "gasCorrect"))
	else:
		# presets leves: advecção semi-Lagrangiana direta (um passe a menos, gás um pouco mais borrado)
		gas_passes.append(kit.make_pass("gas_forward", [ubo.call(), T.call(light_far[0]), T.call(gas[0]), T.call(gv), noise.call(), GpuKit.img(gas[1])], g, gd, "gasAdvect"))
	gas_passes.append(kit.make_pass("gas_sources", [ubo.call(), T.call(light_far[0]), T.call(gas[1]), T.call(gv), noise.call(), shape.call(), GpuKit.img(gas[0])], g, gd, "gasSources"))

	# ---- velocidade ----------------------------------------------------
	var near := kit.nearest_clamp
	var N := func(rid: RID) -> RDUniform: return GpuKit.tex(near, rid)
	if solver == "mac":
		# Grade escalonada. vel = faces [0 final, 1 advectado, 2 com as forças];
		# centered = centro [0 antes das forças, 1 depois das fontes, 2 depois do confinamento].
		# As forças continuam no centro (mesmos kernels); só a variação delas vai para as faces.
		vel_passes.append(kit.make_pass("mac_advect", [ubo.call(), T.call(vel[0]), GpuKit.img(vel[1])], v, {}, "macAdvect"))
		vel_passes.append(kit.make_pass("mac_center", [N.call(vel[1]), GpuKit.img(centered[0])], v, {}, "macCenterAdvected"))
		vel_passes.append(kit.make_pass("vel_sources", [ubo.call(), T.call(centered[0]), T.call(gas[0]), noise.call(), shape.call(), GpuKit.img(centered[1])], v, {}, "velSources"))
		vel_passes.append(kit.make_pass("vel_curl", [ubo.call(), T.call(centered[1]), GpuKit.img(curl_tex)], v, {}, "curl"))
		vel_passes.append(kit.make_pass("vel_confine", [ubo.call(), T.call(curl_tex), T.call(centered[1]), T.call(gas[0]), noise.call(), GpuKit.img(centered[2])], v, {}, "confine"))
		vel_passes.append(kit.make_pass("mac_to_faces", [ubo.call(), N.call(vel[1]), N.call(centered[0]), N.call(centered[2]), shape.call(), GpuKit.img(vel[2])], v, {}, "macToFaces"))
		vel_passes.append(kit.make_pass("mac_divergence", [ubo.call(), N.call(vel[2]), N.call(prs[0]), shape.call(), GpuKit.img(prs[1]), GpuKit.img(rhs_tex)], v, {}, "macDivergence"))
	else:
		vel_passes.append(kit.make_pass("vel_advect", [ubo.call(), T.call(vel[0]), GpuKit.img(vel[1])], v, {}, "advectVel"))
		vel_passes.append(kit.make_pass("vel_sources", [ubo.call(), T.call(vel[1]), T.call(gas[0]), noise.call(), shape.call(), GpuKit.img(vel[0])], v, {}, "velSources"))
		vel_passes.append(kit.make_pass("vel_curl", [ubo.call(), T.call(vel[0]), GpuKit.img(curl_tex)], v, {}, "curl"))
		vel_passes.append(kit.make_pass("vel_confine", [ubo.call(), T.call(curl_tex), T.call(vel[0]), T.call(gas[0]), noise.call(), GpuKit.img(vel[1])], v, {}, "confine"))
		vel_passes.append(kit.make_pass("vel_divergence", [ubo.call(), T.call(vel[1]), GpuKit.tex(near, prs[0]), shape.call(), GpuKit.img(prs[1]), GpuKit.img(rhs_tex)], v, {}, "divergence"))

	var jd := {"MAC": 1} if solver == "mac" else {}
	var odd := kit.make_pass("vel_jacobi", [ubo.call(), GpuKit.tex(near, prs[1]), GpuKit.tex(near, rhs_tex), GpuKit.img(prs[0])], v, jd, "jacobiOdd")
	var even := kit.make_pass("vel_jacobi", [ubo.call(), GpuKit.tex(near, prs[0]), GpuKit.tex(near, rhs_tex), GpuKit.img(prs[1])], v, jd, "jacobiEven")
	var iterations: int = quality.jacobi
	for i in range(0, iterations, 2):
		vel_passes.append(odd)
		vel_passes.append(even)
	vel_passes.append(odd)
	if solver == "mac":
		vel_passes.append(kit.make_pass("mac_project", [ubo.call(), N.call(prs[0]), N.call(rhs_tex), N.call(vel[2]), GpuKit.img(vel[0])], v, {}, "macProject"))
		vel_passes.append(kit.make_pass("mac_center", [N.call(vel[0]), GpuKit.img(centered[0])], v, {}, "macCenterFinal"))
	else:
		vel_passes.append(kit.make_pass("vel_project", [ubo.call(), GpuKit.tex(near, prs[0]), GpuKit.tex(near, rhs_tex), T.call(vel[1]), GpuKit.img(vel[0])], v, {}, "project"))

	# ---- luz -------------------------------------------------------------
	light_passes.append(kit.make_pass("light_moon", [ubo.call(), T.call(gas[0]), GpuKit.img(moon_tex)], v, {}, "moonShadow"))
	light_passes.append(kit.make_pass("light_gather", [ubo.call(), T.call(gas[0]), noise.call(), shape.call(), lut.call(), GpuKit.img(light_src)], q4, {}, "lightGather"))
	# sombra da luz do fogo por ray tracing: dois passes por frame (ping-pong que
	# acumula no tempo e termina no índice 0)
	if rt != null and rt.supported:
		var near_rt := kit.nearest_clamp
		light_passes.append(kit.make_pass("light_rt", [ubo.call(), GpuKit.accel(rt.tlas), T.call(light_src), GpuKit.tex(near_rt, vis[0]), GpuKit.img(vis[1])], q4, {"PASS_INDEX": 0}, "lightRtA"))
		light_passes.append(kit.make_pass("light_rt", [ubo.call(), GpuKit.accel(rt.tlas), T.call(light_src), GpuKit.tex(near_rt, vis[1]), GpuKit.img(vis[0])], q4, {"PASS_INDEX": 1}, "lightRtB"))

	var a := kit.make_pass("light_diffuse", [T.call(light_src), T.call(light[0]), GpuKit.img(light[1])], q4, {}, "lightDiffuseA")
	var b := kit.make_pass("light_diffuse", [T.call(light_src), T.call(light[1]), GpuKit.img(light[0])], q4, {}, "lightDiffuseB")
	for i in 6:
		light_passes.append(a)
		light_passes.append(b)
	var c := kit.make_pass("light_far", [T.call(light_far[0]), T.call(light[0]), GpuKit.img(light_far[1])], q8, {}, "lightFarA")
	var d := kit.make_pass("light_far", [T.call(light_far[1]), T.call(light[0]), GpuKit.img(light_far[0])], q8, {}, "lightFarB")
	for i in 6:
		light_passes.append(c)
		light_passes.append(d)

	if quality.get("tile_light", false):
		var zero := PackedFloat32Array()
		zero.resize(tiles * 4)
		zero.fill(0.0)
		_tile_buf = kit.storage_buffer(zero.to_byte_array())
		_tile_pass = kit.make_pass("tile_light", [ubo.call(), GpuKit.tex(near, light_src), GpuKit.ssbo(_tile_buf)], Vector3i(tiles, 1, 1), {}, "tileLight")
		tile_emission.resize(tiles)
		tile_center.resize(tiles)


## Espelho do bloco SimParams de inc/sim_common.glslinc (std140, só vec4).
func _pack_params() -> PackedByteArray:
	var b := box_min
	var s := box_size
	var moon := FireConfig.MOON_DIR
	var bmin: Vector3 = body.min
	var bsize: Vector3 = body.size
	var f := PackedFloat32Array([
		b.x, b.y, b.z, FireConfig.SIM_DT,
		s.x, s.y, s.z, time,
		mouth.x, mouth.y, mouth.z, FireConfig.JET_REACH,
		jet_dir.x, jet_dir.y, jet_dir.z, u.jet_speed,
		u.jet_front, u.jet_tail, u.jet_r0, u.jet_r1,
		u.impact, u.fuel_rich, u.burn_rate, u.heat,
		u.soot_yield, u.expansion, u.cool, u.soot_fade,
		u.buoyancy, u.weight, u.drag, u.wind,
		u.push, u.confine, u.subgrid, u.viscosity,
		u.turbulence, u.wrap * float(body.wrap_gain), u.rock_radius, u.rock_smoke,
		bmin.x, bmin.y, bmin.z, FireConfig.LUT_TMAX,
		bsize.x, bsize.y, bsize.z, float(body.margin),
		rock_center.x, rock_center.y, rock_center.z, u.mouth_smoke * u.mouth_smoke_gain,
		float(body.bounce), float(body.fuel), float(body.soot), 1.0 if body.active else 0.0,
		moon.x, moon.y, moon.z, u.sway,
		_wind_dir.x, _wind_dir.y, _wind_dir.z, u.sway_rate,
		tile_w, noise_freq, noise_rate, body_scale,
	])
	return f.to_byte_array()


## Solta as Texture3DRD antes de o kit liberar as texturas do RD.
func dispose() -> void:
	ready = false
	for t: Texture3DRD in [noise_texture, light_texture, light_far_texture, vel_texture, vis_texture, body_texture, gas_texture]:
		if t != null:
			t.texture_rd_rid = RID()


## Um passo de 1/60 s. Chamar na thread de render (RenderingServer.call_on_render_thread).
func step() -> void:
	if not ready:
		return
	time = fmod(frame * FireConfig.SIM_DT, 4096.0)
	kit.update_buffer(_params, _pack_params())
	kit.rd.capture_timestamp("fire:gas")
	kit.run_all(gas_passes)
	kit.rd.capture_timestamp("fire:velocity")
	kit.run_all(vel_passes)
	kit.rd.capture_timestamp("fire:sim_end")
	frame += 1


## Sombra do luar, coleta e difusão da luz do fogo: uma vez por frame que teve passo.
func relight() -> void:
	if not ready:
		return
	kit.rd.capture_timestamp("fire:lights")
	kit.run_all(light_passes)
	if _tile_pass != null and not _tile_pending:
		kit.run(_tile_pass)
		_tile_pending = true
		kit.rd.buffer_get_data_async(_tile_buf, _on_tile_light)
	kit.rd.capture_timestamp("fire:lights_end")


func _on_tile_light(bytes: PackedByteArray) -> void:
	_tile_pending = false
	if not ready:
		return
	var f := bytes.to_float32_array()
	for k in mini(tiles, f.size() / 4):
		var e := f[k * 4]
		tile_emission[k] = e
		if e > 1e-6:
			tile_center[k] = Vector3(f[k * 4 + 1], f[k * 4 + 2], f[k * 4 + 3]) / e


## Diagnóstico (leitura síncrona: só para medir, nunca no laço normal). Devolve a
## divergência RMS (1/s) nas células livres antes e depois da projeção de pressão, e o
## resíduo RMS do solver de Poisson (quanto o Jacobi ficou longe de convergir).
func measure_divergence() -> Dictionary:
	if _diag_pass == null:
		var zero := PackedFloat32Array()
		zero.resize(64 * 4)
		zero.fill(0.0)
		_diag_buf = kit.storage_buffer(zero.to_byte_array())
		var near := kit.nearest_clamp
		_diag_pass = kit.make_pass("diag_divergence", [
			GpuKit.ubo(_params), GpuKit.tex(near, vel[0]), GpuKit.tex(near, rhs_tex), GpuKit.tex(near, prs[0]), GpuKit.ssbo(_diag_buf)],
			Vector3i(1, 1, 1), {"MAC": 1} if solver == "mac" else {})
	kit.run(_diag_pass)
	var f := kit.rd.buffer_get_data(_diag_buf).to_float32_array()
	var before := 0.0
	var after := 0.0
	var count := 0.0
	var solver := 0.0
	for t in 64:
		before += f[t * 4]
		after += f[t * 4 + 1]
		count += f[t * 4 + 2]
		solver += f[t * 4 + 3]
	count = maxf(count, 1.0)
	return {"before": sqrt(before / count), "after": sqrt(after / count), "solver": sqrt(solver / count), "cells": int(count)}


## Diagnóstico do volume do corpo (--diag): leitura síncrona, só para teste.
func measure_body() -> Dictionary:
	var bytes := kit.rd.texture_get_data(body_tex, 0)
	var inside := 0
	var empty := 0
	var near_surface := 0
	var lo := INF
	var hi := -INF
	var burning := 0
	for i in range(0, bytes.size(), 8):
		var sd := bytes.decode_half(i)
		lo = minf(lo, sd)
		hi = maxf(hi, sd)
		if sd < 0.0:
			inside += 1
		elif sd < 0.1:
			near_surface += 1
		if sd >= 8.9:
			empty += 1
		if bytes.decode_half(i + 4) > 0.05:
			burning += 1
	# fatia horizontal na metade da altura e vertical no meio (vermelho dentro, azul fora)
	var res := BODY_RES
	var img := Image.create(res.x * 2, res.z, false, Image.FORMAT_RGB8)
	for a in res.x:
		for b in res.z:
			var h := bytes.decode_half(((b * res.y + res.y / 2) * res.x + a) * 8)
			var v := bytes.decode_half(((res.z / 2 * res.y + (res.y - 1 - b)) * res.x + a) * 8)
			img.set_pixel(a, b, Color(clampf(-h, 0, 1), clampf(1.0 - absf(h) * 8.0, 0, 1) * 0.6, clampf(h, 0, 1)))
			img.set_pixel(res.x + a, b, Color(clampf(-v, 0, 1), clampf(1.0 - absf(v) * 8.0, 0, 1) * 0.6, clampf(v, 0, 1)))
	img.save_png("user://body_slice.png")
	return {"inside": inside, "near": near_surface, "empty": empty, "min": lo, "max": hi, "burning": burning}


## Diagnóstico (--diag): temperatura do gás e velocidade em x ao longo de uma reta em x que
## passa por `at` (de at.x + x0 a at.x + x1, a cada `step` m). Mostra se o fogo atravessa
## o alvo: atrás de um corpo inteiro o gás tem de ser frio e a velocidade, fraca.
func measure_axis(at: Vector3, x0: float, x1: float, step: float) -> Array:
	var gas_bytes := kit.rd.texture_get_data(gas[0], 0)
	var vel_bytes := kit.rd.texture_get_data(vel[0], 0)
	var vgrid := Vector3i(maxi(grid.x / 2, 1), maxi(grid.y / 2, 1), maxi(grid.z / 2, 1))
	var out := []
	var x := x0
	while x <= x1 + 1e-4:
		var p := at + Vector3(x, 0, 0)
		var g := Vector3i(((p - box_min) / box_size * Vector3(grid)).floor())
		var v := Vector3i(((p - box_min) / box_size * Vector3(vgrid)).floor())
		var temp := 0.0
		var speed := 0.0
		if g.x >= 0 and g.y >= 0 and g.z >= 0 and g.x < grid.x and g.y < grid.y and g.z < grid.z:
			temp = gas_bytes.decode_half(((g.z * grid.y + g.y) * grid.x + g.x) * 8 + 2)
		if v.x >= 0 and v.y >= 0 and v.z >= 0 and v.x < vgrid.x and v.y < vgrid.y and v.z < vgrid.z:
			speed = vel_bytes.decode_half(((v.z * vgrid.y + v.y) * vgrid.x + v.x) * 8)
		out.append([x, temp, speed])
		x += step
	# corte horizontal da temperatura (5 × 5 m em volta de `at`, de cima, x para a direita)
	# com o corpo em azul: user://gas_slice.png
	var res := 250
	var img := Image.create(res, res, false, Image.FORMAT_RGB8)
	for a in res:
		for b in res:
			var p := at + Vector3(-2.5 + 5.0 * a / res, 0, -2.5 + 5.0 * b / res)
			var g := Vector3i(((p - box_min) / box_size * Vector3(grid)).floor())
			var temp := 0.0
			if g.x >= 0 and g.z >= 0 and g.x < grid.x and g.z < grid.z and g.y >= 0 and g.y < grid.y:
				temp = gas_bytes.decode_half(((g.z * grid.y + g.y) * grid.x + g.x) * 8 + 2)
			var k := clampf(temp / 1.8, 0.0, 1.0)
			img.set_pixel(a, b, Color(k, k * k * 0.75, k * k * k * 0.3))
	img.save_png("user://gas_slice.png")
	# corte vertical (plano z = at.z, 5 m de largura × 4 m de altura a partir do chão)
	var img_v := Image.create(res, res * 4 / 5, false, Image.FORMAT_RGB8)
	for a in res:
		for b in res * 4 / 5:
			var p := Vector3(at.x - 2.5 + 5.0 * a / res, 4.0 - 5.0 * b / res, at.z)
			var g := Vector3i(((p - box_min) / box_size * Vector3(grid)).floor())
			var temp := 0.0
			if g.x >= 0 and g.z >= 0 and g.x < grid.x and g.z < grid.z and g.y >= 0 and g.y < grid.y:
				temp = gas_bytes.decode_half(((g.z * grid.y + g.y) * grid.x + g.x) * 8 + 2)
			var k := clampf(temp / 1.8, 0.0, 1.0)
			img_v.set_pixel(a, b, Color(k, k * k * 0.75, k * k * k * 0.3))
	img_v.save_png("user://gas_slice_v.png")
	return out


## Só o gás ou só a velocidade (para medir cada etapa em separado).
func run_stage(stage: String) -> void:
	match stage:
		"gas":
			kit.run_all(gas_passes)
		"velocity":
			kit.run_all(vel_passes)
		"lights":
			kit.run_all(light_passes)
