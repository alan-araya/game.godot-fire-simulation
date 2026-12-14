extends SceneTree
## Gera o boneco de teste segurando um escudo de madeira com ferro (feito uma vez; depois
## edite a cena no editor):
##   assets/models/boneco/*.res          uma malha fechada por peça (segmentos, tábuas, aro, umbo, cintas)
##   scenes/burnables/boneco.tscn        Burnable (gira) com um BurnablePart por segmento, mais madeira e ferro,
##                                       e o ReceptorFogo (BonecoFireReceiver: eventos do fogo e vida por segmento)
##
## godot --headless --path . --script tools/modelos/boneco.gd [-- --forcar]
## Sem --forcar, não sobrescreve a cena se ela já existe (as malhas são sempre refeitas).
##
## O boneco olha para -x (para o dragão), com os pés na origem: a esquerda dele é +z. As
## peças são caixas subdivididas deformadas (cada vértice tem 3 a 6 vizinhos, sem polo), com
## arestas de ~2,5 cm: o calor conduz pelas arestas e o volume de distância sai dos vértices.

const MODEL_DIR := "res://assets/models/boneco/"
const SCENE := "res://scenes/burnables/boneco.tscn"
const MAT_BONECO := "res://assets/burnables/boneco.tres"
const MAT_MADEIRA := "res://assets/burnables/boneco_escudo_madeira.tres"
const MAT_FERRO := "res://assets/burnables/boneco_escudo_ferro.tres"
const EDGE := 0.025

## Escudo: centro, raio e espessura (de frente para -x, à frente do boneco). Grande o bastante
## para a sombra dele (o jato desce ~14°) cobrir da cabeça às coxas; panturrilhas e pés ficam
## de fora e esquentam pelo fogo que passa por baixo.
const SHIELD_C := Vector3(-0.52, 1.3, 0.0)
const SHIELD_R := 0.6
const SHIELD_T := 0.035

## Segmentos do boneco: [nó, rótulo no HUD, de, até, raio em "de", raio em "até", achatamento z].
## Cada segmento é uma peça, como num boneco de madeira articulado: o calor passa de um para
## o outro só onde encostam (contact_conductance do material). As mãos (ponta dos antebraços)
## ficam a ~1,5 cm do verso do escudo e trocam calor com ele do mesmo jeito.
var SEGMENTS := [
	["Cabeca", "cabeça", Vector3(0.0, 1.55, 0.0), Vector3(-0.02, 1.76, 0.0), 0.1, 0.1, 0.82],
	["Tronco", "tronco", Vector3(0.03, 0.9, 0.0), Vector3(0.02, 1.46, 0.0), 0.15, 0.17, 1.45],
	["BracoE", "braço esquerdo", Vector3(0.02, 1.38, 0.25), Vector3(-0.12, 1.14, 0.25), 0.058, 0.05, 1.0],
	["AntebracoE", "antebraço esquerdo", Vector3(-0.15, 1.15, 0.24), Vector3(-0.505, 1.28, 0.1), 0.048, 0.042, 1.0],
	["BracoD", "braço direito", Vector3(0.02, 1.38, -0.25), Vector3(-0.08, 1.12, -0.28), 0.058, 0.05, 1.0],
	["AntebracoD", "antebraço direito", Vector3(-0.11, 1.11, -0.27), Vector3(-0.5, 1.12, -0.15), 0.048, 0.042, 1.0],
	["CoxaE", "coxa esquerda", Vector3(0.03, 0.9, 0.1), Vector3(-0.04, 0.5, 0.11), 0.085, 0.064, 1.0],
	["CoxaD", "coxa direita", Vector3(0.03, 0.9, -0.1), Vector3(-0.04, 0.5, -0.11), 0.085, 0.064, 1.0],
	["PanturrilhaE", "panturrilha esquerda", Vector3(-0.04, 0.47, 0.11), Vector3(0.02, 0.1, 0.11), 0.062, 0.045, 1.0],
	["PanturrilhaD", "panturrilha direita", Vector3(-0.04, 0.47, -0.11), Vector3(0.02, 0.1, -0.11), 0.062, 0.045, 1.0],
	["PeE", "pé esquerdo", Vector3(0.06, 0.05, 0.11), Vector3(-0.17, 0.045, 0.12), 0.05, 0.045, 1.15],
	["PeD", "pé direito", Vector3(0.06, 0.05, -0.11), Vector3(-0.17, 0.045, -0.12), 0.05, 0.045, 1.15],
]


func _init() -> void:
	var force := OS.get_cmdline_user_args().has("--forcar")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(MODEL_DIR))
	var meshes := {}
	var total := 0

	# ---- boneco ----
	for seg: Array in SEGMENTS:
		var mesh := _segment(seg[2], seg[3], seg[4], seg[5], seg[6])
		meshes[seg[0]] = [mesh]
		# o pescoço vai junto com a cabeça
		if seg[0] == "Cabeca":
			meshes[seg[0]].append(_segment(Vector3(0.025, 1.42, 0.0), Vector3(0.01, 1.56, 0.0), 0.048, 0.044, 1.0))

	# ---- escudo: tábuas (disco levemente abaulado) e ferro (aro, umbo e duas cintas) ----
	meshes["Madeira"] = [_disc()]
	var iron: Array = [_torus()]
	iron.append(_ellipsoid(SHIELD_C + Vector3(-SHIELD_T * 0.5 - 0.03, 0.0, 0.0), Vector3(0.07, 0.13, 0.13), Basis.IDENTITY,
		func(p: Vector3) -> Vector2: return Vector2(p.z, p.y) * 2.0))
	for dy in [-0.27, 0.27]:
		var half := sqrt(SHIELD_R * SHIELD_R - dy * dy) - 0.02
		iron.append(_strap(SHIELD_C + Vector3(-SHIELD_T * 0.5 - 0.004, dy, 0.0), half))
	meshes["Ferro"] = iron

	for key: String in meshes:
		var list: Array = meshes[key]
		for i in list.size():
			var m: ArrayMesh = list[i]
			total += m.surface_get_array_len(0)
			var path := MODEL_DIR + "%s%s.res" % [key.to_lower(), "" if i == 0 else "_%d" % i]
			var err := ResourceSaver.save(m, path)
			if err != OK:
				push_error("falhou ao gravar %s: %d" % [path, err])
			m.take_over_path(path)
	print("malhas: %d peças, %d vértices" % [meshes.size(), total])

	if FileAccess.file_exists(SCENE) and not force:
		print("cena já existe (use --forcar para refazer): ", SCENE)
		quit()
		return
	_build_scene(meshes)
	quit()


# ---- cena -------------------------------------------------------------------------

func _build_scene(meshes: Dictionary) -> void:
	var root := Burnable.new()
	root.name = "Boneco"
	root.burn_material = load(MAT_BONECO)
	root.rotatable = true
	root.vol_pad = 0.3
	for seg: Array in SEGMENTS:
		_add_part(root, root, seg[0], seg[1], null, meshes[seg[0]])
	var shield := Node3D.new()
	shield.name = "Escudo"
	root.add_child(shield)
	shield.owner = root
	_add_part(root, shield, "Madeira", "escudo (madeira)", load(MAT_MADEIRA), meshes["Madeira"])
	_add_part(root, shield, "Ferro", "escudo (ferro)", load(MAT_FERRO), meshes["Ferro"])
	# eventos do fogo: o modelo de quem recebe (troque o script pelo do seu jogo)
	var receiver := BonecoFireReceiver.new()
	receiver.name = "ReceptorFogo"
	root.add_child(receiver)
	receiver.owner = root
	var packed := PackedScene.new()
	packed.pack(root)
	var err := ResourceSaver.save(packed, SCENE)
	print("cena: ", SCENE, " ", "ok" if err == OK else "erro %d" % err)
	root.free()


func _add_part(root: Node, parent: Node, node_name: String, label: String, mat: BurnableMaterial, list: Array) -> void:
	var part := BurnablePart.new()
	part.name = node_name
	part.label = label
	part.burn_material = mat
	parent.add_child(part)
	part.owner = root
	for i in list.size():
		var mi := MeshInstance3D.new()
		mi.name = "Malha" if i == 0 else "Malha%d" % (i + 1)
		mi.mesh = list[i]
		part.add_child(mi)
		mi.owner = root


# ---- peças --------------------------------------------------------------------------

## Segmento de A a B: corpo arredondado (seção elíptica com achatamento `flat` em z),
## raio de ra a rb, pontas redondas.
func _segment(a: Vector3, b: Vector3, ra: float, rb: float, flat: float) -> ArrayMesh:
	var axis := b - a
	var length := axis.length()
	var y := axis / length
	var ref := Vector3(0, 0, 1) if absf(y.z) < 0.9 else Vector3(1, 0, 0)
	var x := ref.cross(y).normalized()
	var z := x.cross(y)
	var basis := Basis(x, y, z)
	var rc := (ra + rb) * 0.5
	var h := maxf(0.0, length * 0.5 - rc * 0.85)
	var rmax := maxf(ra, rb) * maxf(1.0, flat)
	var n_round := maxi(3, ceili(TAU * rmax / 4.0 / EDGE))
	var n_len := maxi(2, ceili((2.0 * h + 2.0 * rc) / EDGE * 0.75))
	var center := (a + b) * 0.5
	return _box(Vector3i(n_round, n_len, n_round), func(c: Vector3) -> Vector3:
		var s := c.normalized()
		var t := (c.y + 1.0) * 0.5
		var r := lerpf(ra, rb, t)
		return center + basis * Vector3(s.x * r, s.y * rc + c.y * h, s.z * r * flat),
		func(p: Vector3) -> Vector2: return Vector2(p.z + p.x, p.y))


func _ellipsoid(center: Vector3, radii: Vector3, basis: Basis, uv: Callable) -> ArrayMesh:
	var rmax := maxf(radii.x, maxf(radii.y, radii.z))
	var n := maxi(3, ceili(TAU * rmax / 4.0 / EDGE))
	return _box(Vector3i(n, n, n), func(c: Vector3) -> Vector3:
		var s := c.normalized()
		return center + basis * Vector3(s.x * radii.x, s.y * radii.y, s.z * radii.z), uv)


## Tábuas: disco de frente para -x, abaulado 2,5 cm no centro. As faces ±x da caixa viram as
## faces do disco (quadrado → disco sem polo) e as outras quatro, a borda.
func _disc() -> ArrayMesh:
	var n := ceili(TAU * SHIELD_R / 4.0 / EDGE)
	return _box(Vector3i(2, n, n), func(c: Vector3) -> Vector3:
		var u := c.y
		var v := c.z
		var d := Vector2(u * sqrt(1.0 - v * v * 0.5), v * sqrt(1.0 - u * u * 0.5))
		var dome := 0.025 * (1.0 - d.length_squared())
		return SHIELD_C + Vector3(c.x * SHIELD_T * 0.5 - dome, d.x * SHIELD_R, d.y * SHIELD_R),
		func(p: Vector3) -> Vector2: return Vector2(p.z / (2.0 * SHIELD_R) + 0.5, 0.5 - (p.y - SHIELD_C.y) / (2.0 * SHIELD_R)))


## Aro de ferro: toro em volta da borda das tábuas.
func _torus() -> ArrayMesh:
	var big := SHIELD_R
	var small := Vector2(0.028, 0.022)   # x (espessura) e raio
	var nu := ceili(TAU * big / EDGE)
	var nv := maxi(8, ceili(TAU * small.x / EDGE))
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	for i in nu:
		var a := TAU * i / nu
		var ring := Vector3(0.0, cos(a), sin(a))
		for j in nv:
			var b := TAU * j / nv
			var p := SHIELD_C + Vector3(-0.004, 0.0, 0.0) + ring * (big + cos(b) * small.y) + Vector3(sin(b) * small.x, 0.0, 0.0)
			verts.append(p)
			uvs.append(Vector2(a * big * 2.0, b * small.x * 2.0))
	var tris := PackedInt32Array()
	for i in nu:
		for j in nv:
			var q0 := i * nv + j
			var q1 := ((i + 1) % nu) * nv + j
			var q2 := ((i + 1) % nu) * nv + (j + 1) % nv
			var q3 := i * nv + (j + 1) % nv
			tris.append_array([q0, q1, q2, q0, q2, q3])
	var out_dir := func(t: int) -> Vector3:
		var p: Vector3 = verts[tris[t]]
		var rel := p - SHIELD_C
		var on_ring := Vector3(0.0, rel.y, rel.z).normalized() * big + SHIELD_C
		return p - on_ring
	return _finish(verts, uvs, tris, out_dir)


## Cinta de ferro horizontal na frente das tábuas (caixa achatada de pontas redondas),
## acompanhando o abaulado do disco.
func _strap(center: Vector3, half: float) -> ArrayMesh:
	var n_len := ceili(2.0 * half / EDGE)
	var dy := center.y - SHIELD_C.y
	return _box(Vector3i(2, 3, n_len), func(c: Vector3) -> Vector3:
		var s := c.normalized()
		var z := c.z * half + s.z * 0.01
		var dome := 0.025 * maxf(0.0, 1.0 - (dy * dy + z * z) / (SHIELD_R * SHIELD_R))
		return center + Vector3(c.x * 0.006 + s.x * 0.004 - dome, c.y * 0.022, z),
		func(p: Vector3) -> Vector2: return Vector2(p.z, p.y) * 2.0)


# ---- malha: caixa subdividida deformada -------------------------------------------------

## Superfície de uma caixa com n.x × n.y × n.z divisões, cada ponto c ∈ [-1, 1]³ levado por
## `shape`. Os vértices das arestas da caixa são compartilhados (rede inteira), então a malha
## sai fechada; a ordem dos triângulos segue a do Godot (horário visto de fora).
func _box(n: Vector3i, shape: Callable, uv: Callable) -> ArrayMesh:
	var index := {}
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var cube := PackedVector3Array()
	var tris := PackedInt32Array()
	var face_normal := PackedVector3Array()
	for axis in 3:
		for side in [-1, 1]:
			var u_axis := (axis + 1) % 3
			var v_axis := (axis + 2) % 3
			var nu: int = n[u_axis]
			var nv: int = n[v_axis]
			var ids := PackedInt32Array()
			ids.resize((nu + 1) * (nv + 1))
			for i in nu + 1:
				for j in nv + 1:
					var g := Vector3i.ZERO
					g[axis] = 0 if side < 0 else n[axis]
					g[u_axis] = i
					g[v_axis] = j
					if not index.has(g):
						var c := Vector3(2.0 * g.x / n.x - 1.0, 2.0 * g.y / n.y - 1.0, 2.0 * g.z / n.z - 1.0)
						index[g] = verts.size()
						var p: Vector3 = shape.call(c)
						verts.append(p)
						cube.append(c)
						uvs.append(uv.call(p))
					ids[i * (nv + 1) + j] = index[g]
			var fn := Vector3.ZERO
			fn[axis] = side
			for i in nu:
				for j in nv:
					var a := ids[i * (nv + 1) + j]
					var b := ids[(i + 1) * (nv + 1) + j]
					var c2 := ids[(i + 1) * (nv + 1) + j + 1]
					var d := ids[i * (nv + 1) + j + 1]
					# a diagonal alterna para a malha não ter direção preferida
					if (i + j) % 2 == 0:
						tris.append_array([a, b, c2, a, c2, d])
					else:
						tris.append_array([a, b, d, b, c2, d])
					face_normal.append(fn)
					face_normal.append(fn)
	# sentido: no espaço da caixa a normal do triângulo tem de apontar para dentro (horário de fora)
	for t in range(0, tris.size(), 3):
		var n0 := (cube[tris[t + 1]] - cube[tris[t]]).cross(cube[tris[t + 2]] - cube[tris[t]])
		if n0.dot(face_normal[t / 3]) > 0.0:
			var tmp := tris[t + 1]
			tris[t + 1] = tris[t + 2]
			tris[t + 2] = tmp
	return _finish(verts, uvs, tris, Callable())


## Normais suaves (soma das faces) e a malha. `out_dir`, se vier, corrige o sentido de
## cada triângulo (o toro é montado sem saber qual lado é fora).
func _finish(verts: PackedVector3Array, uvs: PackedVector2Array, tris: PackedInt32Array, out_dir: Callable) -> ArrayMesh:
	if out_dir.is_valid():
		for t in range(0, tris.size(), 3):
			var n0 := (verts[tris[t + 1]] - verts[tris[t]]).cross(verts[tris[t + 2]] - verts[tris[t]])
			if n0.dot(out_dir.call(t)) > 0.0:
				var tmp := tris[t + 1]
				tris[t + 1] = tris[t + 2]
				tris[t + 2] = tmp
	var normals := PackedVector3Array()
	normals.resize(verts.size())
	normals.fill(Vector3.ZERO)
	for t in range(0, tris.size(), 3):
		# horário visto de fora: a normal de fora é o produto ao contrário
		var fnrm := (verts[tris[t + 2]] - verts[tris[t]]).cross(verts[tris[t + 1]] - verts[tris[t]])
		for k in 3:
			normals[tris[t + k]] += fnrm
	for i in normals.size():
		normals[i] = normals[i].normalized()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = tris
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
