class_name Dragon
extends Node3D
## Dragão procedural (wyvern: as asas são os braços), modelado em código a partir
## do concept gerado no Codex: escamas carvão, escudos vermelhos na barriga do
## queixo à cauda, membranas vermelhas, chifres e garras cor de osso.
##  - corpo/pescoço/cauda: tubo montado no shader de vértice sobre a espinha animada
##  - cabeça: crânio e mandíbula "lofted", coroa de chifres, dentes, língua, olhos
##  - pernas digitígradas com garras; asas com ossos, juntas e membrana recortada
##  - a garganta acende entre os escudos quando ele cospe fogo

const BODY_SHADER := preload("res://shaders/spatial/dragon_body.gdshader")
const SKIN_SHADER := preload("res://shaders/spatial/dragon_skin.gdshader")
const HORN_SHADER := preload("res://shaders/spatial/dragon_horn.gdshader")
const FLAT_SHADER := preload("res://shaders/spatial/dragon_flat.gdshader")
const GLOW_SHADER := preload("res://shaders/spatial/dragon_glow.gdshader")
const WING_SHADER := preload("res://shaders/spatial/dragon_wing.gdshader")
const SCALES_TEX := preload("res://assets/textures/scales.png")
const BELLY_TEX := preload("res://assets/textures/belly.png")
const WING_TEX := preload("res://assets/textures/wing.png")

const RINGS := 150
const SEGS := 28
const SPINE_N := 200
const SPIKES := 58
## de onde o fogo sai, no espaço da cabeça
const HEAD_MOUTH := Vector3(1.55, -0.22, 0.0)

## raio ao longo da espinha: [posição, raio] (repetido em dragon_body.gdshader)
const PROFILE: Array = [
	[0.00, 0.035], [0.15, 0.19], [0.3, 0.4], [0.42, 0.82], [0.5, 1.1], [0.6, 1.24],
	[0.7, 1.08], [0.77, 0.68], [0.84, 0.47], [0.93, 0.38], [1.0, 0.34]]

## Para a simulação: a boca e a direção do jato acompanham a cabeça.
var mouth_position: Vector3 = FireConfig.MOUTH_POS
var jet_direction: Vector3 = FireConfig.JET_DIR

var _head: Node3D
var _jaw: Node3D
var _wing_r: Node3D
var _wing_l: Node3D
var _body_material: ShaderMaterial
var _spikes: MultiMesh
var _spine_rest: Array[Vector3] = []
var _spine: Array[Vector3] = []
var _samples := PackedVector3Array()
var _table := PackedVector3Array()
var _lengths := PackedFloat32Array()
var _recoil := 0.0

## Peças rígidas para a cena de ray tracing: [{"verts", "indices", "node"}]
var _rt_parts: Array[Dictionary] = []
var _rt_body_id := -1
const RT_BODY_RINGS := 56
const RT_BODY_SEGS := 12


static func V(x: float, y: float, z: float) -> Vector3:
	return Vector3(x, y, z)


func setup() -> void:
	name = "Dragon"
	var head_mat := _skin_material(1.7)
	var limb_mat := _skin_material(0.85)
	var horn_mat := ShaderMaterial.new()
	horn_mat.shader = HORN_SHADER
	var tooth_mat := _flat_material(Vector3(0.7, 0.63, 0.5), 0.32, Vector3(1.3, 0.32, 0.03), 0.6)
	var tongue_mat := _flat_material(Vector3(0.42, 0.06, 0.05), 0.3, Vector3(2.4, 0.5, 0.05), 0.3)
	var eye_mat := _glow_material(0)
	var mouth_mat := _glow_material(1)
	var wing_mat := ShaderMaterial.new()
	wing_mat.shader = WING_SHADER
	wing_mat.set_shader_parameter("wing_tex", WING_TEX)

	_build_body(horn_mat)
	_build_head(head_mat, horn_mat, tooth_mat, tongue_mat, eye_mat, mouth_mat)
	_build_legs(limb_mat, horn_mat)
	_wing_r = _build_wing(1.0, limb_mat, horn_mat, wing_mat)
	_wing_l = _build_wing(-1.0, limb_mat, horn_mat, wing_mat)
	update(0.016, 0.0, 0.0)


# ---- ray tracing -------------------------------------------------------------

func _commit_rt(geo: GeoBuilder, material: Material, parent: Node3D, node_name: String, shadows: bool = true) -> MeshInstance3D:
	var node := geo.commit(material, parent, node_name, shadows)
	_rt_parts.append({"verts": geo.verts, "indices": geo.indices, "node": node})
	return node


## Entrega a geometria do dragão para a cena de sombra por ray tracing.
func register_rt(rt: RtScene) -> void:
	if rt == null or not rt.supported:
		return
	for part in _rt_parts:
		var verts: PackedVector3Array = part["verts"]
		var part_indices: PackedInt32Array = part["indices"]
		var node: Node3D = part["node"]
		rt.add_mesh(verts, part_indices, node)
	var indices := PackedInt32Array()
	for i in RT_BODY_RINGS - 1:
		for j in RT_BODY_SEGS:
			var k := i * (RT_BODY_SEGS + 1) + j
			indices.append_array([k, k + 1, k + RT_BODY_SEGS + 1, k + 1, k + RT_BODY_SEGS + 2, k + RT_BODY_SEGS + 1])
	_rt_body_id = rt.add_dynamic(RT_BODY_RINGS * (RT_BODY_SEGS + 1), 12, indices, self)
	_rt_parts.clear()


func rt_body_id() -> int:
	return _rt_body_id


## O corpo (tubo sobre a espinha) em baixa resolução, para a sombra: a malha de
## verdade só existe no shader de vértice. Sem a crista e a quilha.
func rt_body_vertices() -> PackedByteArray:
	var out := PackedFloat32Array()
	out.resize(RT_BODY_RINGS * (RT_BODY_SEGS + 1) * 3)
	var n := SPINE_N
	var at := 0
	for i in RT_BODY_RINGS:
		var t := float(i) / (RT_BODY_RINGS - 1)
		var f := t * (n - 1)
		var i0 := mini(n - 2, int(floorf(f)))
		var p := _samples[i0].lerp(_samples[i0 + 1], f - i0)
		var tangent := (_samples[mini(n - 1, i0 + 2)] - _samples[maxi(0, i0 - 1)]).normalized()
		var side := tangent.cross(Vector3.UP).normalized()
		var up := side.cross(tangent).normalized()
		var r := radius_at(t) * 0.97
		for j in RT_BODY_SEGS + 1:
			var ang := float(j) / RT_BODY_SEGS * TAU
			var v := p + up * (cos(ang) * r) + side * (sin(ang) * r)
			out[at] = v.x
			out[at + 1] = v.y
			out[at + 2] = v.z
			at += 3
	return out.to_byte_array()


# ---- materiais -------------------------------------------------------------

func _skin_material(tex_scale: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SKIN_SHADER
	m.set_shader_parameter("scales_tex", SCALES_TEX)
	m.set_shader_parameter("tex_scale", tex_scale)
	return m


func _flat_material(color: Vector3, roughness: float, breath_glow: Vector3, gi_amount: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = FLAT_SHADER
	m.set_shader_parameter("base_color", color)
	m.set_shader_parameter("roughness", roughness)
	m.set_shader_parameter("breath_glow", breath_glow)
	m.set_shader_parameter("gi_amount", gi_amount)
	return m


func _glow_material(mode: int) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = GLOW_SHADER
	m.set_shader_parameter("mode", mode)
	return m


# ---- corpo: espinha da cauda até a cabeça ------------------------------------

func _build_body(horn_mat: ShaderMaterial) -> void:
	_spine_rest = [
		V(-19.6, 0.3, 3.9), V(-18.0, 0.36, 2.7), V(-16.2, 0.5, 1.45), V(-14.4, 0.9, 0.45),
		V(-12.8, 1.75, 0.0), V(-11.4, 2.45, 0), V(-10.1, 2.85, 0), V(-9.0, 3.2, 0),
		V(-8.25, 3.9, 0), V(-7.8, 4.75, 0), V(-7.3, 5.25, 0), V(-6.65, 5.05, 0),
		V(0, 0, 0)]  # base da cabeça (preenchida a cada frame)
	_spine.assign(_spine_rest)
	_samples.resize(SPINE_N)
	_table.resize(SPINE_N + 1)
	_lengths.resize(SPINE_N + 1)

	# a malha só leva UV: o shader monta o tubo sobre as amostras da espinha
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for i in RINGS:
		for j in SEGS + 1:
			verts.append(Vector3.ZERO)
			uvs.append(Vector2(float(j) / SEGS, float(i) / (RINGS - 1)))
			if i < RINGS - 1 and j < SEGS:
				var k := i * (SEGS + 1) + j
				# frente no sentido horário (Godot)
				indices.append_array([k, k + SEGS + 1, k + 1, k + 1, k + SEGS + 1, k + SEGS + 2])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.custom_aabb = AABB(Vector3(-23, -1, -8), Vector3(20, 10, 16))

	_body_material = ShaderMaterial.new()
	_body_material.shader = BODY_SHADER
	_body_material.set_shader_parameter("scales_tex", SCALES_TEX)
	_body_material.set_shader_parameter("belly_tex", BELLY_TEX)
	var body := MeshInstance3D.new()
	body.name = "Body"
	body.mesh = mesh
	body.material_override = _body_material
	add_child(body)

	# espinhos dorsais (instanciados, seguem a espinha animada)
	var cone := GeoBuilder.new()
	cone.cone(0.5)
	_spikes = MultiMesh.new()
	_spikes.transform_format = MultiMesh.TRANSFORM_3D
	_spikes.mesh = cone.build_mesh()
	_spikes.instance_count = SPIKES
	_spikes.custom_aabb = AABB(Vector3(-23, -1, -8), Vector3(20, 10, 16))
	var spikes_node := MultiMeshInstance3D.new()
	spikes_node.name = "DorsalSpikes"
	spikes_node.multimesh = _spikes
	spikes_node.material_override = horn_mat
	add_child(spikes_node)


static func radius_at(t: float) -> float:
	for i in PROFILE.size() - 1:
		var a: Array = PROFILE[i]
		var b: Array = PROFILE[i + 1]
		if t <= float(b[0]):
			var k := (t - float(a[0])) / (float(b[0]) - float(a[0]))
			return float(a[1]) + (float(b[1]) - float(a[1])) * k * k * (3.0 - 2.0 * k)
	return float(PROFILE[PROFILE.size() - 1][1])


# ---- cabeça ------------------------------------------------------------------

static func _interp(sections: Array, x: float) -> Array:
	for i in sections.size() - 1:
		var a: Array = sections[i]
		var b: Array = sections[i + 1]
		if x <= float(b[0]):
			var k := maxf(0.0, (x - float(a[0])) / (float(b[0]) - float(a[0])))
			var out := []
			for j in a.size():
				out.append(float(a[j]) + (float(b[j]) - float(a[j])) * k)
			return out
	return sections[sections.size() - 1]


static func _fang(i: int) -> float:
	return 0.07 + 0.08 * absf(sin(i * 1.9)) + (0.1 if (i == 9 or i == 6) else 0.0)


func _build_head(head_mat: ShaderMaterial, horn_mat: ShaderMaterial, tooth_mat: ShaderMaterial, tongue_mat: ShaderMaterial, eye_mat: ShaderMaterial, mouth_mat: ShaderMaterial) -> void:
	_head = Node3D.new()
	_head.name = "Head"
	add_child(_head)

	# crânio: nuca larga, arcada da sobrancelha alta, focinho longo com a ponta mais cheia
	var skull_s := [
		[-0.16, 0.25, 0.25, -0.2], [0.05, 0.37, 0.39, -0.18], [0.28, 0.45, 0.45, -0.14], [0.5, 0.42, 0.46, -0.11],
		[0.68, 0.33, 0.33, -0.09], [0.9, 0.26, 0.23, -0.075], [1.15, 0.23, 0.2, -0.07], [1.4, 0.215, 0.195, -0.065],
		[1.6, 0.2, 0.2, -0.06], [1.76, 0.15, 0.14, -0.05], [1.86, 0.07, 0.06, -0.035], [1.9, 0.02, 0.02, -0.02]]
	var skull := GeoBuilder.new()
	skull.loft(skull_s)
	_commit_rt(skull, head_mat, _head, "Skull")

	var skin := GeoBuilder.new()
	var horn := GeoBuilder.new()
	for s: float in [-1.0, 1.0]:
		# arcada da sobrancelha, crista nasal e narinas
		skin.tube([V(0.24, 0.4, s * 0.31), V(0.5, 0.48, s * 0.33), V(0.76, 0.34, s * 0.25), V(1.1, 0.23, s * 0.17), V(1.5, 0.21, s * 0.13)],
			func(t: float) -> float: return 0.09 * (1.0 - t * 0.55), 12, 8)
		skin.tube([V(1.55, 0.2, s * 0.1), V(1.72, 0.2, s * 0.11), V(1.84, 0.11, s * 0.08)],
			func(t: float) -> float: return 0.055 * (1.0 - t * 0.4), 6, 7)
		# bochecha / músculo da mandíbula
		skin.tube([V(0.0, 0.02, s * 0.36), V(0.3, -0.02, s * 0.43), V(0.6, -0.04, s * 0.34)],
			func(t: float) -> float: return 0.13 * (1.0 - absf(t - 0.4)), 8, 8)

		# coroa: dois chifres principais, dois secundários, dois terciários
		horn.spike(V(0.16, 0.3, s * 0.24), V(-0.75, 0.74, s * 0.46), V(-1.7, 0.62, s * 0.36), 0.125, 18, 9)
		horn.spike(V(0.08, 0.14, s * 0.37), V(-0.5, 0.3, s * 0.62), V(-1.1, 0.14, s * 0.62), 0.09, 14, 8)
		horn.spike(V(0.04, -0.06, s * 0.36), V(-0.32, -0.08, s * 0.56), V(-0.72, -0.2, s * 0.56), 0.07, 12, 7)
		# espinhos da sobrancelha
		for i in 4:
			horn.straight(V(0.3 + i * 0.13, 0.44 - i * 0.03, s * (0.3 - i * 0.02)), V(0.16 + i * 0.12, 0.66 - i * 0.07, s * (0.42 - i * 0.03)), 0.045 - i * 0.005)
		# espinhos da bochecha e do queixo
		for i in 4:
			horn.straight(V(0.1 + i * 0.16, -0.1, s * (0.4 - i * 0.02)), V(-0.1 + i * 0.15, -0.26 - i * 0.01, s * (0.58 - i * 0.04)), 0.045)

	# crista central de espinhos sobre o crânio e chifre nasal
	for i in 6:
		horn.straight(V(0.42 - i * 0.11, 0.44 - i * 0.03, 0), V(0.24 - i * 0.13, 0.7 - i * 0.05, 0), 0.055 - i * 0.004)
	horn.straight(V(1.62, 0.2, 0), V(1.5, 0.36, 0), 0.05)
	_commit_rt(skin, head_mat, _head, "HeadSkin")
	_commit_rt(horn, horn_mat, _head, "HeadHorns")

	# olhos
	for s: float in [-1.0, 1.0]:
		var eye_geo := GeoBuilder.new()
		eye_geo.blob(Vector3.ZERO, 0.062, Vector3.ONE)
		var eye := eye_geo.commit(eye_mat, _head, "Eye", false)
		var rotation_basis := Basis.from_euler(Vector3(-0.25 * s, (0.0 if s > 0.0 else PI) + 0.35 * s, 0.0), EULER_ORDER_XYZ)
		eye.transform = Transform3D(rotation_basis * Basis.from_scale(Vector3(1.25, 0.8, 0.55)), V(0.6, 0.27, s * 0.31))

	# dentes superiores: fileira irregular com presas na frente
	var teeth_u := GeoBuilder.new()
	for s: float in [-1.0, 1.0]:
		for i in 12:
			var x := 0.6 + i * 0.105
			var sec := _interp(skull_s, x)
			var w: float = sec[1]
			var bot: float = sec[3]
			teeth_u.straight(V(x, bot + 0.02, s * w * 0.86), V(x + 0.03, bot - _fang(i), s * w * 0.9), 0.03, 5, 6)
	for z: float in [-0.06, 0.06]:
		teeth_u.straight(V(1.84, -0.03, z), V(1.87, -0.15, z), 0.025, 5, 6)
	_commit_rt(teeth_u, tooth_mat, _head, "TeethUpper", false)

	# mandíbula (gira em torno do eixo z na articulação)
	_jaw = Node3D.new()
	_jaw.name = "Jaw"
	_jaw.position = V(0.14, -0.15, 0)
	_head.add_child(_jaw)

	var jaw_s := [
		[-0.12, 0.3, 0.0, -0.2], [0.15, 0.39, 0.0, -0.26], [0.42, 0.34, -0.01, -0.22], [0.75, 0.25, -0.015, -0.15],
		[1.1, 0.205, -0.02, -0.115], [1.4, 0.18, -0.02, -0.105], [1.58, 0.14, -0.02, -0.1], [1.68, 0.06, -0.03, -0.06]]
	var jaw_geo := GeoBuilder.new()
	jaw_geo.loft(jaw_s)
	_commit_rt(jaw_geo, head_mat, _jaw, "JawBone")

	var teeth_l := GeoBuilder.new()
	for s: float in [-1.0, 1.0]:
		for i in 11:
			var x := 0.48 + i * 0.105
			var w: float = _interp(jaw_s, x)[1]
			teeth_l.straight(V(x, -0.03, s * w * 0.82), V(x + 0.02, 0.05 + _fang(i + 3) * 0.8, s * w * 0.86), 0.027, 5, 6)
	_commit_rt(teeth_l, tooth_mat, _jaw, "TeethLower", false)

	# espinhos do queixo
	var chin := GeoBuilder.new()
	for i in 5:
		chin.straight(V(1.45 - i * 0.24, -0.11 - i * 0.02, 0), V(1.28 - i * 0.25, -0.3 - i * 0.03, 0), 0.045)
	_commit_rt(chin, horn_mat, _jaw, "ChinSpikes")

	# língua
	var tongue := GeoBuilder.new()
	tongue.tube([V(0.25, -0.03, 0), V(0.7, 0.0, 0), V(1.1, 0.02, 0), V(1.42, 0.07, 0)],
		func(t: float) -> Vector2: return Vector2(0.13 * (1.0 - t * 0.8), 0.035 * (1.0 - t * 0.5)), 12, 10)
	_commit_rt(tongue, tongue_mat, _jaw, "Tongue", false)

	# garganta em brasa
	var gullet_geo := GeoBuilder.new()
	gullet_geo.blob(Vector3.ZERO, 1.0, Vector3.ONE, 14, 10)
	var gullet := gullet_geo.commit(mouth_mat, _head, "Gullet", false)
	gullet.transform = Transform3D(Basis.from_scale(Vector3(0.5, 0.1, 0.24)), V(0.5, -0.13, 0))


# ---- pernas traseiras (digitígradas) -----------------------------------------

func _build_legs(limb_mat: ShaderMaterial, horn_mat: ShaderMaterial) -> void:
	var skin := GeoBuilder.new()
	var claws := GeoBuilder.new()
	for s: float in [-1.0, 1.0]:
		var hip := V(-11.4, 2.35, s * 0.95)
		var knee := V(-10.1, 1.35, s * 1.62)
		var ankle := V(-11.3, 0.8, s * 1.7)
		var foot := V(-10.6, 0.18, s * 1.75)

		skin.blob(V(-11.45, 2.3, s * 0.95), 1.0, V(1.2, 1.05, 0.66))  # anca
		skin.tube([hip, hip.lerp(knee, 0.5) + V(0.12, 0.1, s * 0.08), knee],
			func(t: float) -> Vector2: return Vector2(0.64 - t * 0.28, 0.92 - t * 0.46), 14, 12)  # coxa
		skin.tube([knee, knee.lerp(ankle, 0.45) + V(-0.14, 0.02, 0), ankle],
			func(t: float) -> Vector2: return Vector2(0.32 - t * 0.11, 0.46 - 0.22 * t + 0.12 * sin(t * PI)), 12, 10)  # canela
		skin.tube([ankle, ankle.lerp(foot, 0.5) + V(0.06, 0.04, 0), foot],
			func(t: float) -> float: return 0.23 - t * 0.04, 10, 9)  # metatarso
		skin.blob(foot, 0.25, V(1.3, 0.7, 1.2))
		claws.straight(knee + V(0.28, 0.1, 0), knee + V(0.62, 0.34, 0), 0.08)  # espinho do joelho

		# três dedos à frente e um atrás, com garras
		for toe: Array in [[-0.5, 0.82], [0.0, 0.95], [0.5, 0.82], [PI, 0.5]]:
			var ang: float = toe[0]
			var length: float = toe[1]
			var d := V(cos(ang), 0, sin(ang) * s)
			var tip := foot + d * length
			tip.y = 0.09
			var mid := foot + d * (length * 0.5)
			mid.y = 0.2
			skin.tube([foot, mid, tip], func(t: float) -> float: return 0.135 - t * 0.045, 8, 8)
			var c1 := tip + d * 0.2
			c1.y = 0.17
			var c2 := tip + d * 0.42
			c2.y = 0.0
			claws.spike(tip + V(0, 0.03, 0), c1, c2, 0.09, 8, 7)
	_commit_rt(skin, limb_mat, self, "Legs")
	_commit_rt(claws, horn_mat, self, "LegClaws")


# ---- asas --------------------------------------------------------------------

func _build_wing(s: float, limb_mat: ShaderMaterial, horn_mat: ShaderMaterial, wing_mat: ShaderMaterial) -> Node3D:
	var group := Node3D.new()
	group.name = "WingR" if s > 0.0 else "WingL"
	group.position = V(-9.05, 3.4, s * 0.8)
	add_child(group)

	# pontos relativos ao ombro
	var E := V(-1.7, 2.5, s * 2.0)
	var W := V(0.6, 5.0, s * 3.7)
	var F: Array[Vector3] = [
		W + V(1.5, 0.9, s * 0.7),  # garra do polegar
		W + V(0.6, 3.9, s * 3.4),
		W + V(-2.7, 2.9, s * 5.0),
		W + V(-5.4, -0.1, s * 4.6),
		W + V(-6.2, -3.9, s * 1.9)]
	var A := V(-3.3, -1.1, s * 0.1)  # prende no quadril

	var bones := GeoBuilder.new()
	var horn := GeoBuilder.new()
	bones.blob(V(-0.1, 0.0, -s * 0.12), 0.6, V(1.35, 1.1, 0.5))  # ombro
	bones.tube([Vector3.ZERO, E * 0.5 + V(0, 0.2, 0), E],
		func(t: float) -> Vector2: return Vector2(0.3 - t * 0.12, 0.42 - t * 0.2), 12, 10)  # braço
	bones.blob(E, 0.24, Vector3.ONE)
	bones.tube([E, E.lerp(W, 0.5) + V(-0.15, 0, 0), W],
		func(t: float) -> float: return 0.2 - t * 0.07 + 0.04 * sin(t * PI), 12, 9)  # antebraço
	bones.blob(W, 0.2, V(1.1, 1, 1))

	for i in range(1, F.size()):
		var mid := W.lerp(F[i], 0.5) + V(0, 0.3, 0)
		var finger: Array[Vector3] = [W, mid, F[i]]
		bones.tube(finger, func(t: float) -> float: return 0.085 * (1.0 - t * 0.8) + 0.012, 18, 7)
		# juntas dos dedos
		var segments := GeoBuilder.catmull_segments(finger)
		for k: float in [0.36, 0.7]:
			bones.blob(GeoBuilder.catmull_point(segments, k), 0.085 * (1.0 - k * 0.6) + 0.02, Vector3.ONE)
		# garra na ponta de cada dedo
		var dir := (F[i] - mid).normalized()
		horn.spike(F[i], F[i] + dir * 0.25 + V(0, -0.06, 0), F[i] + dir * 0.45 + V(0, -0.26, 0), 0.05, 8, 6)

	bones.tube([W, W.lerp(F[0], 0.6), F[0]], func(t: float) -> float: return 0.1 * (1.0 - t * 0.6) + 0.01, 8, 7)
	horn.spike(F[0], F[0] + V(0.4, 0.05, s * 0.05), F[0] + V(0.62, -0.36, s * 0.05), 0.1, 10, 8)  # garra do polegar

	_commit_rt(bones, limb_mat, group, "WingBones")
	_commit_rt(horn, horn_mat, group, "WingClaws")

	# membrana: painéis em leque com a borda de fuga recortada
	var membrane := GeoBuilder.new()
	_panel(membrane, W, F[1], F[2], 0.34, 0.0, 0.2)
	_panel(membrane, W, F[2], F[3], 0.34, 0.2, 0.4)
	_panel(membrane, W, F[3], F[4], 0.34, 0.4, 0.6)
	_panel(membrane, W, F[4], A, 0.26, 0.6, 0.8)
	_panel(membrane, A, W, E, 0.0, 0.8, 0.9)
	_panel(membrane, A, E, Vector3.ZERO, 0.0, 0.9, 1.0)
	_commit_rt(membrane, wing_mat, group, "Membrane")
	return group


static func _panel(geo: GeoBuilder, apex: Vector3, a: Vector3, b: Vector3, scallop: float, u0: float, u1: float) -> void:
	const N := 16
	const M := 10
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	var mid := a.lerp(b, 0.5)
	for i in N + 1:
		var st := float(i) / N
		var edge := a.lerp(b, st) + (apex - mid) * (scallop * sin(PI * st))
		for j in M + 1:
			var p := apex.lerp(edge, float(j) / M)
			# a membrana embarriga entre os dedos
			p.x -= sin(PI * st) * sin(PI * j / M) * 0.3
			v.append(p)
			uv.append(Vector2(u0 + (u1 - u0) * st, float(j) / M))
			if i < N and j < M:
				var k := i * (M + 1) + j
				idx.append_array([k, k + M + 1, k + 1, k + 1, k + M + 1, k + M + 2])
	geo.add(v, uv, idx, false)


# ---- animação ------------------------------------------------------------------

## `fire` = envelope do sopro (0..1).
func update(dt: float, time: float, fire: float) -> void:
	_recoil += (fire - _recoil) * minf(1.0, dt * 3.0)
	var breath := 0.03 * sin(time * 1.3) + 0.03 * fire

	# a cabeça treme e balança de leve; o jato segue a cabeça
	var shake := fire * 0.012
	var dir := FireConfig.JET_DIR
	dir.y += sin(time * 0.7) * 0.012 + sin(time * 23.0) * shake
	dir.z += sin(time * 0.53 + 1.0) * 0.02 + sin(time * 19.0 + 2.0) * shake
	dir = dir.normalized()
	jet_direction = dir

	var head_dir := dir
	var head_side := (Vector3(0, 0, 1) - head_dir * head_dir.z).normalized()
	var head_up := head_side.cross(head_dir).normalized()

	# boca fixa no mundo (com um respiro); a base da cabeça recua a partir dela
	var mouth := FireConfig.MOUTH_POS
	mouth.y += sin(time * 0.9) * 0.03
	mouth -= head_dir * (_recoil * 0.12)
	mouth_position = mouth
	var head_base := mouth - head_dir * HEAD_MOUTH.x - head_up * HEAD_MOUTH.y

	_head.transform = Transform3D(Basis(head_dir, head_up, head_side), head_base)
	_jaw.rotation = Vector3(0, 0, -(0.12 + 0.52 * minf(1.0, fire * 1.6) + sin(time * 17.0) * 0.012 * fire))

	# espinha: a cauda ondula, o pescoço acompanha a cabeça
	var last := _spine.size() - 1
	for i in last:
		var r := _spine_rest[i]
		var tail := maxf(0.0, 1.0 - i / 4.5)
		var neck := maxf(0.0, (i - 7) / 4.0)
		_spine[i] = Vector3(
			r.x - neck * _recoil * 0.1,
			r.y + neck * sin(time * 0.9 - i * 0.5) * 0.05 + tail * sin(time * 0.8 + i) * 0.05,
			r.z + tail * sin(time * 0.6 + i * 0.9) * 0.5 + neck * sin(time * 0.53 + 1.0) * 0.06)
	_spine[last] = head_base + head_dir * 0.04
	_spine[last - 1] = head_base - head_dir * 0.78 + head_up * 0.24

	_sample_spine()
	_body_material.set_shader_parameter("spine", _samples)
	_body_material.set_shader_parameter("breath", breath)

	# espinhos ao longo do dorso: maiores nos ombros, pequenos na cauda e na nuca
	var n := SPINE_N
	for i in SPIKES:
		var t := 0.06 + (float(i) / (SPIKES - 1)) * 0.91
		var f := t * (n - 1)
		var i0 := mini(n - 2, int(floorf(f)))
		var p := _samples[i0].lerp(_samples[i0 + 1], f - i0)
		var tangent := (_samples[mini(n - 1, i0 + 2)] - _samples[maxi(0, i0 - 1)]).normalized()
		var side := tangent.cross(Vector3.UP).normalized()
		var up := side.cross(tangent).normalized()
		var r := radius_at(t)
		var size := (0.14 + 0.46 * r) * (0.78 + 0.22 * sin(i * 2.4))
		var lean := (up - tangent * 0.6).normalized()
		var orient := Basis(Quaternion(Vector3.UP, lean)) * Basis.from_scale(Vector3(size * 0.4, size * 1.35, size * 0.18))
		_spikes.set_instance_transform(i, Transform3D(orient, p + up * (r * 1.08)))

	# asas: respiram devagar e abrem quando ele cospe
	var flap := sin(time * 0.8) * 0.035 + _recoil * 0.13
	_wing_r.basis = Basis.from_euler(Vector3(flap, -_recoil * 0.06, 0.0), EULER_ORDER_XYZ)
	_wing_l.basis = Basis.from_euler(Vector3(-flap, _recoil * 0.06, 0.0), EULER_ORDER_XYZ)


## 200 pontos a distâncias iguais sobre a curva que passa pelos 13 pontos da espinha.
func _sample_spine() -> void:
	var segments := GeoBuilder.catmull_segments(_spine)
	var total := 0.0
	var prev := GeoBuilder.catmull_point(segments, 0.0)
	_table[0] = prev
	_lengths[0] = 0.0
	for i in range(1, SPINE_N + 1):
		var p := GeoBuilder.catmull_point(segments, float(i) / SPINE_N)
		total += p.distance_to(prev)
		_table[i] = p
		_lengths[i] = total
		prev = p
	var k := 0
	for i in SPINE_N:
		var target := total * i / (SPINE_N - 1)
		while k < SPINE_N - 1 and _lengths[k + 1] < target:
			k += 1
		var span := _lengths[k + 1] - _lengths[k]
		_samples[i] = _table[k].lerp(_table[k + 1], clampf((target - _lengths[k]) / span, 0.0, 1.0) if span > 1e-9 else 0.0)
