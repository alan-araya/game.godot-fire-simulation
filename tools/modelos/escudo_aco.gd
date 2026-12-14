extends SceneTree
## Gera o escudo de aço polido do corredor (feito uma vez; depois edite a cena no editor):
##   assets/models/escudo_aco/escudo_aco.res   malha do escudo (face, aro e verso numa superfície)
##   scenes/escudo_aco.tscn                     escudo pendurado na parede + sonda de reflexo
##
## godot --headless --path . --script tools/modelos/escudo_aco.gd [-- --forcar]
## Sem --forcar, não sobrescreve a cena se ela já existe (a malha é sempre refeita).
##
## Escudo "heater" (o de cavaleiro): topo reto, laterais retas e a ponta de baixo feita de dois
## arcos. A face é abaulada (curva em x), com uma nervura vertical no meio e um umbo liso: a
## curvatura é o que faz o reflexo das tochas correr pela superfície quando a câmera anda.
## Referencial do escudo: face para +z, +y para cima, origem no centro da face. Referencial da
## cena: a parede é o plano z = 0 e o escudo sai para +z (igual à tocha), inclinado para a frente.
##
## A cor do vértice separa as regiões para o material: r = 0 face polida, r = 1 aro e verso
## (aço escovado, mais áspero).

const MESH_PATH := "res://assets/models/escudo_aco/escudo_aco.res"
const SCENE := "res://scenes/escudo_aco.tscn"
const MATERIAL := "res://assets/materials/aco_polido.tres"

const HALF_W := 0.28       # meia largura (m)
const TOP := 0.3           # altura do topo acima do centro
const SIDE_END := 0.05     # onde as laterais retas viram os arcos da ponta
const BOTTOM := -0.42      # ponta de baixo
const CORNER := 0.035      # raio dos cantos de cima
const BULGE := 0.012       # abaulado da face (no meio): mais que isso encolhe o reflexo
const RIDGE := 0.0         # altura da nervura vertical (0: sem; com ela a chama aparece duas vezes)
const BOSS_R := 0.06       # raio do umbo
const BOSS_H := 0.035      # altura do umbo
const BOSS_C := Vector2(0.0, -0.08)   # abaixo do meio: a chama refletida aparece acima dele
const RIM_R := 0.012       # raio do tubo do aro
const THICK := 0.01        # espessura da chapa (verso)
const TILT := 2.0          # inclinação para a frente (graus): mais que isso o reflexo de quem está de pé é o teto
## Altura do centro do escudo na parede (a da cena do corredor): a sonda conta com ela para
## cobrir do piso ao teto. Pendurado a 1,75 m, quem está de pé (1,6 m) vê no meio do escudo a
## chama da tocha do outro lado (a ~2 m).
const MOUNT_Y := 1.75

const OUTLINE_N := 192     # pontos no contorno
const RINGS := 64          # anéis do centro até o contorno
const TUBE_N := 12         # lados do tubo do aro


func _init() -> void:
	var force := OS.get_cmdline_user_args().has("--forcar")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(MESH_PATH.get_base_dir()))
	var mesh := build_mesh()
	var err := ResourceSaver.save(mesh, MESH_PATH)
	if err != OK:
		push_error("falhou ao gravar %s: %d" % [MESH_PATH, err])
	mesh.take_over_path(MESH_PATH)
	print("malha: %d vértices, %d triângulos" % [mesh.surface_get_array_len(0), mesh.surface_get_array_index_len(0) / 3])
	if FileAccess.file_exists(SCENE) and not force:
		print("cena já existe (use --forcar para refazer): ", SCENE)
		quit()
		return
	_build_scene(mesh)
	quit()


func _build_scene(mesh: ArrayMesh) -> void:
	var root := Node3D.new()
	root.name = "EscudoAco"
	var model := MeshInstance3D.new()
	model.name = "Modelo"
	model.mesh = mesh
	model.material_override = load(MATERIAL)
	# camada 2: a sonda de reflexo não se enxerga (senão o escudo apareceria no próprio reflexo)
	model.layers = 2
	var tilt := deg_to_rad(TILT)
	# inclinado para a frente; a ponta de baixo encosta (quase) na parede
	model.transform = Transform3D(Basis(Vector3.RIGHT, tilt), Vector3(0, 0, -BOTTOM * sin(tilt) + THICK + 0.02))
	root.add_child(model)
	model.owner = root

	# sonda de reflexo: o vão do corredor em frente ao escudo, de parede a parede (3,2 m), do
	# piso ao teto; projeção em caixa, para o reflexo das paredes cair no lugar certo
	var probe := ReflectionProbe.new()
	probe.name = "Sonda"
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	probe.box_projection = true
	probe.interior = true
	probe.size = Vector3(4.0, 2.75, 3.2)
	probe.position = Vector3(0.0, 1.375 - MOUNT_Y, 1.6)
	probe.origin_offset = Vector3(0.0, 0.0, -1.0)
	probe.cull_mask = 0xFFFFF & ~2
	probe.reflection_mask = 2
	probe.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
	probe.max_distance = 30.0
	# a sonda funde o reflexo perto das faces da caixa (1 m por padrão): o escudo fica a 10 cm
	# da face da parede e sairia sem reflexo nenhum
	probe.blend_distance = 0.05
	root.add_child(probe)
	probe.owner = root

	var packed := PackedScene.new()
	packed.pack(root)
	var err := ResourceSaver.save(packed, SCENE)
	print("cena: ", SCENE, " ", "ok" if err == OK else "erro %d" % err)
	root.free()


# ---- forma --------------------------------------------------------------------------

## Contorno no sentido anti-horário visto de frente, começando no meio do topo.
static func outline() -> PackedVector2Array:
	# metade direita: topo (do meio ao canto), canto, lateral, arco até a ponta; a esquerda é o
	# espelho. Monta no sentido horário visto de frente e inverte no fim.
	var pts := PackedVector2Array()
	var d := SIDE_END - BOTTOM
	# arco direito: centro em (HALF_W - R, SIDE_END), de (HALF_W, SIDE_END) até (0, BOTTOM)
	var arc_r := (HALF_W * HALF_W + d * d) / (2.0 * HALF_W)
	var cr := Vector2(HALF_W - arc_r, SIDE_END)
	var a_end := atan2(BOTTOM - cr.y, 0.0 - cr.x)
	var path: Array[Vector2] = []
	var step := 0.004
	# topo, do meio até o início do canto
	_line(path, Vector2(0.0, TOP), Vector2(HALF_W - CORNER, TOP), step)
	# canto direito
	var cc := Vector2(HALF_W - CORNER, TOP - CORNER)
	_arc(path, cc, CORNER, PI * 0.5, 0.0, step)
	_line(path, Vector2(HALF_W, TOP - CORNER), Vector2(HALF_W, SIDE_END), step)
	_arc(path, cr, arc_r, 0.0, a_end, step)
	# metade esquerda: espelho da direita, de baixo para cima
	var right := path.duplicate()
	for i in range(right.size() - 1, -1, -1):
		var p: Vector2 = right[i]
		if p.x > 1e-5:
			path.append(Vector2(-p.x, p.y))
	# reamostra por comprimento de arco
	var total := 0.0
	for i in path.size():
		total += path[i].distance_to(path[(i + 1) % path.size()])
	var seg := total / OUTLINE_N
	var i0 := 0
	var walked := 0.0
	for k in OUTLINE_N:
		var target := k * seg
		while i0 < path.size() and walked + path[i0].distance_to(path[(i0 + 1) % path.size()]) < target:
			walked += path[i0].distance_to(path[(i0 + 1) % path.size()])
			i0 += 1
		var a := path[i0 % path.size()]
		var b := path[(i0 + 1) % path.size()]
		var l := maxf(a.distance_to(b), 1e-6)
		pts.append(a.lerp(b, clampf((target - walked) / l, 0.0, 1.0)))
	pts.reverse()
	return pts


static func _line(path: Array[Vector2], a: Vector2, b: Vector2, step: float) -> void:
	var n := maxi(1, ceili(a.distance_to(b) / step))
	for i in n:
		path.append(a.lerp(b, float(i) / n))


static func _arc(path: Array[Vector2], c: Vector2, r: float, a0: float, a1: float, step: float) -> void:
	var n := maxi(2, ceili(absf(a1 - a0) * r / step))
	for i in n:
		var a := lerpf(a0, a1, float(i) / n)
		path.append(c + Vector2(cos(a), sin(a)) * r)


## Altura da face (z) no ponto (x, y).
static func height(p: Vector2) -> float:
	var u := clampf(p.x / HALF_W, -1.0, 1.0)
	var z := BULGE * (1.0 - u * u)
	# nervura vertical, some perto do umbo e das pontas
	var along := sstep(TOP, TOP - 0.06, p.y) * sstep(BOTTOM + 0.02, BOTTOM + 0.12, p.y)
	var off_boss := sstep(BOSS_R * 0.9, BOSS_R * 1.4, p.distance_to(BOSS_C))
	z += RIDGE * exp(-pow(p.x / 0.011, 2.0)) * along * off_boss
	# umbo: cúpula lisa (derivada contínua na borda)
	var q := p.distance_squared_to(BOSS_C) / (BOSS_R * BOSS_R)
	if q < 1.0:
		z += BOSS_H * (1.0 - q) * (1.0 - q)
	return z


static func sstep(e0: float, e1: float, x: float) -> float:
	var t := clampf((x - e0) / (e1 - e0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


static func normal_at(p: Vector2) -> Vector3:
	var e := 0.0015
	var dx := (height(p + Vector2(e, 0)) - height(p - Vector2(e, 0))) / (2.0 * e)
	var dy := (height(p + Vector2(0, e)) - height(p - Vector2(0, e))) / (2.0 * e)
	return Vector3(-dx, -dy, 1.0).normalized()


# ---- malha ----------------------------------------------------------------------------

static func build_mesh() -> ArrayMesh:
	var ring := outline()
	var n := ring.size()
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var idx := PackedInt32Array()
	var face_col := Color(0, 0, 0)
	var rough_col := Color(1, 0, 0)

	# ---- face: centro + anéis até o contorno (encolhido para o tubo do aro cobrir a borda)
	var inset := RIM_R * 0.6
	var face0 := verts.size()
	verts.append(Vector3(0.0, 0.0, height(Vector2.ZERO)))
	normals.append(normal_at(Vector2.ZERO))
	uvs.append(Vector2(0.5, 0.5))
	colors.append(face_col)
	for j in range(1, RINGS + 1):
		var s := float(j) / RINGS
		for i in n:
			var o := ring[i]
			var p := o * s - o.normalized() * inset * s
			verts.append(Vector3(p.x, p.y, height(p)))
			normals.append(normal_at(p))
			uvs.append(Vector2(p.x / (2.0 * HALF_W) + 0.5, 0.5 - p.y / (TOP - BOTTOM)))
			colors.append(face_col)
	# triângulos: horário visto de frente (+z) = frente no Godot
	for i in n:
		var a := face0 + 1 + i
		var b := face0 + 1 + (i + 1) % n
		_tri(idx, face0, a, b, verts, Vector3.BACK)
	for j in range(1, RINGS):
		for i in n:
			var a := face0 + 1 + (j - 1) * n + i
			var b := face0 + 1 + (j - 1) * n + (i + 1) % n
			var c := face0 + 1 + j * n + i
			var d := face0 + 1 + j * n + (i + 1) % n
			_tri(idx, a, c, d, verts, Vector3.BACK)
			_tri(idx, a, d, b, verts, Vector3.BACK)

	# ---- verso: chapa plana atrás da face, um pouco menor
	var back0 := verts.size()
	verts.append(Vector3(0.0, 0.0, -THICK))
	normals.append(Vector3.FORWARD)
	uvs.append(Vector2(0.5, 0.5))
	colors.append(rough_col)
	for i in n:
		var o := ring[i] - ring[i].normalized() * inset
		verts.append(Vector3(o.x, o.y, height(o) - THICK))
		normals.append(Vector3.FORWARD)
		uvs.append(Vector2(o.x, o.y))
		colors.append(rough_col)
	for i in n:
		_tri(idx, back0, back0 + 1 + (i + 1) % n, back0 + 1 + i, verts, Vector3.FORWARD)

	# ---- aro: tubo em volta do contorno, cobrindo a borda da face e do verso
	var rim0 := verts.size()
	for i in n:
		var o := ring[i] - ring[i].normalized() * inset
		var prev := ring[(i - 1 + n) % n]
		var next := ring[(i + 1) % n]
		var tangent := Vector3(next.x - prev.x, next.y - prev.y, 0.0).normalized()
		var out := Vector3(tangent.y, -tangent.x, 0.0)
		# para fora do escudo (o contorno é anti-horário: a normal à direita aponta para fora)
		if out.dot(Vector3(o.x, o.y, 0.0)) < 0.0:
			out = -out
		var c := Vector3(o.x, o.y, height(o) - THICK * 0.5) + out * RIM_R * 0.35
		for k in TUBE_N:
			var a := TAU * k / TUBE_N
			var nrm := out * cos(a) + Vector3.BACK * sin(a)
			verts.append(c + nrm * RIM_R)
			normals.append(nrm)
			uvs.append(Vector2(float(i) / n * 8.0, float(k) / TUBE_N))
			colors.append(rough_col)
	for i in n:
		for k in TUBE_N:
			var a := rim0 + i * TUBE_N + k
			var b := rim0 + i * TUBE_N + (k + 1) % TUBE_N
			var c := rim0 + ((i + 1) % n) * TUBE_N + k
			var d := rim0 + ((i + 1) % n) * TUBE_N + (k + 1) % TUBE_N
			_tri_n(idx, a, c, d, verts, normals)
			_tri_n(idx, a, d, b, verts, normals)

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Triângulo com a frente para `facing` (o Godot desenha a frente no sentido horário).
static func _tri(idx: PackedInt32Array, a: int, b: int, c: int, v: PackedVector3Array, facing: Vector3) -> void:
	var n := (v[c] - v[a]).cross(v[b] - v[a])
	if n.dot(facing) >= 0.0:
		idx.append_array([a, b, c])
	else:
		idx.append_array([a, c, b])


## Igual, com a frente para o lado das normais dos vértices.
static func _tri_n(idx: PackedInt32Array, a: int, b: int, c: int, v: PackedVector3Array, nrm: PackedVector3Array) -> void:
	_tri(idx, a, b, c, v, nrm[a] + nrm[b] + nrm[c])
