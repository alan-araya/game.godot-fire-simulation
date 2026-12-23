class_name AnyFireBlast
extends Node3D
## What an explosion throws around its fire: sparks, dirt, broken pieces, burning chunks with their
## tails, dust and the flash. Internal: AnyFireExplosion creates it and tells it the time.
## AnyFireFallback creates one too, with nothing but a fireball made of puffs.
##
## Each layer is one mesh whose vertex shader works out where every piece is from the age of the
## blast (shaders/anyfire_blast.gdshaderinc). Nothing is simulated on the CPU, it can start at any
## moment, it follows slow motion and it looks the same in the three renderers.

const SPARKS := preload("res://addons/anyfire/shaders/anyfire_blast_sparks.gdshader")
const DEBRIS := preload("res://addons/anyfire/shaders/anyfire_blast_debris.gdshader")
const PUFFS := preload("res://addons/anyfire/shaders/anyfire_blast_puffs.gdshader")
const PICTURE := preload("res://addons/anyfire/props/puffs.png")
const SPRAY := 3
const TAIL := 44
## Seconds (at size 1) until the last piece is gone.
const LIFE := 7.6
const BALL_LIFE := 5.8
const MAX_LUMPS := 96            # the same as in the shader
const FLASH_ENERGY := 90.0

static var _meshes := {}

## How many of each. Set them before set_up().
var sparks := 900
var dirt := 520
var pieces := 26
var chunks := 12
var dust := 84
var spray := 120
var dust_color := Color(0.5, 0.45, 0.38)
var flash := 1.0
## Lumps of the fireball, for where there are no compute shaders to simulate it.
var ball := 0

var _mats: Array[ShaderMaterial] = []
var _parts: Array[MeshInstance3D] = []
var _light: OmniLight3D
var _ball: ShaderMaterial
var _lumps := PackedVector4Array()       # around, along the roll, how deep, place in the stem (0: not in it)
var _scale := 1.0
var _centre := Vector3.ZERO


func _init() -> void:
	top_level = true


## Has the meshes built and the shaders compiled before the first explosion: every layer is drawn
## for a few frames in front of the camera, with nothing to see in it.
static func prewarm(parent: Node, tree: SceneTree, ramp: Texture2D, with_ball := false) -> void:
	var b := AnyFireBlast.new()
	if with_ball:
		b.ball = MAX_LUMPS
	parent.add_child(b)
	b.set_up(ramp)
	for i in 8:
		await tree.process_frame
		if not is_instance_valid(b):
			return
		var cam := tree.root.get_camera_3d()
		if cam != null and b.is_inside_tree():
			b.global_position = cam.global_position
	b.queue_free()


func set_up(ramp: Texture2D) -> void:
	for m in _parts:
		m.queue_free()
	_parts.clear()
	_mats.clear()
	if dirt + pieces > 0:
		_add(_solid_mesh(dirt, pieces), DEBRIS, ramp, 0.0)
	var puffs := [dust, spray * SPRAY, chunks * TAIL, 1 if flash > 0.0 else 0]
	if puffs.max() > 0:
		for side in [-1.0, 1.0]:
			_add_puffs(puffs, ramp, side)
	_ball = null
	if ball > 0:
		ball = mini(ball, MAX_LUMPS)
		_ball = _add_puffs([0, 0, 0, 0, ball], ramp, 0.0)
		_lumps.resize(ball)
		for i in ball:
			var stem := randf_range(0.05, 1.0) if i % 5 == 0 else 0.0
			_lumps[i] = Vector4(i * 2.39996, randf() * TAU, sqrt(randf_range(0.1, 1.0)), stem)
	if sparks > 0:
		for side in [-1.0, 1.0]:
			_add(_quad_mesh([sparks]), SPARKS, ramp, side)
	if flash > 0.0 and _light == null:
		_light = OmniLight3D.new()
		_light.light_color = Color(1.0, 0.86, 0.66)
		_light.light_specular = 0.3
		_light.omni_attenuation = 1.2
		_light.visible = false
		add_child(_light)


## at: where it goes off. high: metres down to the ground (INF: none near).
func start(at: Vector3, size: float, high: float, wind: Vector3, ambient: Vector3) -> void:
	_scale = size
	var open := smoothstep(0.6, 2.2, high / size) if high < INF else 1.0
	# in mid-air everything leaves from the middle of the ball, which starts out going up
	at.y += 0.9 * open * size
	high += 0.9 * open * size
	_centre = at
	global_transform = Transform3D(Basis.IDENTITY, at)
	var seed_ := randf()
	var sun := AnyFireServer.get_instance(self).sun_for(get_world_3d())
	for m in _mats:
		m.set_shader_parameter("sun_dir", sun[0])
		m.set_shader_parameter("sun_light", sun[1])
		m.set_shader_parameter("seed", seed_)
		m.set_shader_parameter("centre", at)
		m.set_shader_parameter("scale", size)
		m.set_shader_parameter("ground", -high / size if high < INF else -1e6)
		m.set_shader_parameter("open", open)
		m.set_shader_parameter("wind", wind / sqrt(size))
		m.set_shader_parameter("ambient", ambient)
	var reach := 34.0 * size
	for p in _parts:
		p.custom_aabb = AABB(Vector3.ONE * -reach, Vector3.ONE * reach * 2.0)
		var side: float = p.get_meta("side")
		p.sorting_offset = side * 2.0 * size
	if _light != null:
		_light.omni_range = 34.0 * size


## clock: seconds since the blast. middle: the middle of the box of the fire, for the sorting.
## lamp: the light of the fire (only the Compatibility renderer needs to be told).
func show_at(clock: float, middle: Vector3, lamp: OmniLight3D = null) -> void:
	var k := 1.0 / sqrt(_scale)
	var age := clock * k
	visible = age < LIFE
	if not visible:
		return
	var fire_at := _centre + Vector3.UP * minf(0.9 + age * 2.0, 7.0) * _scale
	# the shutter of a film camera, also in slow motion
	var shutter := 0.021 * k * clampf(Engine.time_scale * AnyFireServer.time_scale, 0.02, 1.0)
	if _light != null:
		var e := FLASH_ENERGY * flash * _scale * exp(-age / 0.055)
		_light.visible = e > 0.4
		_light.light_energy = e
		_light.global_position = _centre + Vector3.UP * _scale * 0.9
	var glare := _lamp(_light)
	var glow := _lamp(lamp)
	for m in _mats:
		m.set_shader_parameter("flash_light", glare)
		m.set_shader_parameter("lamp", glow)
		if lamp != null:
			m.set_shader_parameter("lamp_at", lamp.global_position)
		m.set_shader_parameter("age", age)
		m.set_shader_parameter("fire_at", fire_at)
		m.set_shader_parameter("shutter", shutter)
	for p in _parts:
		p.global_position = middle
	if _ball != null:
		_roll_ball(age)


## Linear colour times energy, and range.
static func _lamp(l: OmniLight3D) -> Vector4:
	if l == null or not l.visible:
		return Vector4(0.0, 0.0, 0.0, 1.0)
	var c := l.light_color.srgb_to_linear() * l.light_energy
	return Vector4(c.r, c.g, c.b, l.omni_range)


## The fireball where nothing is simulated: puffs that roll like the gas of a real one, up through
## the middle, out at the top and down around it. They are sorted here, far ones first.
func _roll_ball(age: float) -> void:
	var cam := get_viewport().get_camera_3d()
	var ahead := -cam.global_basis.z if cam != null else Vector3.FORWARD
	var r := ball_radius(age)
	var high := ball_height(age)
	var ring := r * (0.2 + 0.2 * smoothstep(0.2, 1.2, age))
	var turn := 2.4 * (1.0 - exp(-age * 0.8))
	var stem := smoothstep(0.3, 1.2, age)
	var at := PackedVector4Array()
	at.resize(ball)
	var keys := PackedFloat32Array()
	keys.resize(ball)
	for i in ball:
		var l := _lumps[i]
		var way := Vector3(cos(l.x), 0.0, sin(l.x))
		var p := way * (ring + r * 0.42 * l.z * cos(l.y - turn))
		p.y = high + r * 0.42 * l.z * sin(l.y - turn)
		if l.w > 0.0:
			p = p.lerp(way * r * 0.14 * l.z + Vector3.UP * (high - r * 0.2) * pow(l.w, 1.0 / (0.7 + age * 0.35)), stem)
		at[i] = Vector4(p.x, p.y, p.z, i)
		keys[i] = roundf(p.dot(ahead) * -256.0) * 128.0 + i
	keys.sort()
	var sorted := PackedVector4Array()
	sorted.resize(ball)
	for i in ball:
		sorted[i] = at[int(fposmod(keys[i], 128.0))]
	_ball.set_shader_parameter("lumps", sorted)
	_ball.set_shader_parameter("ball_radius", r)


## Radius and height of that ball at size 1 (m): those of the simulated one.
static func ball_radius(age: float) -> float:
	return 0.8 + 3.2 * (1.0 - exp(-age * 3.2)) + 0.35 * age


static func ball_height(age: float) -> float:
	return 0.9 + 9.5 * (1.0 - exp(-age * 0.42))


func _add_puffs(counts: Array, ramp: Texture2D, side: float) -> ShaderMaterial:
	var m := _add(_quad_mesh(counts), PUFFS, ramp, side)
	m.set_shader_parameter("picture", PICTURE)
	m.set_shader_parameter("spray_puffs", SPRAY)
	m.set_shader_parameter("tail_puffs", TAIL)
	var c := dust_color.srgb_to_linear()
	m.set_shader_parameter("dust_color", Vector3(c.r, c.g, c.b))
	return m


func _add(mesh: ArrayMesh, shader: Shader, ramp: Texture2D, side: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader
	m.set_shader_parameter("ramp", ramp)
	m.set_shader_parameter("t_max", AnyFireProfile.T_MAX)
	m.set_shader_parameter("side", side)
	m.set_shader_parameter("age", -1.0)
	var p := MeshInstance3D.new()
	p.mesh = mesh
	p.material_override = m
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	p.sorting_use_aabb_center = false
	p.custom_aabb = AABB(Vector3.ONE * -30.0, Vector3.ONE * 60.0)
	p.set_meta("side", side)
	add_child(p)
	_mats.append(m)
	_parts.append(p)
	return m


## Quads at the origin: UV is the corner, UV2 the number of the quad and its kind.
static func _quad_mesh(counts: Array) -> ArrayMesh:
	var key := "q" + str(counts)
	if _meshes.has(key):
		return _meshes[key]
	var total := 0
	for c: int in counts:
		total += c
	var at := PackedVector3Array()
	at.resize(total * 4)
	var uv := PackedVector2Array()
	uv.resize(total * 4)
	var uv2 := PackedVector2Array()
	uv2.resize(total * 4)
	var index := PackedInt32Array()
	index.resize(total * 6)
	var corners := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	var order := [0, 1, 2, 0, 2, 3]
	var n := 0
	for kind in counts.size():
		for i: int in counts[kind]:
			for c in 4:
				uv[n * 4 + c] = corners[c]
				uv2[n * 4 + c] = Vector2(i, kind)
			for c in 6:
				index[n * 6 + c] = n * 4 + order[c]
			n += 1
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = at
	a[Mesh.ARRAY_TEX_UV] = uv
	a[Mesh.ARRAY_TEX_UV2] = uv2
	a[Mesh.ARRAY_INDEX] = index
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	_meshes[key] = mesh
	return mesh


## Bits of dirt (crooked tetrahedra) and broken pieces (crooked boxes), flat shaded, about 1 across.
static func _solid_mesh(bits: int, rocks: int) -> ArrayMesh:
	var key := "s%d %d" % [bits, rocks]
	if _meshes.has(key):
		return _meshes[key]
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var at := PackedVector3Array()
	var normal := PackedVector3Array()
	var uv2 := PackedVector2Array()
	const TETRA := [Vector3(1, 1, 1), Vector3(-1, -1, 1), Vector3(-1, 1, -1), Vector3(1, -1, -1)]
	const TETRA_FACES := [[0, 1, 2], [0, 3, 1], [0, 2, 3], [1, 3, 2]]
	const BOX_FACES := [[0, 1, 3, 2], [5, 4, 6, 7], [4, 0, 2, 6], [1, 5, 7, 3], [2, 3, 7, 6], [4, 5, 1, 0]]
	for i in bits + rocks:
		var big := i >= bits
		var flat_ := Vector3(rng.randf_range(0.5, 1.3), rng.randf_range(0.25, 1.0), rng.randf_range(0.5, 1.2))
		var points: Array[Vector3] = []
		var faces: Array = []
		if big:
			for c in 8:
				var q := Vector3(1 if c & 1 else -1, 1 if c & 2 else -1, 1 if c & 4 else -1) * 0.6
				points.append((q + Vector3(rng.randf() - 0.5, rng.randf() - 0.5, rng.randf() - 0.5) * 0.55) * flat_)
			for f: Array in BOX_FACES:
				faces.append([f[0], f[1], f[2]])
				faces.append([f[0], f[2], f[3]])
		else:
			for q: Vector3 in TETRA:
				points.append((q * 0.7 + Vector3(rng.randf() - 0.5, rng.randf() - 0.5, rng.randf() - 0.5) * 0.7) * flat_)
			faces = TETRA_FACES
		for f: Array in faces:
			var a := points[f[0]]
			var b := points[f[1]]
			var c := points[f[2]]
			var n := (c - a).cross(b - a).normalized()
			if n.dot(a + b + c) < 0.0:
				n = -n
				var swap := b
				b = c
				c = swap
			for v: Vector3 in [a, b, c]:
				at.append(v)
				normal.append(n)
				uv2.append(Vector2(i, 1.0 if big else 0.0))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = at
	arrays[Mesh.ARRAY_NORMAL] = normal
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_meshes[key] = mesh
	return mesh
