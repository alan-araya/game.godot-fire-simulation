class_name Burnable
extends Node3D
## Um corpo que queima: malha com calor, derretimento e queima por vértice na GPU.
##
## Como usar num projeto: instancie um prefab de scenes/burnables/ (ou monte um: um
## Burnable com o modelo importado como filho e um BurnableMaterial), chame setup() com
## a simulação e, a cada atualização, update() e apply_to_sim(). O nó lê as malhas filhas
## (MeshInstance3D) na posição em que está, junta os vértices repetidos nas costuras de UV
## e monta a vizinhança de cada vértice; a malha original fica escondida e o corpo desenha
## a sua própria, deformada na GPU.
##
## O que o modelo precisa: uma superfície fechada (2-variedade, normais para fora), com
## vértices mais ou menos uniformes (aresta média de 2,5 a 4 cm) e de 10 a 30 mil vértices
## depois de soldar. O calor conduz pelas arestas: malha muito irregular conduz torto.
##
## Partes: malhas dentro de um BurnablePart usam o material dele (o boneco tem um por
## segmento; o escudo dele, madeira e ferro). O calor médio de cada parte sai da GPU
## (part_heat, para o HUD; a textura de partes, para o material do boneco).
##
## Contato: partes encostadas (a mão no escudo, a coxa no tronco) trocam calor pelo par de
## vértices mais próximos (até CONTACT_DIST), com a velocidade `contact_conductance` do material.
##
## Eventos: num corpo com partes, a GPU mede a cada atualização quanto fogo toca cada parte
## (gás quente logo fora da pele e jato direto, já com a sombra de quem está na frente). Os
## sinais abaixo saem no quadro seguinte à leitura; FireReceiver é o modelo de quem os recebe.
##
## Giro: com `rotatable`, set_yaw() gira o corpo em volta do eixo vertical que passa pela
## base; o calor de cada vértice vai junto (o lado que esquentou continua quente).
##
## Pela GPU, por atualização (30 Hz): body_step (calor, queima, derretimento) →
## body_finalize (normais) → body_parts (calor por parte) → a cada 3 atualizações o volume
## de distância que a simulação lê (body_seed → body_jfa × 7 → body_resolve em
## FireSim.body_tex) → estatística lida de volta de forma assíncrona (quanto sobrou, pico
## de calor, de onde cai material).

const BODY_SHADER := preload("res://shaders/spatial/burnable.gdshader")
const POOL_SHADER := preload("res://shaders/spatial/lava_pool.gdshader")

const TEX_W := 256
const DRIPS := 220
const STAT_THREADS := 64
## Igual a NB_STRIDE / NB_MAX em inc/body_common.glslinc.
const NB_STRIDE := 12
const NB_MAX := 10
const JFA_STEPS: Array[int] = [32, 16, 8, 4, 2, 1, 1]
## Igual a MAX_PARTS em inc/body_common.glslinc.
const MAX_PARTS := 24
## vec4 do bloco BodyParams (9 fixos + 3 da pose + 4 por parte)
const PARAM_VEC4S := 12 + MAX_PARTS * 4
## floats por parte lidos de volta (3 vec4, ver body_parts.comp)
const PART_FLOATS := 12
## Partes de materiais com contato a até esta distância (m) trocam calor.
const CONTACT_DIST := 0.035
## Temperatura do gás que a simulação chama de 1 (°C): a escala do fogo. Um material com
## hud_celsius igual a esta tem o calor na mesma escala do gás (o boneco e o escudo dele).
const GAS_CELSIUS := 1600.0
## Atingido: tem gás acima de HIT_GAS (~260 °C) na pele e, além disso, o jato bate de frente
## (média acima de HIT_JET) ou HIT_TOUCH da pele está nesse gás. Deixa de ser atingido abaixo
## da metade dos três.
const HIT_GAS := 0.15
const HIT_JET := 0.1
const HIT_TOUCH := 0.08
## Segundos abaixo dos limites antes de o fogo "sair" da parte (o gás tremula na borda).
const HIT_RELEASE := 0.4

## O fogo começou a tocar a parte (BurnablePart, ou o próprio Burnable na parte 0).
## `info` é a linha de part_report() da parte.
signal fire_hit(part: Node3D, info: Dictionary)
## O fogo parou de tocar a parte.
signal fire_hit_ended(part: Node3D, info: Dictionary)
## A parte mudou de faixa de temperatura (BurnablePart.HeatState: frio → ... → em chamas).
signal part_state_changed(part: Node3D, old_state: int, new_state: int, info: Dictionary)
## A parte pegou fogo / apagou.
signal part_ignited(part: Node3D, info: Dictionary)
signal part_extinguished(part: Node3D, info: Dictionary)
## A cada leitura da GPU (~30 Hz enquanto há fogo ou calor): part_report() e o tempo desde a
## anterior. É o ponto para dano contínuo.
signal parts_heated(report: Array[Dictionary], dt: float)

## Física e aparência (assets/burnables/*.tres).
@export var burn_material: BurnableMaterial
## Folga (m) do volume de distância em volta do corpo. O volume tem 64³ voxels: num corpo
## pequeno (a ponta da tocha) a folga pequena dá voxels de milímetros.
@export_range(0.02, 1.0, 0.01) var vol_pad := 0.5
## Pode girar em volta do eixo vertical (set_yaw): o volume de distância cobre o círculo do
## giro inteiro, para não ter de mudar de lugar.
@export var rotatable := false

# ---- estado lido pelo resto do projeto ----------------------------------
var melted := 0.0       # derretido ou consumido (0..1)
var peak_heat := 0.0
var avg_heat := 0.0
var burning := 0.0      # fração acesa (madeira)
var done := false
var smoke := 0.0
var glow := 0.0
var exposure := 0.0
var obstacle_radius := 1.0     # do centro até a superfície, do lado da boca
var obstacle_center := Vector3.ZERO
var hot_point := Vector3.ZERO
var vertex_count := 0
var volume_min := Vector3.ZERO
var volume_size := Vector3.ONE
var active := false
## metade do tamanho do corpo (as brasas nascem em volta dele)
var extent := Vector3.ONE
## partes: {material, label, node}; a 0 é a do próprio Burnable
var parts: Array[Dictionary] = []
## por parte, lido da GPU: calor médio, calor máximo, queima média, pico médio já alcançado
var part_heat := PackedFloat32Array()
var part_max := PackedFloat32Array()
var part_burn := PackedFloat32Array()
var part_peak := PackedFloat32Array()
## por parte: gás médio e máximo logo fora da pele (escala da simulação), jato direto médio e
## máximo (0..~1,2, já com o impacto e a sombra), fração da pele dentro do fogo
var part_gas := PackedFloat32Array()
var part_gas_max := PackedFloat32Array()
var part_jet := PackedFloat32Array()
var part_jet_max := PackedFloat32Array()
var part_touch := PackedFloat32Array()
## por parte, na CPU: faixa de temperatura (BurnablePart.HeatState), atingida, acesa
var part_state := PackedInt32Array()
var part_hit := PackedByteArray()
var part_lit := PackedByteArray()
## giro atual (rad) em volta do eixo vertical da base
var yaw := 0.0
## vértices encostados em outra parte (trocam calor por contato)
var contact_vertices := 0

var kit: GpuKit
var sim: FireSim
var rt: RtScene
var _rt_id := -1

# ---- fonte -----------------------------------------------------------------
var _positions := PackedVector3Array()   # vértices soldados (mundo)
var _jitter := PackedFloat32Array()
var _vertex_part := PackedInt32Array()   # parte de cada vértice soldado
var _sim_tris := PackedInt32Array()      # triângulos nos vértices soldados (ordem do Godot)
var _render := {}                         # vertex, normal, uv, sim_index, index
var _adjacency := PackedInt32Array()
var _tex_size := Vector2i.ONE
var _center0 := Vector3.ZERO
var _front0 := 1.0
var _base_point := Vector3.ZERO
var _pose := Transform3D.IDENTITY
var _front_dirty := 0.0

var _mesh: ArrayMesh
var _mesh_instance: MeshInstance3D
var _material: ShaderMaterial
var _materials: Array[ShaderMaterial] = []   # um por superfície (um por material das partes)
var _pool: MeshInstance3D
var _pool_material: ShaderMaterial
var _drips: MultiMesh
var _drips_node: MultiMeshInstance3D

# ---- GPU -------------------------------------------------------------------
var _params: RID
var _static_buf: RID
var _rest_buf: RID
var _parts_tex: RID
var _parts_buf: RID
var _state: Array[RID] = []
var _normal_tex: RID
var _base_normal_tex: RID
var _stats_buf: RID
var _step_a: GpuKit.Pass
var _step_b: GpuKit.Pass
var _finalize_pass: GpuKit.Pass
var _finalize_base_pass: GpuKit.Pass
var _stats_pass: GpuKit.Pass
var _pose_pass: GpuKit.Pass
var _parts_pass: GpuKit.Pass
var _rt_pass: GpuKit.Pass
var _volume_passes: Array[GpuKit.Pass] = []
var _textures: Array = []

var _pool_temp := 0.0
var _finish := 0.0
var _tick := 0
var _epoch := 0
var _stats_pending := false
var _parts_pending := false
var _parts_seq := 0         # leituras de partes que chegaram da GPU
var _parts_seen := 0        # leituras de partes já transformadas em sinais
var _parts_time := 0.0
var _part_calm := PackedFloat32Array()   # por parte: segundos sem fogo desde o último toque
var _hot_valid := false
var _hot_normal := Vector3.UP
var _noise := FastNoiseLite.new()

var _drip_pos := PackedVector3Array()
var _drip_vel := PackedVector3Array()
var _drip_life := PackedFloat32Array()
var _drip_size := PackedFloat32Array()
var _drip_cursor := 0


func setup(p_kit: GpuKit, p_sim: FireSim, p_rt: RtScene = null) -> void:
	kit = p_kit
	sim = p_sim
	rt = p_rt
	if burn_material == null:
		burn_material = BurnableMaterial.new()
	_noise.noise_type = FastNoiseLite.TYPE_PERLIN
	_noise.frequency = 1.0
	_noise.fractal_type = FastNoiseLite.FRACTAL_NONE
	_noise.seed = 1337
	_base_point = global_position
	parts = [{"material": burn_material, "label": burn_material.hud_name.to_lower(), "node": self}]

	_load_source()
	_build_adjacency()
	_measure_shape()
	_create_gpu()
	_create_nodes()
	_upload_shape()
	set_active(false)


func dispose() -> void:
	_epoch += 1
	for t: Texture2DRD in _textures:
		t.texture_rd_rid = RID()
	_textures.clear()


# ---- fonte: malhas filhas ------------------------------------------------------

## Monta _positions, _sim_tris, _jitter e _render. O padrão lê as MeshInstance3D filhas
## (o modelo importado); RockBody gera a pedra proceduralmente.
func _load_source() -> void:
	var weld := {}
	var r_vertex := PackedVector3Array()
	var r_normal := PackedVector3Array()
	var r_uv := PackedVector2Array()
	var r_sim := PackedInt32Array()
	var r_index := PackedInt32Array()
	var r_part := PackedInt32Array()
	for mi: MeshInstance3D in _model_meshes(self):
		var xform := mi.global_transform
		var k := _part_of_node(mi)
		for s in mi.mesh.get_surface_count():
			var arrays := mi.mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
			var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
			var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			if idx.is_empty():
				idx.resize(verts.size())
				for i in verts.size():
					idx[i] = i
			var offset := r_vertex.size()
			for i in verts.size():
				var p := xform * verts[i]
				r_vertex.append(p)
				r_normal.append((xform.basis * normals[i]).normalized() if i < normals.size() else Vector3.UP)
				r_uv.append(uvs[i] if i < uvs.size() else Vector2.ZERO)
				r_part.append(k)
				# vértices repetidos nas costuras de UV viram um só para o calor (0,5 mm);
				# partes diferentes nunca se soldam (cada uma conduz só dentro dela)
				var key := Vector4i(roundi(p.x * 2000.0), roundi(p.y * 2000.0), roundi(p.z * 2000.0), k)
				if not weld.has(key):
					weld[key] = _positions.size()
					_positions.append(p)
					_vertex_part.append(k)
				r_sim.append(weld[key])
			for i in idx:
				r_index.append(offset + i)
		mi.visible = false

	for t in range(0, r_index.size(), 3):
		var a := r_sim[r_index[t]]
		var b := r_sim[r_index[t + 1]]
		var c := r_sim[r_index[t + 2]]
		if a != b and b != c and c != a:
			_sim_tris.append_array([a, b, c])

	_jitter.resize(_positions.size())
	for i in _positions.size():
		var p := _positions[i]
		_jitter[i] = 0.75 + 0.5 * (_noise.get_noise_3d(p.x * 5.0, p.y * 5.0, p.z * 5.0) * 0.5 + 0.5)
	_render = {"vertex": r_vertex, "normal": r_normal, "uv": r_uv, "sim_index": r_sim, "index": r_index, "part": r_part}
	if _positions.is_empty():
		push_error("Burnable %s: nenhuma malha filha para queimar." % name)


## Parte da malha: o BurnablePart mais próximo acima dela (registrado na primeira vez).
func _part_of_node(node: Node) -> int:
	var n := node.get_parent()
	while n != null and n != self:
		if n is BurnablePart:
			for k in parts.size():
				if parts[k].node == n:
					return k
			if parts.size() >= MAX_PARTS:
				push_error("Burnable %s: mais de %d partes; %s usa o material do corpo." % [name, MAX_PARTS, n.name])
				return 0
			var bp := n as BurnablePart
			parts.append({"material": bp.burn_material if bp.burn_material != null else burn_material,
				"label": bp.label if bp.label != "" else String(bp.name).to_lower(), "node": bp})
			return parts.size() - 1
		n = n.get_parent()
	return 0


static func _model_meshes(node: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for child in node.get_children():
		if child is MeshInstance3D and (child as MeshInstance3D).mesh != null and not child.has_meta(&"burnable_own"):
			out.append(child)
		out.append_array(_model_meshes(child))
	return out


## Vizinhos de cada vértice em anel, no sentido anti-horário visto de fora (para a normal
## sair para fora): até NB_MAX por vértice, a contagem em NB_MAX.
func _build_adjacency() -> void:
	var n := _positions.size()
	vertex_count = n
	var next_of := {}
	var first := PackedInt32Array()
	first.resize(n)
	first.fill(-1)
	for i in range(0, _sim_tris.size(), 3):
		# o Godot desenha a frente no sentido horário: aqui a ordem é invertida (a, c, b)
		var a := _sim_tris[i]
		var b := _sim_tris[i + 2]
		var c := _sim_tris[i + 1]
		next_of[a * n + b] = c
		next_of[b * n + c] = a
		next_of[c * n + a] = b
		first[a] = b
		first[b] = c
		first[c] = a

	_adjacency.resize(n * NB_STRIDE)
	_adjacency.fill(0)
	var broken := 0
	for v in n:
		var start := first[v]
		var k := 0
		if start >= 0:
			var cur := start
			while k < NB_MAX:
				_adjacency[v * NB_STRIDE + k] = cur
				k += 1
				var key := v * n + cur
				if not next_of.has(key):
					broken += 1
					break
				cur = next_of[key]
				if cur == start:
					break
		_adjacency[v * NB_STRIDE + NB_MAX] = k
	if broken > 0:
		push_warning("Burnable %s: %d vértices na borda ou fora de uma superfície fechada (a malha precisa ser fechada)." % [name, broken])
	_build_contacts()

	@warning_ignore("integer_division")
	_tex_size = Vector2i(TEX_W, (n + TEX_W - 1) / TEX_W)


## Partes encostadas: cada vértice guarda (na folga da vizinhança) o vértice mais próximo de
## outra parte, se estiver a menos de CONTACT_DIST e o material dele trocar calor por contato.
## Grade de CONTACT_DIST: só olha as 27 células em volta (uma vez, na montagem).
func _build_contacts() -> void:
	var touching := false
	for p in parts:
		if (p.material as BurnableMaterial).contact_conductance > 0.0:
			touching = true
	if parts.size() < 2 or not touching:
		return
	var grid := {}
	for v in vertex_count:
		var key := Vector3i((_positions[v] / CONTACT_DIST).floor())
		if not grid.has(key):
			grid[key] = PackedInt32Array()
		grid[key].append(v)
	var linked := 0
	for v in vertex_count:
		var kv := _vertex_part[v]
		if (parts[kv].material as BurnableMaterial).contact_conductance <= 0.0:
			continue
		var p := _positions[v]
		var c := Vector3i((p / CONTACT_DIST).floor())
		var best := -1
		var best_d := CONTACT_DIST * CONTACT_DIST
		for dz in range(-1, 2):
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var list: Variant = grid.get(c + Vector3i(dx, dy, dz))
					if list == null:
						continue
					for u: int in list:
						if _vertex_part[u] == kv:
							continue
						var d := p.distance_squared_to(_positions[u])
						if d < best_d:
							best_d = d
							best = u
		if best >= 0:
			_adjacency[v * NB_STRIDE + NB_MAX + 1] = best + 1
			linked += 1
	contact_vertices = linked


## Centro, frente (do centro até a superfície, do lado da boca) e caixa do volume.
func _measure_shape() -> void:
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for p in _positions:
		lo = lo.min(p)
		hi = hi.max(p)
	_center0 = _obstacle_center(lo, hi)
	extent = (hi - lo) * 0.5
	if rotatable:
		# o volume cobre o círculo do giro inteiro em volta do eixo da base
		var r := 0.0
		for p in _positions:
			r = maxf(r, Vector2(p.x - _base_point.x, p.z - _base_point.z).length())
		lo = Vector3(_base_point.x - r, lo.y, _base_point.z - r)
		hi = Vector3(_base_point.x + r, hi.y, _base_point.z + r)
		_center0 = Vector3(_base_point.x, _center0.y, _base_point.z)
	_measure_front()
	volume_min = lo - Vector3.ONE * vol_pad
	volume_min.y = maxf(volume_min.y, -0.1)
	volume_size = hi + Vector3.ONE * vol_pad - volume_min
	obstacle_center = _center0
	obstacle_radius = _front0


## Frente: onde o eixo centro → boca sai da superfície (vértices perto desse eixo), com o
## giro atual. Num corpo que gira é refeita quando o giro para (é um laço pelos vértices).
func _measure_front() -> void:
	var to_mouth := (FireConfig.MOUTH_POS - _center0).normalized()
	_front0 = 0.0
	var widest := 0.05
	for p0 in _positions:
		var rel := _pose * p0 - _center0
		var along := rel.dot(to_mouth)
		widest = maxf(widest, along)
		if (rel - to_mouth * along).length() < 0.2:
			_front0 = maxf(_front0, along)
	if _front0 <= 0.0:
		_front0 = widest
	_front0 = _front_radius(_front0)


## Centro do obstáculo para a simulação (o meio da caixa da malha). A pedra usa o do original.
func _obstacle_center(lo: Vector3, hi: Vector3) -> Vector3:
	return (lo + hi) * 0.5


## Raio da frente medido na malha. A pedra usa o do original.
func _front_radius(measured: float) -> float:
	return measured


# ---- GPU -------------------------------------------------------------------

func _create_gpu() -> void:
	var n := vertex_count
	var zeros := PackedFloat32Array()
	zeros.resize(PARAM_VEC4S * 4)
	zeros.fill(0.0)
	_params = kit.uniform_buffer(zeros.to_byte_array())

	var static_zero := PackedFloat32Array()
	static_zero.resize(n * 4)
	static_zero.fill(0.0)
	_static_buf = kit.storage_buffer(static_zero.to_byte_array())
	_rest_buf = kit.storage_buffer(static_zero.to_byte_array())
	var adjacency_buf := kit.storage_buffer(_adjacency.to_byte_array())

	_state = [kit.texture_2d(_tex_size, GpuKit.F_RGBA32F, "bodyStateA"), kit.texture_2d(_tex_size, GpuKit.F_RGBA32F, "bodyStateB")]
	_normal_tex = kit.texture_2d(_tex_size, GpuKit.F_RGBA16F, "bodyNormal")
	_base_normal_tex = kit.texture_2d(_tex_size, GpuKit.F_RGBA16F, "bodyBaseNormal")
	kit.clear_2d(_normal_tex, _tex_size)
	kit.clear_2d(_base_normal_tex, _tex_size)

	var stats_zero := PackedFloat32Array()
	stats_zero.resize(STAT_THREADS * 12)
	stats_zero.fill(0.0)
	_stats_buf = kit.storage_buffer(stats_zero.to_byte_array())

	var near := kit.nearest_clamp
	var groups := GpuKit.groups_2d(_tex_size)
	var gas: RID = sim.gas[0]
	var linear := kit.linear_clamp
	_step_a = kit.make_pass("body_step", [
		GpuKit.ubo(_params), GpuKit.ssbo(_static_buf), GpuKit.ssbo(adjacency_buf),
		GpuKit.tex(near, _base_normal_tex), GpuKit.tex(near, _state[0]), GpuKit.tex(linear, gas), GpuKit.img(_state[1]),
		GpuKit.tex(linear, sim.body_tex)], groups, {}, "bodyStepA")
	_step_b = kit.make_pass("body_step", [
		GpuKit.ubo(_params), GpuKit.ssbo(_static_buf), GpuKit.ssbo(adjacency_buf),
		GpuKit.tex(near, _base_normal_tex), GpuKit.tex(near, _state[1]), GpuKit.tex(linear, gas), GpuKit.img(_state[0]),
		GpuKit.tex(linear, sim.body_tex)], groups, {}, "bodyStepB")
	_pose_pass = kit.make_pass("body_pose", [GpuKit.ubo(_params), GpuKit.ssbo(_rest_buf), GpuKit.ssbo(_static_buf)],
		Vector3i(ceili(n / 64.0), 1, 1), {}, "bodyPose")
	_parts_tex = kit.texture_2d(Vector2i(MAX_PARTS, 1), GpuKit.F_RGBA32F, "bodyParts")
	kit.clear_2d(_parts_tex, Vector2i(MAX_PARTS, 1), GpuKit.F_RGBA32F)
	var parts_zero := PackedFloat32Array()
	parts_zero.resize(MAX_PARTS * PART_FLOATS)
	parts_zero.fill(0.0)
	_parts_buf = kit.storage_buffer(parts_zero.to_byte_array())
	_parts_pass = kit.make_pass("body_parts", [GpuKit.ubo(_params), GpuKit.ssbo(_static_buf), GpuKit.tex(near, _state[0]),
		GpuKit.img(_parts_tex), GpuKit.ssbo(_parts_buf), GpuKit.tex(near, _base_normal_tex), GpuKit.tex(linear, gas),
		GpuKit.tex(linear, sim.body_tex)], Vector3i(MAX_PARTS, 1, 1), {}, "bodyParts")
	_resize_part_arrays()
	_finalize_pass = kit.make_pass("body_finalize", [
		GpuKit.ubo(_params), GpuKit.ssbo(_static_buf), GpuKit.ssbo(adjacency_buf),
		GpuKit.tex(near, _state[1]), GpuKit.tex(near, _base_normal_tex), GpuKit.img(_state[0]), GpuKit.img(_normal_tex)], groups, {}, "bodyFinalize")
	# na variante BASE_NORMALS o binding 4 não é lido: vai o próprio estado de origem
	# (a normal original está sendo escrita neste passe)
	_finalize_base_pass = kit.make_pass("body_finalize", [
		GpuKit.ubo(_params), GpuKit.ssbo(_static_buf), GpuKit.ssbo(adjacency_buf),
		GpuKit.tex(near, _state[1]), GpuKit.tex(near, _state[1]), GpuKit.img(_state[0]), GpuKit.img(_normal_tex), GpuKit.img(_base_normal_tex)],
		groups, {"BASE_NORMALS": 1}, "bodyFinalizeBase")
	_stats_pass = kit.make_pass("body_stats", [
		GpuKit.ubo(_params), GpuKit.ssbo(_static_buf), GpuKit.tex(near, _base_normal_tex),
		GpuKit.tex(near, _state[0]), GpuKit.ssbo(_stats_buf)], Vector3i(1, 1, 1))

	# ray tracing: o corpo entra na cena de sombra com os vértices já deformados
	if rt != null and rt.supported:
		_rt_id = rt.add_dynamic(n, 16, _sim_tris, null)
		if _rt_id >= 0:
			_rt_pass = kit.make_pass("body_rt", [
				GpuKit.ubo(_params), GpuKit.ssbo(_static_buf), GpuKit.tex(near, _state[0]), GpuKit.tex(near, _base_normal_tex),
				GpuKit.ssbo(rt.vertex_buffer(_rt_id))], Vector3i(ceili(n / 64.0), 1, 1))

	# volume de distância para a simulação: sementes → jump flooding → volume
	var res := FireSim.BODY_RES
	var seed_zero := PackedInt32Array()
	seed_zero.resize(res.x * res.y * res.z)
	seed_zero.fill(-1)
	var seeds: Array[RID] = [kit.storage_buffer(seed_zero.to_byte_array()), kit.storage_buffer(seed_zero.to_byte_array())]
	var pos_zero := PackedFloat32Array()
	pos_zero.resize(n * 4)
	pos_zero.fill(0.0)
	var cur_pos := kit.storage_buffer(pos_zero.to_byte_array())
	var vol_groups := GpuKit.groups_3d(res)
	for mode in 2:
		_volume_passes.append(kit.make_pass("body_seed", [
			GpuKit.ubo(_params), GpuKit.ssbo(_static_buf), GpuKit.tex(near, _state[0]), GpuKit.tex(near, _base_normal_tex),
			GpuKit.ssbo(seeds[0]), GpuKit.ssbo(cur_pos)],
			Vector3i(ceili(n / 64.0), 1, 1) if mode == 1 else vol_groups, {"MODE": mode}, "bodySeed%d" % mode))
	for k in JFA_STEPS.size():
		_volume_passes.append(kit.make_pass("body_jfa", [
			GpuKit.ubo(_params), GpuKit.ssbo(cur_pos), GpuKit.ssbo(seeds[k % 2]), GpuKit.ssbo(seeds[(k + 1) % 2])],
			vol_groups, {"STEP": JFA_STEPS[k]}, "bodyJfa%d" % JFA_STEPS[k]))
	_volume_passes.append(kit.make_pass("body_resolve", [
		GpuKit.ubo(_params), GpuKit.ssbo(cur_pos), GpuKit.ssbo(seeds[JFA_STEPS.size() % 2]),
		GpuKit.tex(near, _state[0]), GpuKit.tex(near, _normal_tex), GpuKit.img(sim.body_tex)],
		GpuKit.groups_2d(Vector2i(res.x, res.z)), {}, "bodyResolve"))


func _create_nodes() -> void:
	var m := burn_material
	_textures = [GpuKit.as_texture_2d(_state[0]), GpuKit.as_texture_2d(_normal_tex), GpuKit.as_texture_2d(_base_normal_tex),
		GpuKit.as_texture_2d(_parts_tex)]
	# um ShaderMaterial por material das partes (o do corpo primeiro): uma superfície cada
	_materials.clear()
	_material = _make_material(m)
	_materials.append(_material)
	for part: Dictionary in parts:
		if _material_index(part.material) < 0:
			_materials.append(_make_material(part.material))

	_mesh = ArrayMesh.new()
	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.name = "BodyMesh"
	_mesh_instance.set_meta(&"burnable_own", true)
	_mesh_instance.top_level = true
	_mesh_instance.mesh = _mesh
	_mesh_instance.material_override = _material
	_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(_mesh_instance)
	_mesh_instance.global_transform = Transform3D.IDENTITY

	# poça: lava, ferro derretido ou o monte de brasas
	_pool_material = ShaderMaterial.new()
	_pool_material.shader = POOL_SHADER
	var plane := PlaneMesh.new()
	plane.size = Vector2(2, 2)
	_pool = MeshInstance3D.new()
	_pool.name = "Pool"
	_pool.set_meta(&"burnable_own", true)
	_pool.top_level = true
	_pool.mesh = plane
	_pool.material_override = _pool_material
	_pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_pool)
	_pool.global_position = Vector3(_base_point.x, 0.025, _base_point.z)
	_pool.visible = false

	# gotas que caem
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 8
	sphere.rings = 5
	var drip_shader := Shader.new()
	drip_shader.code = "shader_type spatial;\nrender_mode unshaded, shadows_disabled;\nuniform vec3 drip_color = vec3(5.0, 1.5, 0.2);\nvoid fragment() { ALBEDO = drip_color; }\n"
	var drip_material := ShaderMaterial.new()
	drip_material.shader = drip_shader
	var dc := m.drip_color
	drip_material.set_shader_parameter("drip_color", Vector3(dc.r, dc.g, dc.b))
	sphere.material = drip_material
	_drips = MultiMesh.new()
	_drips.transform_format = MultiMesh.TRANSFORM_3D
	_drips.mesh = sphere
	_drips.instance_count = DRIPS
	_drips.custom_aabb = AABB(Vector3(-8, -1, -8), Vector3(20, 12, 16))
	_drips_node = MultiMeshInstance3D.new()
	_drips_node.name = "Drips"
	_drips_node.set_meta(&"burnable_own", true)
	_drips_node.top_level = true
	_drips_node.multimesh = _drips
	_drips_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_drips_node)
	_drips_node.global_transform = Transform3D.IDENTITY

	_drip_pos.resize(DRIPS)
	_drip_vel.resize(DRIPS)
	_drip_life.resize(DRIPS)
	_drip_size.resize(DRIPS)
	_hide_all_drips()


## Malha desenhada e material do corpo, para desenhar cópias dele em outros lugares (as
## pontas das tochas do corredor usam a mesma física e aparecem em várias paredes).
func body_mesh() -> ArrayMesh:
	return _mesh


func body_material() -> ShaderMaterial:
	return _material


## Camadas de renderização da malha original (0 = não aparece: só as cópias aparecem).
func set_render_layers(mask: int) -> void:
	_mesh_instance.layers = mask


## O modelo importado traz normais com quinas vivas (borda do escudo): o shader as
## mantém e só soma a mudança causada pela deformação. A pedra procedural não tem.
func _uses_mesh_normals() -> bool:
	return true


func _make_material(m: BurnableMaterial) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = BODY_SHADER
	mat.set_meta(&"burn_material", m)
	mat.set_shader_parameter("state_tex", _textures[0])
	mat.set_shader_parameter("normal_tex", _textures[1])
	mat.set_shader_parameter("base_normal_tex", _textures[2])
	mat.set_shader_parameter("parts_tex", _textures[3])
	mat.set_shader_parameter("base_point", _base_point)
	mat.set_shader_parameter("deform", m.deform)
	mat.set_shader_parameter("erode", m.erode_depth)
	mat.set_shader_parameter("look", m.look)
	mat.set_shader_parameter("melt_point", m.melt_point)
	mat.set_shader_parameter("ignition", m.ignition_point)
	mat.set_shader_parameter("celsius_per_heat", m.hud_celsius)
	mat.set_shader_parameter("mesh_normals", _uses_mesh_normals())
	mat.set_shader_parameter("char_scale", m.char_scale)
	mat.set_shader_parameter("uv_scale", m.uv_scale)
	mat.set_shader_parameter("tint", m.tint)
	if m.albedo != null:
		mat.set_shader_parameter("albedo_tex", m.albedo)
	if m.normal_map != null:
		mat.set_shader_parameter("normal_map", m.normal_map)
		mat.set_shader_parameter("use_normal_map", true)
	if m.orm != null:
		mat.set_shader_parameter("orm_tex", m.orm)
		mat.set_shader_parameter("use_orm", true)
	return mat


func _material_index(m: BurnableMaterial) -> int:
	for i in _materials.size():
		if _materials[i].get_meta(&"burn_material") == m:
			return i
	return -1


func _hide_all_drips() -> void:
	_drip_life.fill(0.0)
	var hidden := Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0, -10, 0))
	for d in DRIPS:
		_drips.set_instance_transform(d, hidden)


## Refaz a malha desenhada e manda a forma para a GPU (estado zerado).
func _upload_shape() -> void:
	var sim_index: PackedInt32Array = _render.sim_index
	var uv2 := PackedVector2Array()
	uv2.resize(sim_index.size())
	for i in sim_index.size():
		var s := sim_index[i]
		@warning_ignore("integer_division")
		uv2[i] = Vector2((s % TEX_W + 0.5) / _tex_size.x, (s / TEX_W + 0.5) / _tex_size.y)
	# a parte de cada vértice vai na cor (r = parte / MAX_PARTS): o material do boneco
	# pinta o segmento inteiro pelo calor médio dele
	var r_part: PackedInt32Array = _render.get("part", PackedInt32Array())
	var colors := PackedColorArray()
	colors.resize(sim_index.size())
	for i in sim_index.size():
		var k := r_part[i] if i < r_part.size() else 0
		colors[i] = Color((k + 0.5) / MAX_PARTS, 0.0, 0.0, 1.0)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _render.vertex
	arrays[Mesh.ARRAY_NORMAL] = _render.normal
	arrays[Mesh.ARRAY_TEX_UV] = _render.uv
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	arrays[Mesh.ARRAY_COLOR] = colors
	_mesh.clear_surfaces()
	# uma superfície por material: os triângulos vão para a do material da parte deles
	var index: PackedInt32Array = _render.index
	var by_material: Array[PackedInt32Array] = []
	for i in _materials.size():
		by_material.append(PackedInt32Array())
	for t in range(0, index.size(), 3):
		var k := r_part[index[t]] if index[t] < r_part.size() else 0
		by_material[maxi(0, _material_index(parts[k].material))].append_array([index[t], index[t + 1], index[t + 2]])
	var surface_materials: Array[ShaderMaterial] = []
	for i in _materials.size():
		if by_material[i].is_empty():
			continue
		arrays[Mesh.ARRAY_INDEX] = by_material[i]
		var bm: BurnableMaterial = _materials[i].get_meta(&"burn_material")
		if bm.normal_map != null:
			var st := SurfaceTool.new()
			st.create_from_arrays(arrays)
			st.generate_tangents()
			st.commit(_mesh)
		else:
			_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		surface_materials.append(_materials[i])
	_mesh.custom_aabb = AABB(volume_min, volume_size)
	if surface_materials.size() == 1:
		_mesh_instance.material_override = surface_materials[0]
	else:
		_mesh_instance.material_override = null
		for i in surface_materials.size():
			_mesh_instance.set_surface_override_material(i, surface_materials[i])
	_mesh_instance.visible = active

	if _vertex_part.size() != vertex_count:
		_vertex_part.resize(vertex_count)
		_vertex_part.fill(0)
	var static_data := PackedFloat32Array()
	static_data.resize(vertex_count * 4)
	for i in vertex_count:
		var p := _positions[i]
		static_data[i * 4] = p.x
		static_data[i * 4 + 1] = p.y
		static_data[i * 4 + 2] = p.z
		# parte · 2 + variação (part_of e jitter_of em inc/body_common.glslinc)
		static_data[i * 4 + 3] = _vertex_part[i] * 2.0 + _jitter[i]
	RenderingServer.call_on_render_thread(_gpu_reset.bind(static_data.to_byte_array(), active))
	# corpo que nasce aceso: a estatística (lida da GPU) ainda não chegou, mas ele já está quente
	var m := burn_material
	if m.start_heat > 0.0:
		avg_heat = m.start_heat
		peak_heat = m.start_heat
		burning = 1.0 if m.ignition_point > 0.0 and m.start_heat > m.ignition_point else 0.0


func _gpu_reset(static_bytes: PackedByteArray, write_volume: bool) -> void:
	kit.update_buffer(_rest_buf, static_bytes)
	kit.update_buffer(_params, _pack_params(0.0, 0.0, FireConfig.JET_DIR, 0.0))
	kit.run(_pose_pass)
	# corpo que já nasce aceso (a ponta da tocha): calor e queima iniciais
	var h := burn_material.start_heat
	var start := Color(h, 0.0, 1.0 if h > burn_material.ignition_point and burn_material.ignition_point > 0.0 else 0.0, h)
	kit.clear_2d(_state[0], _tex_size, GpuKit.F_RGBA32F, start)
	kit.clear_2d(_state[1], _tex_size, GpuKit.F_RGBA32F, start)
	kit.run(_finalize_base_pass)
	kit.run(_parts_pass)
	if write_volume:
		kit.run_all(_volume_passes)
	_gpu_rt_vertices()


## Gira o corpo em volta do eixo vertical da base (só com `rotatable`). O estado de cada
## vértice vai junto; a GPU refaz as posições, as normais e o volume de distância.
func set_yaw(angle: float) -> void:
	if not rotatable or is_equal_approx(angle, yaw):
		return
	yaw = angle
	var pivot := Transform3D(Basis.IDENTITY, _base_point)
	_pose = pivot * Transform3D(Basis(Vector3.UP, angle), Vector3.ZERO) * pivot.affine_inverse()
	_front_dirty = 0.2
	if _mesh_instance == null:
		return
	_mesh_instance.global_transform = _pose
	var inv := _pose.basis.inverse()
	for mat in _materials:
		mat.set_shader_parameter("pose_inv", inv)
	RenderingServer.call_on_render_thread(_gpu_pose.bind(_pack_params(0.0, 0.0, FireConfig.JET_DIR, 0.0), active and not done))


func _gpu_pose(params: PackedByteArray, write_volume: bool) -> void:
	kit.update_buffer(_params, params)
	kit.run(_pose_pass)
	kit.run(_finalize_base_pass)
	kit.run(_finalize_pass)
	if write_volume:
		kit.run_all(_volume_passes)
	_gpu_rt_vertices()


## Liga ou desliga o corpo (só um fica ativo por vez: ele escreve o volume da simulação).
## O estado fica guardado: uma tora meio queimada volta meio queimada.
func set_active(on: bool) -> void:
	active = on
	visible = on
	if _mesh_instance != null:
		_mesh_instance.visible = on and not done
	if rt != null:
		rt.set_enabled(_rt_id, on and not done)
	if on and kit != null:
		RenderingServer.call_on_render_thread(_gpu_volume.bind(_pack_params(0.0, 0.0, FireConfig.JET_DIR, 0.0)))


func reset() -> void:
	_epoch += 1
	melted = 0.0
	peak_heat = 0.0
	avg_heat = 0.0
	burning = 0.0
	done = false
	exposure = 0.0
	smoke = 0.0
	glow = 0.0
	_pool_temp = 0.0
	_finish = 0.0
	_hot_valid = false
	_stats_pending = false
	_parts_pending = false
	_resize_part_arrays()
	for k in parts.size():
		var bp := parts[k].node as BurnablePart
		if bp != null:
			bp.apply_info(_part_info(k))
	_parts_seen = _parts_seq
	_parts_time = 0.0
	_hide_all_drips()
	_pool.visible = false
	_new_shape()
	_measure_shape()
	if rt != null:
		rt.set_enabled(_rt_id, active)
	_upload_shape()
	_update_obstacle()


## Gancho para um corpo que muda de forma a cada R (a pedra procedural).
func _new_shape() -> void:
	pass


## Espelho do bloco BodyParams de inc/body_common.glslinc.
func _pack_params(dt: float, impact: float, jet_dir: Vector3, time: float) -> PackedByteArray:
	var m := burn_material
	var mouth := FireConfig.MOUTH_POS
	# quanto mais o corpo some, mais as chamas o envolvem
	var wrap_amount := (0.2 + 0.55 * melted) * m.wrap_gain
	var box_min := FireConfig.BOX_MIN
	var box_size := FireConfig.BOX_SIZE
	var b := _pose.basis
	var o := _pose.origin
	var data := PackedFloat32Array([
		jet_dir.x, jet_dir.y, jet_dir.z, impact,
		mouth.x, mouth.y, mouth.z, dt,
		_base_point.x, _base_point.y, _base_point.z, time,
		wrap_amount, _finish, float(vertex_count), float(TEX_W),
		1.0 if done else 0.0, float(_tick), float(parts.size()), 0.0,
		box_min.x, box_min.y, box_min.z, 0.0,
		box_size.x, box_size.y, box_size.z, 0.0,
		volume_min.x, volume_min.y, volume_min.z, 0.0,
		volume_size.x, volume_size.y, volume_size.z, 0.0,
		b.x.x, b.y.x, b.z.x, o.x,
		b.x.y, b.y.y, b.z.y, o.y,
		b.x.z, b.y.z, b.z.z, o.z,
	])
	# tabela de física por parte (4 vec4 cada)
	for k in MAX_PARTS:
		var pm: BurnableMaterial = parts[k].material if k < parts.size() else m
		data.append_array([
			pm.conductivity, pm.absorption, pm.cooling, pm.radiative_cooling,
			pm.max_heat, pm.melt_point, pm.melt_rate, float(pm.deform),
			pm.ignition_point, pm.burn_heat, pm.burn_rate, pm.erode_depth,
			pm.gas_heating, pm.jet_gain, pm.jet_reach, pm.contact_conductance,
		])
	return data.to_byte_array()


func _gpu_update(params: PackedByteArray, write_volume: bool, epoch: int, substeps: int) -> void:
	kit.rd.capture_timestamp("fire:body")
	kit.update_buffer(_params, params)
	for s in substeps - 1:
		kit.run(_step_a)
		kit.run(_step_b)
	kit.run(_step_a)
	kit.run(_finalize_pass)
	kit.run(_parts_pass)
	if write_volume:
		kit.run_all(_volume_passes)
		_gpu_rt_vertices()
	if not _stats_pending:
		kit.run(_stats_pass)
		_stats_pending = true
		kit.rd.buffer_get_data_async(_stats_buf, _on_stats.bind(epoch))
	if not _parts_pending and parts.size() > 1:
		_parts_pending = true
		kit.rd.buffer_get_data_async(_parts_buf, _on_parts.bind(epoch))


func _on_parts(bytes: PackedByteArray, epoch: int) -> void:
	_parts_pending = false
	if epoch != _epoch:
		return
	var f := bytes.to_float32_array()
	for k in parts.size():
		var o := k * PART_FLOATS
		part_heat[k] = f[o]
		part_max[k] = f[o + 1]
		part_burn[k] = f[o + 2]
		part_peak[k] = f[o + 4]
		part_gas[k] = f[o + 6]
		part_gas_max[k] = f[o + 7]
		part_jet[k] = f[o + 8]
		part_jet_max[k] = f[o + 9]
		part_touch[k] = f[o + 10]
	_parts_seq += 1


## Uma linha por parte com vértices (o HUD do boneco e os sinais):
##   index, label, node (BurnablePart, ou este Burnable na parte 0), material
##   celsius, max_celsius: temperatura média da parte e a do ponto mais quente
##   heat: calor médio (unidade do material); burning: fração acesa (0..1)
##   fire_celsius, fire_max_celsius: gás logo fora da pele, médio e o mais quente
##   jet: jato direto médio na parte (0 na sombra; ~1 de frente, no eixo); jet_max
##   touch: fração da pele dentro do fogo (gás acima de ~260 °C)
##   state: faixa de temperatura (BurnablePart.HeatState); state_name; hit: o fogo está tocando
func part_report() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for k in parts.size():
		if _part_listed(k):
			out.append(_part_info(k))
	return out


## A parte 0 (o material do próprio Burnable) só conta se alguma malha ficou fora das partes.
func _part_listed(k: int) -> bool:
	return k > 0 or parts.size() == 1 or _vertex_part.has(0)


func _part_info(k: int) -> Dictionary:
	var pm: BurnableMaterial = parts[k].material
	return {"index": k, "label": parts[k].label, "node": parts[k].node, "material": pm,
		"celsius": 20.0 + part_heat[k] * pm.hud_celsius, "max_celsius": 20.0 + part_max[k] * pm.hud_celsius,
		"heat": part_heat[k], "burning": part_burn[k],
		"fire_celsius": gas_celsius(part_gas[k]), "fire_max_celsius": gas_celsius(part_gas_max[k]),
		"jet": part_jet[k], "jet_max": part_jet_max[k], "touch": part_touch[k],
		"state": part_state[k], "state_name": BurnablePart.STATE_NAMES[part_state[k]], "hit": part_hit[k] == 1}


## °C de uma temperatura do gás da simulação: até 1 (1900 K) na escala de GAS_CELSIUS, acima
## disso a da LUT de corpo negro (Blackbody.to_kelvin: 2 = 3000 K).
static func gas_celsius(t: float) -> float:
	return 20.0 + t * GAS_CELSIUS if t <= 1.0 else 20.0 + GAS_CELSIUS + (t - 1.0) * 1100.0


func _resize_part_arrays() -> void:
	var n := parts.size()
	part_heat.resize(n)
	part_max.resize(n)
	part_burn.resize(n)
	part_peak.resize(n)
	part_gas.resize(n)
	part_gas_max.resize(n)
	part_jet.resize(n)
	part_jet_max.resize(n)
	part_touch.resize(n)
	part_state.resize(n)
	part_hit.resize(n)
	part_lit.resize(n)
	_part_calm.resize(n)
	_part_calm.fill(0.0)
	part_heat.fill(0.0)
	part_max.fill(0.0)
	part_burn.fill(0.0)
	part_peak.fill(0.0)
	part_gas.fill(0.0)
	part_gas_max.fill(0.0)
	part_jet.fill(0.0)
	part_jet_max.fill(0.0)
	part_touch.fill(0.0)
	part_state.fill(0)
	part_hit.fill(0)
	part_lit.fill(0)


## Transforma a leitura mais nova das partes em sinais (no quadro, fora da thread de render).
func _emit_part_events() -> void:
	if _parts_seen == _parts_seq:
		return
	_parts_seen = _parts_seq
	var now := Time.get_ticks_msec() * 0.001
	var dt := now - _parts_time if _parts_time > 0.0 else 0.0
	_parts_time = now
	var report: Array[Dictionary] = []
	for k in parts.size():
		if not _part_listed(k):
			continue
		var pm: BurnableMaterial = parts[k].material
		var node: Node3D = parts[k].node
		var old_state := part_state[k]
		var lit := part_burn[k] > 0.05
		var new_state := BurnablePart.state_of(20.0 + part_heat[k] * pm.hud_celsius, lit, old_state)
		var was_hit := part_hit[k] == 1
		var hit := part_gas_max[k] > HIT_GAS and (part_jet[k] > HIT_JET or part_touch[k] > HIT_TOUCH)
		if was_hit and not hit:
			var held := part_gas_max[k] > HIT_GAS * 0.5 and (part_jet[k] > HIT_JET * 0.5 or part_touch[k] > HIT_TOUCH * 0.5)
			_part_calm[k] = 0.0 if held else _part_calm[k] + dt
			hit = _part_calm[k] < HIT_RELEASE
		else:
			_part_calm[k] = 0.0
		var was_lit := part_lit[k] == 1
		part_state[k] = new_state
		part_hit[k] = 1 if hit else 0
		part_lit[k] = 1 if lit else 0
		var info := _part_info(k)
		report.append(info)
		var bp := node as BurnablePart
		if bp != null:
			bp.apply_info(info)
		if hit and not was_hit:
			fire_hit.emit(node, info)
			if bp != null:
				bp.fire_hit.emit(info)
		elif was_hit and not hit:
			fire_hit_ended.emit(node, info)
			if bp != null:
				bp.fire_hit_ended.emit(info)
		if new_state != old_state:
			part_state_changed.emit(node, old_state, new_state, info)
			if bp != null:
				bp.state_changed.emit(old_state, new_state, info)
		if lit and not was_lit:
			part_ignited.emit(node, info)
			if bp != null:
				bp.ignited.emit(info)
		elif was_lit and not lit:
			part_extinguished.emit(node, info)
			if bp != null:
				bp.extinguished.emit(info)
	parts_heated.emit(report, dt)


func _gpu_rt_vertices() -> void:
	if _rt_id < 0:
		return
	kit.run(_rt_pass)
	rt.mark_dirty(_rt_id)


func _gpu_volume(params: PackedByteArray) -> void:
	kit.update_buffer(_params, params)
	kit.run_all(_volume_passes)


func _on_stats(bytes: PackedByteArray, epoch: int) -> void:
	_stats_pending = false
	if epoch != _epoch or done:
		return
	var f := bytes.to_float32_array()
	var sum_melt := 0.0
	var sum_heat := 0.0
	var sum_burn := 0.0
	var peak := 0.0
	var best := 0.0
	_hot_valid = false
	for t in STAT_THREADS:
		var o := t * 12
		sum_melt += f[o]
		sum_heat += f[o + 1]
		peak = maxf(peak, f[o + 2])
		sum_burn += f[o + 11]
		if f[o + 3] > best and f[o + 7] > 0.5:
			best = f[o + 3]
			_hot_valid = true
			hot_point = Vector3(f[o + 4], f[o + 5], f[o + 6])
			_hot_normal = Vector3(f[o + 8], f[o + 9], f[o + 10])
	melted = sum_melt / vertex_count
	avg_heat = sum_heat / vertex_count
	burning = sum_burn / vertex_count
	peak_heat = peak


## Atualização (30 Hz: o main chama a cada dois passos da simulação).
func update(dt: float, time: float, impact: float, jet_dir: Vector3) -> void:
	if not active:
		return
	var m := burn_material
	if impact > 0.05:
		exposure += dt * impact

	var still_hot := avg_heat > 0.004 or burning > 0.001
	if (impact > 0.01 or still_hot or _finish > 0.0) and not done:
		_tick += 1
		var substeps := maxi(1, m.substeps)
		RenderingServer.call_on_render_thread(_gpu_update.bind(
			_pack_params(dt / substeps, impact, jet_dir, time), _tick % 3 == 0, _epoch, substeps))

	# fim: o resto desaba (ou vira cinza) rápido
	if melted > 0.9 and not done:
		_finish = 0.6
	if melted >= 0.995 and not done:
		done = true
		melted = 1.0
		_mesh_instance.visible = false
		_finish = 0.0
		_hot_valid = false
		if rt != null:
			rt.set_enabled(_rt_id, false)
		RenderingServer.call_on_render_thread(_gpu_volume.bind(_pack_params(dt, impact, jet_dir, time)))

	_update_drips(dt)
	if parts.size() > 1:
		_emit_part_events()

	# corpo que girou: a frente (de onde sai o clarão do impacto) é medida de novo quando
	# o giro para
	if _front_dirty > 0.0:
		_front_dirty -= dt
		if _front_dirty <= 0.0:
			_measure_front()

	# poça: cresce com o que derreteu ou queimou, aquece com o fogo, esfria devagar
	var target_temp := minf(m.pool_heat, melted * 3.0) * (0.55 + 0.6 * impact)
	if m.ignition_point > 0.0:
		# monte de brasas: a madeira que queima alimenta o próprio monte
		target_temp = minf(m.pool_heat, melted * 2.0) * (0.45 + 0.4 * minf(1.0, burning * 3.0) + 0.3 * impact)
	_pool_temp += (target_temp - _pool_temp) * minf(1.0, dt * (1.2 if target_temp > _pool_temp else 0.07))
	_pool_material.set_shader_parameter("pool_heat", _pool_temp)
	var pr := 0.35 + 2.2 * sqrt(melted) * clampf(maxf(extent.x, extent.z) / FireConfig.ROCK_RADIUS, 0.4, 1.2)
	_pool.scale = Vector3(pr * 1.12, 1.0, pr)
	_pool.visible = melted > 0.004 and m.pool_heat > 0.0

	_update_obstacle()
	var shell := minf(1.6, avg_heat * 2.6) * (1.0 - melted * 0.5)
	smoke = (_pool_temp * 0.6 if done else shell) * m.shell_smoke
	glow = avg_heat * avg_heat * (1.0 - melted) + _pool_temp * _pool_temp * minf(1.0, melted * 2.0) * 0.6 + burning * 0.9


## O obstáculo da simulação encolhe junto com o corpo.
func _update_obstacle() -> void:
	if burn_material.deform == 1:
		var e := burn_material.erode_depth * melted
		obstacle_radius = 0.001 if done else maxf(0.02, _front0 - e)
		obstacle_center = _center0
		return
	var k := pow(maxf(0.0, 1.0 - melted), 0.55)
	obstacle_radius = _front0 * (0.001 if done else maxf(0.02, k))
	obstacle_center = Vector3(_center0.x, _center0.y * maxf(0.05, k), _center0.z)


## Passa o corpo para a simulação do fogo.
func apply_to_sim(p_sim: FireSim) -> void:
	var m := burn_material
	p_sim.rock_center = obstacle_center
	p_sim.u.rock_radius = obstacle_radius
	p_sim.u.rock_smoke = smoke
	p_sim.body = {
		"min": volume_min, "size": volume_size, "margin": m.solid_margin,
		"bounce": m.flow_bounce, "fuel": m.released_fuel, "soot": m.released_soot,
		"wrap_gain": m.wrap_gain, "active": active and not done,
	}


func _update_drips(dt: float) -> void:
	# gota (ou brasa) no vértice escolhido pela estatística
	if _hot_valid and randf() < dt * burn_material.drip_rate:
		_drip_cursor = (_drip_cursor + 1) % DRIPS
		var d := _drip_cursor
		_drip_pos[d] = hot_point
		_drip_vel[d] = Vector3(
			_hot_normal.x * 0.8 + (randf() - 0.5) * 0.6,
			randf() * 0.6,
			_hot_normal.z * 0.8 + (randf() - 0.5) * 0.6)
		_drip_life[d] = 1.0
		_drip_size[d] = 0.018 + randf() * 0.03

	var hidden := Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0, -10, 0))
	for d in DRIPS:
		if _drip_life[d] <= 0.0:
			continue
		var v := _drip_vel[d]
		v.y -= 9.8 * dt
		var p := _drip_pos[d] + v * dt
		_drip_vel[d] = v
		_drip_pos[d] = p
		if p.y < 0.03:
			_drip_life[d] = 0.0
			_drips.set_instance_transform(d, hidden)
			continue
		var speed := v.length()
		var size := _drip_size[d]
		var stretch := Basis(Quaternion(Vector3.UP, v / maxf(speed, 1e-5))) * Basis.from_scale(Vector3(size, size * (1.0 + speed * 0.35), size))
		_drips.set_instance_transform(d, Transform3D(stretch, p))


## Temperatura do ponto mais quente em °C (HUD).
func peak_celsius() -> float:
	return 20.0 + peak_heat * burn_material.hud_celsius
