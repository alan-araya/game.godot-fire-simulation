class_name Rock
extends Node3D
## A pedra: malha procedural com calor e derretimento por vértice.
##  - o lado atingido pelo jato aquece primeiro; o calor conduz pela malha
##  - acima do ponto de fusão o vértice escorre para a base e a pedra encolhe
##  - a lava forma uma poça incandescente que esfria devagar
##
## No original o laço por vértice roda na CPU (JS). Aqui ele roda em compute
## shaders (rock_*.comp): o estado fica em texturas 2D que o material da pedra lê
## no vértice. A CPU só recebe de volta, de forma assíncrona, a estatística
## (quanto derreteu, pico de calor, de onde pinga lava).

const ROCK_SHADER := preload("res://shaders/spatial/rock.gdshader")
const POOL_SHADER := preload("res://shaders/spatial/lava_pool.gdshader")
const ROCK_TEX := preload("res://assets/textures/rock.png")

## subdivisões do icosaedro (mesmo valor do original: ~20 mil vértices)
const DETAIL := 44
const TEX_W := 256
const DRIPS := 220
const STAT_THREADS := 64

# ---- estado lido pelo resto do projeto ----------------------------------
var melted := 0.0
var peak_heat := 0.0
var avg_heat := 0.0
var done := false
var smoke := 0.0
var glow := 0.0
var exposure := 0.0
var obstacle_radius := FireConfig.ROCK_RADIUS
var obstacle_center: Vector3 = FireConfig.ROCK_CENTER
var hot_point: Vector3 = FireConfig.ROCK_CENTER
var vertex_count := 0

var kit: GpuKit
var sim: FireSim
var rt: RtScene
var _rt_id := -1
var _rt_pass: GpuKit.Pass

var _base_point: Vector3
var _dirs := PackedVector3Array()
var _indices := PackedInt32Array()
var _adjacency := PackedInt32Array()
var _tex_size: Vector2i
var _uv2 := PackedVector2Array()

var _mesh: ArrayMesh
var _mesh_instance: MeshInstance3D
var _pool: MeshInstance3D
var _pool_material: ShaderMaterial
var _drips: MultiMesh

# GPU
var _params: RID
var _static_buf: RID
var _state: Array[RID] = []
var _normal_tex: RID
var _base_normal_tex: RID
var _stats_buf: RID
var _step_pass: GpuKit.Pass
var _finalize_pass: GpuKit.Pass
var _finalize_base_pass: GpuKit.Pass
var _stats_pass: GpuKit.Pass
var _shape_passes: Array[GpuKit.Pass] = []
var _textures: Array = []

var _noise := FastNoiseLite.new()
var _seed := 3.7
var _pool_temp := 0.0
var _finish := 0.0
var _tick := 0
var _epoch := 0
var _stats_pending := false
var _hot_valid := false
var _hot_normal := Vector3.UP

var _drip_pos := PackedVector3Array()
var _drip_vel := PackedVector3Array()
var _drip_life := PackedFloat32Array()
var _drip_size := PackedFloat32Array()
var _drip_cursor := 0


func setup(p_kit: GpuKit, p_sim: FireSim, p_rt: RtScene = null) -> void:
	kit = p_kit
	sim = p_sim
	rt = p_rt
	_base_point = Vector3(FireConfig.ROCK_CENTER.x, 0.0, FireConfig.ROCK_CENTER.z)

	_noise.noise_type = FastNoiseLite.TYPE_PERLIN
	_noise.frequency = 1.0
	_noise.fractal_type = FastNoiseLite.FRACTAL_NONE
	_noise.seed = 1337

	_build_topology()
	_create_gpu()
	_create_nodes()
	_build_shape()


func dispose() -> void:
	_epoch += 1
	for t: Texture2DRD in _textures:
		t.texture_rd_rid = RID()
	_textures.clear()


# ---- topologia: icosaedro subdividido, com vértices compartilhados ----------

func _build_topology() -> void:
	var t := (1.0 + sqrt(5.0)) / 2.0
	var corners: Array[Vector3] = [
		Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0),
		Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t),
		Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)]
	var faces: Array[int] = [
		0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11,
		1, 5, 9, 5, 11, 4, 11, 10, 2, 10, 7, 6, 7, 1, 8,
		3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9,
		4, 9, 5, 2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1]
	var cols := DETAIL + 1

	# vértices de canto e de aresta são compartilhados entre faces (chave pela topologia,
	# não pela posição: sem risco de duplicar por arredondamento)
	var shared := {}
	var tris := PackedInt32Array()
	var add_vertex := func(p: Vector3) -> int:
		_dirs.append(p.normalized())
		return _dirs.size() - 1
	var edge_vertex := func(u: int, v: int, step: int, p: Vector3) -> int:
		var key: int = (u * 12 + v) * 64 + step if u < v else (v * 12 + u) * 64 + (cols - step)
		if not shared.has(key):
			shared[key] = add_vertex.call(p)
		return shared[key]
	var corner_vertex := func(u: int, p: Vector3) -> int:
		var key := -1 - u
		if not shared.has(key):
			shared[key] = add_vertex.call(p)
		return shared[key]

	for f in range(0, faces.size(), 3):
		var ia := faces[f]
		var ib := faces[f + 1]
		var ic := faces[f + 2]
		var a := corners[ia]
		var b := corners[ib]
		var c := corners[ic]
		var grid: Array[PackedInt32Array] = []
		for i in cols + 1:
			var aj := a.lerp(c, float(i) / cols)
			var bj := b.lerp(c, float(i) / cols)
			var rows := cols - i
			var row := PackedInt32Array()
			for j in rows + 1:
				var p := aj if rows == 0 else aj.lerp(bj, float(j) / rows)
				var index: int
				if i == cols:
					index = corner_vertex.call(ic, p)
				elif i == 0 and j == 0:
					index = corner_vertex.call(ia, p)
				elif i == 0 and j == rows:
					index = corner_vertex.call(ib, p)
				elif i == 0:
					index = edge_vertex.call(ia, ib, j, p)
				elif j == 0:
					index = edge_vertex.call(ia, ic, i, p)
				elif j == rows:
					index = edge_vertex.call(ib, ic, i, p)
				else:
					index = add_vertex.call(p)
				row.append(index)
			grid.append(row)
		for i in cols:
			for j in 2 * (cols - i) - 1:
				@warning_ignore("integer_division")
				var k := j / 2
				if j % 2 == 0:
					tris.append_array([grid[i][k + 1], grid[i + 1][k], grid[i][k]])
				else:
					tris.append_array([grid[i][k + 1], grid[i + 1][k + 1], grid[i + 1][k]])

	vertex_count = _dirs.size()
	var n := vertex_count

	# vizinhos em anel, no sentido anti-horário visto de fora (para a normal sair para fora)
	var next_of := {}
	var first := PackedInt32Array()
	first.resize(n)
	_indices.resize(tris.size())
	for i in range(0, tris.size(), 3):
		var a := tris[i]
		var b := tris[i + 1]
		var c := tris[i + 2]
		next_of[a * n + b] = c
		next_of[b * n + c] = a
		next_of[c * n + a] = b
		first[a] = b
		first[b] = c
		first[c] = a
		# o Godot desenha a frente no sentido horário: inverte a ordem
		_indices[i] = a
		_indices[i + 1] = c
		_indices[i + 2] = b

	_adjacency.resize(n * 8)
	_adjacency.fill(-1)
	for v in n:
		var start := first[v]
		var cur := start
		var k := 0
		while k < 6:
			_adjacency[v * 8 + k] = cur
			k += 1
			cur = next_of[v * n + cur]
			if cur == start:
				break
		_adjacency[v * 8 + 6] = k
		_adjacency[v * 8 + 7] = 0

	@warning_ignore("integer_division")
	_tex_size = Vector2i(TEX_W, (n + TEX_W - 1) / TEX_W)
	_uv2.resize(n)
	for i in n:
		@warning_ignore("integer_division")
		_uv2[i] = Vector2((i % TEX_W + 0.5) / _tex_size.x, (i / TEX_W + 0.5) / _tex_size.y)


# ---- GPU -------------------------------------------------------------------

func _create_gpu() -> void:
	var n := vertex_count
	var zero16 := PackedFloat32Array()
	zero16.resize(5 * 4)
	zero16.fill(0.0)
	_params = kit.uniform_buffer(zero16.to_byte_array())

	var static_zero := PackedFloat32Array()
	static_zero.resize(n * 4)
	static_zero.fill(0.0)
	_static_buf = kit.storage_buffer(static_zero.to_byte_array())
	var adjacency_buf := kit.storage_buffer(_adjacency.to_byte_array())

	_state = [kit.texture_2d(_tex_size, GpuKit.F_RGBA32F, "rockStateA"), kit.texture_2d(_tex_size, GpuKit.F_RGBA32F, "rockStateB")]
	_normal_tex = kit.texture_2d(_tex_size, GpuKit.F_RGBA16F, "rockNormal")
	_base_normal_tex = kit.texture_2d(_tex_size, GpuKit.F_RGBA16F, "rockBaseNormal")
	kit.clear_2d(_normal_tex, _tex_size)
	kit.clear_2d(_base_normal_tex, _tex_size)

	var stats_zero := PackedFloat32Array()
	stats_zero.resize(STAT_THREADS * 12)
	stats_zero.fill(0.0)
	_stats_buf = kit.storage_buffer(stats_zero.to_byte_array())

	var bins_zero := PackedInt32Array()
	bins_zero.resize(FireSim.SHAPE_SIZE.x * FireSim.SHAPE_SIZE.y)
	bins_zero.fill(0)
	var bins := kit.storage_buffer(bins_zero.to_byte_array())
	var bins_tmp := kit.storage_buffer(bins_zero.to_byte_array())

	var near := kit.nearest_clamp
	var groups := GpuKit.groups_2d(_tex_size)
	_step_pass = kit.make_pass("rock_step", [
		GpuKit.ubo(_params), GpuKit.ssbo(_static_buf), GpuKit.ssbo(adjacency_buf),
		GpuKit.tex(near, _base_normal_tex), GpuKit.tex(near, _state[0]), GpuKit.img(_state[1])], groups)
	_finalize_pass = kit.make_pass("rock_finalize", [
		GpuKit.ubo(_params), GpuKit.ssbo(_static_buf), GpuKit.ssbo(adjacency_buf),
		GpuKit.tex(near, _state[1]), GpuKit.img(_state[0]), GpuKit.img(_normal_tex)], groups)
	_finalize_base_pass = kit.make_pass("rock_finalize", [
		GpuKit.ubo(_params), GpuKit.ssbo(_static_buf), GpuKit.ssbo(adjacency_buf),
		GpuKit.tex(near, _state[1]), GpuKit.img(_state[0]), GpuKit.img(_normal_tex), GpuKit.img(_base_normal_tex)],
		groups, {"BASE_NORMALS": 1}, "rockFinalizeBase")
	_stats_pass = kit.make_pass("rock_stats", [
		GpuKit.ubo(_params), GpuKit.ssbo(_static_buf), GpuKit.tex(near, _base_normal_tex),
		GpuKit.tex(near, _state[0]), GpuKit.ssbo(_stats_buf)], Vector3i(1, 1, 1))

	# ray tracing: a pedra entra na cena de sombra com os vértices já derretidos
	if rt != null and rt.supported:
		_rt_id = rt.add_dynamic(n, 16, _indices, null)
		if _rt_id >= 0:
			_rt_pass = kit.make_pass("rock_rt", [
				GpuKit.ubo(_params), GpuKit.ssbo(_static_buf), GpuKit.tex(near, _state[0]),
				GpuKit.ssbo(rt.vertex_buffer(_rt_id))], Vector3i(ceili(n / 64.0), 1, 1))

	var bin_groups := GpuKit.groups_2d(FireSim.SHAPE_SIZE)
	for mode in 4:
		var g := Vector3i(ceili(n / 64.0), 1, 1) if mode == 1 else bin_groups
		_shape_passes.append(kit.make_pass("rock_shape", [
			GpuKit.ubo(_params), GpuKit.ssbo(_static_buf), GpuKit.tex(near, _state[0]),
			GpuKit.ssbo(bins), GpuKit.ssbo(bins_tmp), GpuKit.img(sim.shape_tex)], g, {"MODE": mode}, "rockShape%d" % mode))


func _create_nodes() -> void:
	var material := ShaderMaterial.new()
	material.shader = ROCK_SHADER
	_textures = [GpuKit.as_texture_2d(_state[0]), GpuKit.as_texture_2d(_normal_tex), GpuKit.as_texture_2d(_base_normal_tex)]
	material.set_shader_parameter("state_tex", _textures[0])
	material.set_shader_parameter("normal_tex", _textures[1])
	material.set_shader_parameter("base_normal_tex", _textures[2])
	material.set_shader_parameter("rock_tex", ROCK_TEX)
	material.set_shader_parameter("base_point", _base_point)

	_mesh = ArrayMesh.new()
	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.name = "RockMesh"
	_mesh_instance.mesh = _mesh
	_mesh_instance.material_override = material
	_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(_mesh_instance)

	# poça de lava
	_pool_material = ShaderMaterial.new()
	_pool_material.shader = POOL_SHADER
	var plane := PlaneMesh.new()
	plane.size = Vector2(2, 2)
	_pool = MeshInstance3D.new()
	_pool.name = "LavaPool"
	_pool.mesh = plane
	_pool.material_override = _pool_material
	_pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_pool.position = Vector3(_base_point.x, 0.025, _base_point.z)
	_pool.visible = false
	add_child(_pool)

	# gotas de lava
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 8
	sphere.rings = 5
	var drip_shader := Shader.new()
	drip_shader.code = "shader_type spatial;\nrender_mode unshaded, shadows_disabled;\nvoid fragment() { ALBEDO = vec3(5.0, 1.5, 0.2); }\n"
	var drip_material := ShaderMaterial.new()
	drip_material.shader = drip_shader
	sphere.material = drip_material
	_drips = MultiMesh.new()
	_drips.transform_format = MultiMesh.TRANSFORM_3D
	_drips.mesh = sphere
	_drips.instance_count = DRIPS
	_drips.custom_aabb = AABB(Vector3(-8, -1, -8), Vector3(20, 12, 16))
	var drips_node := MultiMeshInstance3D.new()
	drips_node.name = "LavaDrips"
	drips_node.multimesh = _drips
	drips_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(drips_node)

	_drip_pos.resize(DRIPS)
	_drip_vel.resize(DRIPS)
	_drip_life.resize(DRIPS)
	_drip_size.resize(DRIPS)
	_hide_all_drips()


func _hide_all_drips() -> void:
	_drip_life.fill(0.0)
	var hidden := Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0, -10, 0))
	for d in DRIPS:
		_drips.set_instance_transform(d, hidden)


# ---- forma -------------------------------------------------------------------

func _n(x: float, y: float, z: float) -> float:
	return _noise.get_noise_3d(x, y, z)


## Nova pedra: raio por direção com ruído em três escalas, assentada no chão.
func _build_shape() -> void:
	var n := vertex_count
	var center := FireConfig.ROCK_CENTER
	var floor_y := -center.y + 0.02
	var s := _seed
	var positions := PackedVector3Array()
	positions.resize(n)
	var static_data := PackedFloat32Array()
	static_data.resize(n * 4)

	for i in n:
		var d := _dirs[i]
		# fbm de 4 oitavas
		var big := 0.0
		var amp := 0.5
		var f := 1.1
		for o in 4:
			big += amp * _n(d.x * f + s, d.y * f + s * 0.7, d.z * f - s)
			amp *= 0.5
			f *= 2.03
		var ridged := 1.0 - absf(_n(d.x * 3.1 + s, d.y * 3.1, d.z * 3.1)) * 2.0
		var fine := _n(d.x * 9.0 + s, d.y * 9.0, d.z * 9.0)
		var r := clampf(1.0 + big * 0.42 + ridged * 0.07 + fine * 0.03, 0.72, 1.3) * FireConfig.ROCK_RADIUS

		var y := d.y * r * 0.9
		# assenta no chão
		if y < floor_y + 0.35:
			y = floor_y + (y - floor_y) * 0.25 + ((floor_y - y) * 0.2 if y < floor_y else 0.0)
		if y < floor_y:
			y = floor_y

		var p := Vector3(center.x + d.x * r, center.y + y, center.z + d.z * r * 0.94)
		positions[i] = p
		var at := i * 4
		static_data[at] = p.x
		static_data[at + 1] = p.y
		static_data[at + 2] = p.z
		static_data[at + 3] = 0.75 + 0.5 * (_n(d.x * 5.0 - s, d.y * 5.0, d.z * 5.0 + s) * 0.5 + 0.5)

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_TEX_UV2] = _uv2
	arrays[Mesh.ARRAY_INDEX] = _indices
	_mesh.clear_surfaces()
	_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_mesh.custom_aabb = AABB(_base_point - Vector3(4, 0.5, 4), Vector3(8, 5, 8))
	_mesh_instance.visible = true

	RenderingServer.call_on_render_thread(_gpu_reset.bind(static_data.to_byte_array()))


func _gpu_reset(static_bytes: PackedByteArray) -> void:
	kit.update_buffer(_static_buf, static_bytes)
	kit.update_buffer(_params, _pack_params(0.0, 0.0, FireConfig.JET_DIR, 0.0))
	kit.clear_2d(_state[0], _tex_size, GpuKit.F_RGBA32F)
	kit.clear_2d(_state[1], _tex_size, GpuKit.F_RGBA32F)
	kit.run(_finalize_base_pass)
	kit.run_all(_shape_passes)
	_gpu_rt_vertices()


func reset() -> void:
	_seed += 11.31
	_epoch += 1
	melted = 0.0
	peak_heat = 0.0
	avg_heat = 0.0
	done = false
	exposure = 0.0
	smoke = 0.0
	glow = 0.0
	_pool_temp = 0.0
	_finish = 0.0
	_hot_valid = false
	_stats_pending = false
	_hide_all_drips()
	_pool.visible = false
	if rt != null:
		rt.set_enabled(_rt_id, true)
	_build_shape()
	_update_obstacle()


## Espelho do bloco RockParams de inc/rock_common.glslinc.
func _pack_params(dt: float, impact: float, jet_dir: Vector3, time: float) -> PackedByteArray:
	var m := FireConfig.MOUTH_POS
	# quanto mais a pedra some, mais as chamas a envolvem
	var wrap_amount := 0.2 + 0.55 * melted
	return PackedFloat32Array([
		jet_dir.x, jet_dir.y, jet_dir.z, impact,
		m.x, m.y, m.z, dt,
		_base_point.x, _base_point.y, _base_point.z, time,
		wrap_amount, _finish, float(vertex_count), float(TEX_W),
		1.0 if done else 0.0, float(_tick), 0.0, 0.0,
	]).to_byte_array()


func _gpu_update(params: PackedByteArray, write_shape: bool, epoch: int) -> void:
	kit.update_buffer(_params, params)
	kit.run(_step_pass)
	kit.run(_finalize_pass)
	if write_shape:
		kit.run_all(_shape_passes)
		_gpu_rt_vertices()
	if not _stats_pending:
		kit.run(_stats_pass)
		_stats_pending = true
		kit.rd.buffer_get_data_async(_stats_buf, _on_stats.bind(epoch))


func _gpu_rt_vertices() -> void:
	if _rt_id < 0:
		return
	kit.run(_rt_pass)
	rt.mark_dirty(_rt_id)


func _gpu_shape(params: PackedByteArray) -> void:
	kit.update_buffer(_params, params)
	kit.run_all(_shape_passes)


func _on_stats(bytes: PackedByteArray, epoch: int) -> void:
	_stats_pending = false
	if epoch != _epoch or done:
		return
	var f := bytes.to_float32_array()
	var sum_melt := 0.0
	var sum_heat := 0.0
	var peak := 0.0
	var best := 0.0
	_hot_valid = false
	for t in STAT_THREADS:
		var o := t * 12
		sum_melt += f[o]
		sum_heat += f[o + 1]
		peak = maxf(peak, f[o + 2])
		if f[o + 3] > best and f[o + 7] > 0.5:
			best = f[o + 3]
			_hot_valid = true
			hot_point = Vector3(f[o + 4], f[o + 5], f[o + 6])
			_hot_normal = Vector3(f[o + 8], f[o + 9], f[o + 10])
	melted = sum_melt / vertex_count
	avg_heat = sum_heat / vertex_count
	peak_heat = peak


## Atualização da pedra (30 Hz: o main chama a cada dois passos da simulação).
func update(dt: float, time: float, impact: float, jet_dir: Vector3) -> void:
	if impact > 0.05:
		exposure += dt * impact

	var active := impact > 0.01 or avg_heat > 0.004
	if (active or _finish > 0.0) and not done:
		_tick += 1
		RenderingServer.call_on_render_thread(_gpu_update.bind(_pack_params(dt, impact, jet_dir, time), _tick % 3 == 0, _epoch))

	# fim: o resto desaba rápido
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
		RenderingServer.call_on_render_thread(_gpu_shape.bind(_pack_params(dt, impact, jet_dir, time)))

	_update_drips(dt)

	# poça: cresce com o que derreteu, aquece com o fogo, esfria devagar
	var target_temp := minf(1.05, melted * 3.0) * (0.55 + 0.6 * impact)
	_pool_temp += (target_temp - _pool_temp) * minf(1.0, dt * (1.2 if target_temp > _pool_temp else 0.07))
	_pool_material.set_shader_parameter("pool_heat", _pool_temp)
	var pr := 0.35 + 2.2 * sqrt(melted)
	_pool.scale = Vector3(pr * 1.12, 1.0, pr)
	_pool.visible = melted > 0.004

	_update_obstacle()
	smoke = _pool_temp * 0.6 if done else minf(1.6, avg_heat * 2.6) * (1.0 - melted * 0.5)
	glow = avg_heat * avg_heat * (1.0 - melted) + _pool_temp * _pool_temp * minf(1.0, melted * 2.0) * 0.6


## O obstáculo da simulação encolhe junto com a pedra.
func _update_obstacle() -> void:
	var k := pow(maxf(0.0, 1.0 - melted), 0.55)
	obstacle_radius = FireConfig.ROCK_RADIUS * (0.001 if done else maxf(0.02, k))
	obstacle_center = Vector3(FireConfig.ROCK_CENTER.x, FireConfig.ROCK_CENTER.y * maxf(0.05, k), FireConfig.ROCK_CENTER.z)


func _update_drips(dt: float) -> void:
	# gota de lava no vértice mais quente que está derretendo
	if _hot_valid and randf() < dt * 34.0:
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
