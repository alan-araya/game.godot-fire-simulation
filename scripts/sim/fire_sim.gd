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

const SHAPE_SIZE := Vector2i(64, 24)

## Ajustes expostos no painel (tecla G): [chave, rótulo, mínimo, máximo]
const TUNABLES: Array = [
	["jet_speed", "velocidade do jato", 5.0, 70.0], ["jet_r0", "raio na boca", 0.1, 1.0], ["jet_r1", "raio no alvo", 0.3, 2.5],
	["fuel_rich", "combustível do sopro", 0.1, 1.5], ["burn_rate", "taxa de queima", 0.3, 8.0], ["heat", "calor liberado", 0.2, 3.0],
	["expansion", "expansão do gás", 0.0, 6.0], ["cool", "resfriamento", 0.1, 5.0], ["soot_yield", "fumaça do fogo", 0.0, 5.0],
	["soot_fade", "dissipação da fumaça", 0.0, 2.0], ["buoyancy", "empuxo", 0.0, 12.0], ["wind", "vento", 0.0, 20.0],
	["push", "empurrão pós-impacto", 0.0, 20.0], ["confine", "redemoinhos", 0.0, 80.0], ["turbulence", "turbulência", 0.0, 150.0],
	["subgrid", "rasgo fino", 0.0, 20.0], ["viscosity", "viscosidade", 0.0, 0.3], ["wrap", "abraço na pedra", 0.0, 60.0],
	["mouth_smoke_gain", "fumaça na boca ao parar", 0.0, 4.0],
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
	"push": 4.0,
	"confine": 26.0,
	"subgrid": 8.0,
	"viscosity": 0.03,
	"turbulence": 55.0,
	"wrap": 22.0,
	# pedra
	"rock_radius": FireConfig.ROCK_RADIUS,
	"rock_smoke": 0.0,
	# boca
	"mouth_smoke": 0.0,       # envelope (0..1) calculado no main quando o sopro para
	"mouth_smoke_gain": 1.0,  # quanto dessa fumaça entra na simulação
}
var mouth: Vector3 = FireConfig.MOUTH_POS
var jet_dir: Vector3 = FireConfig.JET_DIR
var rock_center: Vector3 = FireConfig.ROCK_CENTER
var time := 0.0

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
var shape_tex: RID
var noise_tex: RID
var lut_rd: RID

# para materiais e partículas
var lut_texture: ImageTexture
var noise_texture: Texture3DRD
var light_texture: Texture3DRD
var light_far_texture: Texture3DRD
var vel_texture: Texture3DRD
var vis_texture: Texture3DRD

## Cena de ray tracing (pode ser nula ou não suportada: aí a luz do fogo fica sem sombra).
var rt: RtScene
## 0 = luz do fogo sem sombra (como no original) · 1 = sombra total do ray tracing
var rt_strength := 0.0

var gas_passes: Array[GpuKit.Pass] = []
var vel_passes: Array[GpuKit.Pass] = []
var light_passes: Array[GpuKit.Pass] = []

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

	# forma real da pedra: raio (m) por direção a partir da base (azimute × elevação),
	# gravado pela pedra que derrete -> o fogo contorna o que sobrou dela
	shape_tex = kit.texture_2d(SHAPE_SIZE, GpuKit.F_RGBA16F, "rockShape")
	kit.clear_2d(shape_tex, SHAPE_SIZE)

	noise_texture = GpuKit.as_texture_3d(noise_tex)
	light_texture = GpuKit.as_texture_3d(light[0])
	light_far_texture = GpuKit.as_texture_3d(light_far[0])
	vel_texture = GpuKit.as_texture_3d(centered[0] if solver == "mac" else vel[0])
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
	var shape := func() -> RDUniform: return GpuKit.tex(kit.linear_wrap_u, shape_tex)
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


## Espelho do bloco SimParams de inc/sim_common.glslinc (std140, só vec4).
func _pack_params() -> PackedByteArray:
	var b := FireConfig.BOX_MIN
	var s := FireConfig.BOX_SIZE
	var base := Vector3(FireConfig.ROCK_CENTER.x, 0.0, FireConfig.ROCK_CENTER.z)
	var moon := FireConfig.MOON_DIR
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
		u.turbulence, u.wrap, u.rock_radius, u.rock_smoke,
		base.x, base.y, base.z, FireConfig.LUT_TMAX,
		rock_center.x, rock_center.y, rock_center.z, u.mouth_smoke * u.mouth_smoke_gain,
		moon.x, moon.y, moon.z, 0.0,
		_wind_dir.x, _wind_dir.y, _wind_dir.z, 0.0,
	])
	return f.to_byte_array()


## Solta as Texture3DRD antes de o kit liberar as texturas do RD.
func dispose() -> void:
	ready = false
	for t: Texture3DRD in [noise_texture, light_texture, light_far_texture, vel_texture, vis_texture]:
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
	kit.rd.capture_timestamp("fire:lights_end")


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


## Só o gás ou só a velocidade (para medir cada etapa em separado).
func run_stage(stage: String) -> void:
	match stage:
		"gas":
			kit.run_all(gas_passes)
		"velocity":
			kit.run_all(vel_passes)
		"lights":
			kit.run_all(light_passes)
