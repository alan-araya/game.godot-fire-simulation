class_name RockBody
extends Burnable
## A pedra: icosaedro subdividido (~20 mil vértices) com raio por direção vindo de ruído
## em três escalas, assentado no chão. Cada R gera outra pedra. A física (calor que
## conduz pela malha, derretimento a 0,72, lava que escorre para a base) vem do
## BurnableMaterial (assets/burnables/rocha.tres), como nos outros corpos.
##
## O nó fica na base da pedra (no chão); o centro fica FireConfig.ROCK_CENTER.y acima.

const ROCK_TEX := preload("res://assets/textures/rock.png")
## subdivisões do icosaedro (mesmo valor do original: ~20 mil vértices)
const DETAIL := 44

var _dirs := PackedVector3Array()
var _seed := 3.7


func _uses_mesh_normals() -> bool:
	return false


# o fogo foi ajustado em volta da pedra nominal: centro e raio do original
func _obstacle_center(_lo: Vector3, _hi: Vector3) -> Vector3:
	return global_position + Vector3(0.0, FireConfig.ROCK_CENTER.y, 0.0)


func _front_radius(_measured: float) -> float:
	return FireConfig.ROCK_RADIUS


func _create_nodes() -> void:
	super._create_nodes()
	_material.set_shader_parameter("albedo_tex", ROCK_TEX)


func _load_source() -> void:
	if _dirs.is_empty():
		_build_topology()
	_build_shape()


func _new_shape() -> void:
	_seed += 11.31
	_build_shape()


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

	# o Godot desenha a frente no sentido horário: inverte a ordem
	_sim_tris.resize(tris.size())
	for i in range(0, tris.size(), 3):
		_sim_tris[i] = tris[i]
		_sim_tris[i + 1] = tris[i + 2]
		_sim_tris[i + 2] = tris[i + 1]


func _n(x: float, y: float, z: float) -> float:
	return _noise.get_noise_3d(x, y, z)


## Nova pedra: raio por direção com ruído em três escalas, assentada no chão.
func _build_shape() -> void:
	var n := _dirs.size()
	var center := global_position + Vector3(0.0, FireConfig.ROCK_CENTER.y, 0.0)
	var floor_y := -FireConfig.ROCK_CENTER.y + 0.02
	var s := _seed
	_positions.resize(n)
	_jitter.resize(n)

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

		_positions[i] = Vector3(center.x + d.x * r, center.y + y, center.z + d.z * r * 0.94)
		_jitter[i] = 0.75 + 0.5 * (_n(d.x * 5.0 - s, d.y * 5.0, d.z * 5.0 + s) * 0.5 + 0.5)

	var normals := PackedVector3Array()
	normals.resize(n)
	normals.fill(Vector3.UP)
	var sim_index := PackedInt32Array()
	sim_index.resize(n)
	for i in n:
		sim_index[i] = i
	var uv := PackedVector2Array()
	uv.resize(n)
	_render = {"vertex": _positions, "normal": normals, "uv": uv, "sim_index": sim_index, "index": _sim_tris}
