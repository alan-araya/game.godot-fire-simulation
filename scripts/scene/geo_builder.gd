class_name GeoBuilder
extends RefCounted
## Acumula peças de geometria procedural (tubos, espinhos, bolhas, "lofts") e
## gera uma malha única com normais suaves. É o que o `mergeGeometries` +
## `computeVertexNormals` faziam no dragão original.
##
## As peças são geradas com a face da frente no sentido anti-horário (convenção do
## three.js). `add()` confere pelo volume com sinal se a peça ficou do avesso e
## corrige; `commit()` inverte tudo para o sentido horário, que é a frente no Godot.

var verts := PackedVector3Array()
var uvs := PackedVector2Array()
var indices := PackedInt32Array()


# ---- curva Catmull-Rom centrípeta (a mesma do three.js) -------------------

## Coeficientes cúbicos de cada trecho: [c0, c1, c2, c3] por trecho.
static func catmull_segments(points: Array[Vector3]) -> Array:
	var count := points.size()
	var out := []
	for i in count - 1:
		var p0: Vector3 = points[i - 1] if i > 0 else points[0] * 2.0 - points[1]
		var p1 := points[i]
		var p2 := points[i + 1]
		var p3: Vector3 = points[i + 2] if i + 2 < count else points[count - 1] * 2.0 - points[count - 2]
		var dt0 := pow(p0.distance_squared_to(p1), 0.25)
		var dt1 := pow(p1.distance_squared_to(p2), 0.25)
		var dt2 := pow(p2.distance_squared_to(p3), 0.25)
		if dt1 < 1e-4:
			dt1 = 1.0
		if dt0 < 1e-4:
			dt0 = dt1
		if dt2 < 1e-4:
			dt2 = dt1
		var t1 := ((p1 - p0) / dt0 - (p2 - p0) / (dt0 + dt1) + (p2 - p1) / dt1) * dt1
		var t2 := ((p2 - p1) / dt1 - (p3 - p1) / (dt1 + dt2) + (p3 - p2) / dt2) * dt1
		out.append([p1, t1, (p2 - p1) * 3.0 - t1 * 2.0 - t2, (p1 - p2) * 2.0 + t1 + t2])
	return out


static func catmull_point(segments: Array, t: float) -> Vector3:
	var count := segments.size()
	var p := clampf(t, 0.0, 1.0) * count
	var i := mini(count - 1, int(floorf(p)))
	var w := p - i
	var c: Array = segments[i]
	var c0: Vector3 = c[0]
	var c1: Vector3 = c[1]
	var c2: Vector3 = c[2]
	var c3: Vector3 = c[3]
	return c0 + (c1 + (c2 + c3 * w) * w) * w


## `count` + 1 pontos a intervalos iguais do parâmetro (getPoints do three.js).
static func catmull_points(points: Array[Vector3], count: int) -> PackedVector3Array:
	var segments := catmull_segments(points)
	var out := PackedVector3Array()
	out.resize(count + 1)
	for i in count + 1:
		out[i] = catmull_point(segments, float(i) / count)
	return out


# ---- peças ---------------------------------------------------------------

## Junta uma peça (triângulos na convenção do three.js), corrigindo se estiver do avesso.
func add(part_verts: PackedVector3Array, part_uvs: PackedVector2Array, part_indices: PackedInt32Array, closed: bool = true) -> void:
	var flip := false
	if closed and part_verts.size() > 0:
		var center := Vector3.ZERO
		for v in part_verts:
			center += v
		center /= part_verts.size()
		var volume := 0.0
		for i in range(0, part_indices.size(), 3):
			var a := part_verts[part_indices[i]] - center
			var b := part_verts[part_indices[i + 1]] - center
			var c := part_verts[part_indices[i + 2]] - center
			volume += a.dot(b.cross(c))
		flip = volume < 0.0
	var base := verts.size()
	verts.append_array(part_verts)
	if part_uvs.size() == part_verts.size():
		uvs.append_array(part_uvs)
	else:
		var blank := PackedVector2Array()
		blank.resize(part_verts.size())
		uvs.append_array(blank)
	for i in range(0, part_indices.size(), 3):
		indices.append(base + part_indices[i])
		if flip:
			indices.append(base + part_indices[i + 2])
			indices.append(base + part_indices[i + 1])
		else:
			indices.append(base + part_indices[i + 1])
			indices.append(base + part_indices[i + 2])


## Tubo sobre uma lista de pontos. `radius_fn(t)` devolve um raio (float) ou
## Vector2(lateral, vertical). UV: x em volta (0 = dorso), y ao longo (0..1).
func tube_on(pts: PackedVector3Array, radius_fn: Callable, rings: int, segs: int) -> void:
	var count := pts.size()
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	for i in rings:
		var t := float(i) / (rings - 1)
		var f := t * (count - 1)
		var i0 := mini(count - 2, int(floorf(f)))
		var p := pts[i0].lerp(pts[i0 + 1], f - i0)
		var tangent := (pts[mini(count - 1, i0 + 2)] - pts[maxi(0, i0 - 1)]).normalized()
		var side := tangent.cross(Vector3.UP)
		if side.length_squared() < 1e-5:
			side = Vector3(0, 0, 1)
		side = side.normalized()
		var up := side.cross(tangent).normalized()
		var radius: Variant = radius_fn.call(t)
		var rx: float
		var ry: float
		if radius is Vector2:
			rx = (radius as Vector2).x
			ry = (radius as Vector2).y
		else:
			rx = float(radius)
			ry = rx
		var cap := 0.02 if (i == 0 or i == rings - 1) else 1.0
		for j in segs + 1:
			var ang := float(j) / segs * TAU  # 0 = dorso, PI = barriga
			v.append(p + up * (cos(ang) * ry * cap) + side * (sin(ang) * rx * cap))
			uv.append(Vector2(float(j) / segs, t))
			if i < rings - 1 and j < segs:
				var k := i * (segs + 1) + j
				idx.append_array([k, k + 1, k + segs + 1, k + 1, k + segs + 2, k + segs + 1])
	add(v, uv, idx)


## Tubo estático sobre uma curva suave que passa pelos pontos dados.
func tube(points: Array[Vector3], radius_fn: Callable, rings: int = 14, segs: int = 10) -> void:
	tube_on(catmull_points(points, rings * 2), radius_fn, rings, segs)


## Espinho / garra / chifre curvo: afina até a ponta.
func spike(base: Vector3, mid: Vector3, tip: Vector3, radius: float, rings: int = 10, segs: int = 7) -> void:
	tube([base, mid, tip], func(t: float) -> float: return radius * pow(1.0 - t, 0.85) + radius * 0.04, rings, segs)


func straight(base: Vector3, tip: Vector3, radius: float, rings: int = 6, segs: int = 6) -> void:
	spike(base, base.lerp(tip, 0.5), tip, radius, rings, segs)


## Esfera achatada / esticada.
func blob(center: Vector3, radius: float, scale: Vector3, width_segs: int = 16, height_segs: int = 12) -> void:
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	for iy in height_segs + 1:
		var fv := float(iy) / height_segs
		for ix in width_segs + 1:
			var fu := float(ix) / width_segs
			var p := Vector3(-cos(fu * TAU) * sin(fv * PI), cos(fv * PI), sin(fu * TAU) * sin(fv * PI)) * radius
			v.append(p * scale + center)
			uv.append(Vector2(fu, 1.0 - fv))
	for iy in height_segs:
		for ix in width_segs:
			var a := iy * (width_segs + 1) + ix + 1
			var b := iy * (width_segs + 1) + ix
			var c := (iy + 1) * (width_segs + 1) + ix
			var d := (iy + 1) * (width_segs + 1) + ix + 1
			if iy != 0:
				idx.append_array([a, b, d])
			if iy != height_segs - 1:
				idx.append_array([b, c, d])
	add(v, uv, idx)


## Casca "lofted" por seções ao longo de X: cada seção = [x, meia largura, topo, fundo].
func loft(sections: Array, segs: int = 22) -> void:
	var v := PackedVector3Array()
	var idx := PackedInt32Array()
	var count := sections.size()
	for i in count:
		var s: Array = sections[i]
		var x: float = s[0]
		var w: float = s[1]
		var top: float = s[2]
		var bot: float = s[3]
		var cy := (top + bot) * 0.5
		for j in segs + 1:
			var a := float(j) / segs * TAU
			var c := cos(a)
			var sn := sin(a)
			var z := signf(sn) * pow(absf(sn), 0.72) * w
			var y := cy + pow(c, 0.75) * (top - cy) if c >= 0.0 else cy - pow(-c, 0.9) * (cy - bot)
			v.append(Vector3(x, y, z))
			if i < count - 1 and j < segs:
				var k := i * (segs + 1) + j
				idx.append_array([k, k + segs + 1, k + 1, k + 1, k + segs + 1, k + segs + 2])
	for end: int in [0, count - 1]:
		var s: Array = sections[end]
		var center := v.size()
		v.append(Vector3(s[0], (float(s[2]) + float(s[3])) * 0.5, 0.0))
		for j in segs:
			var k := end * (segs + 1) + j
			if end == 0:
				idx.append_array([center, k, k + 1])
			else:
				idx.append_array([center, k + 1, k])
	add(v, PackedVector2Array(), idx)


## Cone com a base em y = 0 e a ponta em y = 1 (espinhos do dorso).
func cone(radius: float, segs: int = 6, rings: int = 3) -> void:
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	for i in rings + 1:
		var t := float(i) / rings
		for j in segs + 1:
			var a := float(j) / segs * TAU
			v.append(Vector3(sin(a) * radius * (1.0 - t), t, cos(a) * radius * (1.0 - t)))
			uv.append(Vector2(float(j) / segs, t))
			if i < rings and j < segs:
				var k := i * (segs + 1) + j
				idx.append_array([k, k + 1, k + segs + 1, k + 1, k + segs + 2, k + segs + 1])
	var center := v.size()
	v.append(Vector3.ZERO)
	uv.append(Vector2(0.5, 0.0))
	for j in segs:
		idx.append_array([center, j + 1, j])
	add(v, uv, idx)


# ---- saída ---------------------------------------------------------------

func build_mesh() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	# frente no sentido horário (Godot)
	var godot_indices := PackedInt32Array()
	godot_indices.resize(indices.size())
	for i in range(0, indices.size(), 3):
		godot_indices[i] = indices[i]
		godot_indices[i + 1] = indices[i + 2]
		godot_indices[i + 2] = indices[i + 1]
	arrays[Mesh.ARRAY_INDEX] = godot_indices
	var st := SurfaceTool.new()
	st.create_from_arrays(arrays)
	st.generate_normals()
	return st.commit()


func commit(material: Material, parent: Node3D, node_name: String, shadows: bool = true) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = node_name
	node.mesh = build_mesh()
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)
	return node
