@tool
@icon("res://addons/anyfire/icons/burnable.svg")
class_name AnyFireBurnable
extends Node3D
## Makes any object catch fire: put this node inside it (or point `target` at it). No special
## mesh, texture or collision needed.
##
##     $Crate/AnyFireBurnable.ignite(hit_position)
##
## The surface of the meshes is sampled into a small 3D grid (the burn field) when the scene
## loads. Fire spreads over that grid, mostly upwards, and jumps wherever the simulated flames
## lick another part; what burns turns to char and, if you want, disappears (leaves, straw).
## The flames are an AnyFire of its own, created on the first ignition: an object that never
## burns costs nothing per frame.
##
## Other fires light it too, with no code: a torch held against it, a flamethrower, the burning
## crate next to it. What counts is where their simulated gas touches it (AnyFire.ignites sets how
## quickly, flame_contact how easily this object catches).
##
## StandardMaterial3D and ORMMaterial3D are swapped for a copy that knows how to burn.

## The first flame.
signal ignited
## Share of the object already consumed, 0..1 (a few times per second while it burns).
signal burn_progress(consumed: float, burning: float)
## No flame left. `consumed` tells whether it burnt down or was put out.
signal burnt_out(consumed: float)

const MAX_REQUESTS := 8
const HEAD_VEC4S := 15

## Object to burn. Empty: the parent. (Call build() after changing it in the middle of a game.)
@export var target: Node3D
## Flames of this object. The box is fitted to it; the rest of the profile applies.
@export var profile: AnyFireProfile
## Mesh nodes that do not burn (names, or part of them): stone, iron...
@export var fireproof: PackedStringArray = []
## Mesh nodes that disappear as they burn: leaves, straw, cloth...
@export var vanishing: PackedStringArray = []
## Cells along the longest side of the object.
@export_range(12, 96, 4) var field_detail := 48
## How fast the fire travels over the surface (m/s).
@export_range(0.005, 5.0, 0.005) var spread_speed := 0.18
## Extra speed when it climbs.
@export_range(0.0, 10.0, 0.1) var climb := 3.0
## Seconds a spot takes to be consumed.
@export_range(1.0, 600.0, 0.5) var burn_time := 25.0
## How easily the flames light what they touch.
@export_range(0.0, 10.0, 0.01) var flame_contact := 0.9
## Other fires can light it.
@export var catches_fire := true
## Seconds the embers glow after the flames.
@export_range(0.5, 120.0, 0.5) var ember_time := 14.0
## Room for the flames around the object, as a multiple of its size (width, height).
@export var flame_room := Vector2(1.7, 2.3)
## Cells along the longest side of its flames at High quality. 0: chosen from the size of the object.
@export_range(0, 256, 8) var flame_detail := 0
## Scale of the flames relative to the object.
@export_range(0.05, 5.0, 0.01) var flame_scale := 1.0
## Height of the ground relative to this node; the flames do not go below it.
@export var ground_offset := 0.0
## Already on fire when the scene starts.
@export var burning_at_start := false
## Played while it burns, louder with the flames.
@export var loop_sound: AudioStream = preload("res://addons/anyfire/sounds/bigfire_loop.wav")
## Volume of loop_sound at full fire (dB).
@export_range(-60.0, 24.0, 0.1) var sound_db := 0.0
## Size of the char cells (m).
@export_range(0.005, 1.0, 0.005) var char_size := 0.07

## 0..1, read back from the GPU.
var consumed := 0.0
var burning := 0.0
## The AnyFire that draws the flames (null until the first ignition).
var fire: AnyFire

var _server: AnyFireServer
var _meshes: Array[MeshInstance3D] = []
var _materials: Array[ShaderMaterial] = []
var _last := Transform3D.IDENTITY  # of the target: see _place()
var _box := AABB()                 # target space
var _cells := Vector3i.ZERO
var _cell := 0.1                   # target space
var _surface := PackedByteArray()
var _built := false
var _early := 0.0                  # ignite_all() before the node was in the tree
var _active := false
var _lit := false
var _requests: Array = []
var _field_tex := Texture3DRD.new()
var _gpu := {}
var _tick := 0
var _pending := false
var _epoch := 0
var _centre := Vector3(0.5, 0.5, 0.5)
var _calm := 0.0
var _seed := randf()
var _bound: Array = [null, null, null]      # volumes read by the pass: own, contact A, contact B
var _contacts: Array[AnyFire] = []
var _look := 0
var _spots: AnyFireBurnSpots                # stands in for the field without compute shaders


func _enter_tree() -> void:
	_server = AnyFireServer.get_instance(self)
	AnyFireServer.join(self)
	if not Engine.is_editor_hint():
		_start.call_deferred()


func _exit_tree() -> void:
	AnyFireServer.leave(self)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_epoch += 1
		for m in _materials:
			m.set_shader_parameter("burnable", false)      # the object may outlive this node
		if is_instance_valid(_server) and _server.gpu != null and _server.gpu.ok and not _gpu.is_empty():
			RenderingServer.call_on_render_thread(_server.gpu.free_guest.bind(_gpu))
			_gpu = {}


# ---- what games use --------------------------------------------------------------------------

## Sets fire to the surface within `radius` metres of a point (world space). A point in the
## air lights the nearest surface instead.
func ignite(point: Vector3, radius := 0.25) -> void:
	if _ensure_built():
		_request(nearest_surface(point), radius, 2.2)


## Lights everything at once (`strength` below 1 leaves random gaps that catch later).
func ignite_all(strength := 1.0) -> void:
	if not is_inside_tree():
		_early = strength         # _start() lights it
	elif _ensure_built():
		_request(_place() * _box.get_center(), _world_size().length(), 2.2 * strength)


## Puts it out within `radius` metres: water, a stomp, a blast.
func extinguish(point: Vector3, radius := 1.0) -> void:
	if _active:
		_request(point, radius, -1.6)


## Back to new.
func reset() -> void:
	_rest()
	if fire != null:
		fire.extinguish()
	if _spots != null:
		_spots.clear()
	if not _gpu.is_empty():
		RenderingServer.call_on_render_thread(_server.gpu.clear.bind(_gpu.field))
	if burning_at_start:
		ignite_all(0.6)


func is_burning() -> bool:
	return burning > 0.0


## Closest bit of burnable surface to a point (world space).
func nearest_surface(point: Vector3) -> Vector3:
	if not _ensure_built():
		return point
	var at := _surface_near(point)
	return at if at.is_finite() else point


## The same for a built object, looking no farther than `within` metres (Vector3.INF: nothing there).
func _surface_near(point: Vector3, within := INF) -> Vector3:
	var place := _place()
	var g := (place.affine_inverse() * point - _box.position) / _cell
	var c := Vector3i(g.floor()).clamp(Vector3i.ZERO, _cells - Vector3i.ONE)
	var best := Vector3i(-1, 0, 0)
	var best_d := INF
	var far := maxi(_cells.x, maxi(_cells.y, _cells.z))
	# growing shells around the cell; one more after the first hit, for the corners
	var stop := far if within == INF else ceili(minf(within / (_cell * absf(place.basis.get_scale().x)) + 1.0, far))
	for r in far:
		if r > stop:
			break
		var lo := (c - Vector3i.ONE * r).max(Vector3i.ZERO)
		var hi := (c + Vector3i.ONE * r).min(_cells - Vector3i.ONE)
		for z in range(lo.z, hi.z + 1):
			for y in range(lo.y, hi.y + 1):
				var edge := absi(z - c.z) == r or absi(y - c.y) == r
				for x in (range(lo.x, hi.x + 1) if edge else [c.x - r, c.x + r]):
					if x < 0 or x >= _cells.x or _surface[x + (y + z * _cells.y) * _cells.x] < 2:
						continue
					var d := (Vector3(x, y, z) + Vector3.ONE * 0.5).distance_squared_to(g)
					if d < best_d:
						best_d = d
						best = Vector3i(x, y, z)
						stop = mini(stop, r + 1)
	if best.x < 0:
		return Vector3.INF
	return place * (_box.position + (Vector3(best) + Vector3.ONE * 0.5) * _cell)


## Closest point of the object's box to `point`; handy to aim ignite().
func nearest_point(point: Vector3) -> Vector3:
	if not _ensure_built():
		return point
	var place := _place()
	return place * (place.affine_inverse() * point).clamp(_box.position, _box.end)


func _request(point: Vector3, radius: float, power: float) -> void:
	if _requests.size() < MAX_REQUESTS * 4:
		_requests.append([point, radius, power, Vector3.ZERO])
	if power > 0.0:
		_wake()


# ---- the grid --------------------------------------------------------------------------------

## Samples the meshes. It runs by itself; call it again after adding, removing or changing some of
## them, and the object is back to new.
func build() -> void:
	if target == null:
		target = get_parent() as Node3D
	if target == null or not is_inside_tree():
		return
	if _built:
		_forget()
	_built = true
	_meshes.clear()
	_collect(target)
	if _meshes.is_empty():
		push_warning("AnyFireBurnable %s: no mesh to burn under %s." % [name, target.name])
		return
	var first := true
	for m in _meshes:
		var b := _in_target(m) * m.mesh.get_aabb()
		_box = b if first else _box.merge(b)
		first = false
	_cell = maxf(_box.get_longest_axis_size(), 0.001) / field_detail
	_box = _box.grow(_cell * 1.5)
	_cells = Vector3i((_box.size / _cell).ceil()).max(Vector3i(4, 4, 4))
	_box.size = Vector3(_cells) * _cell
	var acc := PackedFloat32Array()
	acc.resize(_cells.x * _cells.y * _cells.z)
	for m in _meshes:
		if not _named(m, fireproof):
			_sample(m, _in_target(m), acc)
	_surface.resize(acc.size())
	for i in acc.size():
		_surface[i] = clampi(int(acc[i] * 255.0), 1 if acc[i] > 0.0 else 0, 255)
	if _surface.count(0) + _surface.count(1) == _surface.size():
		push_warning("AnyFireBurnable %s: nothing can burn under %s. Is every mesh fireproof?" % [name, target.name])
		_surface.clear()
		return
	_swap_materials()
	# the colour ramp takes a few milliseconds to build: better now than on the first flame
	_flames().lut()
	if burning_at_start:
		ignite_all(0.6)


func _start() -> void:
	if _ensure_built() and _early > 0.0:
		ignite_all(_early)
		_early = 0.0


## True when there is something to burn. (A game may light it from a _ready(), before _start().)
func _ensure_built() -> bool:
	if not _built:
		build()
	return not _surface.is_empty() and is_instance_valid(target) and target.is_inside_tree()


func _rest() -> void:
	_epoch += 1
	_pending = false
	_requests.clear()
	consumed = 0.0
	burning = 0.0
	_active = false
	_lit = false


## Drops the grid, the flames that were made for it and what the GPU knows about them.
func _forget() -> void:
	_rest()
	_surface.clear()
	_contacts.clear()
	_spots = null
	if fire != null:
		fire.burn_field = null
		fire.queue_free()
		fire = null
	for m in _materials:
		m.set_shader_parameter("burnable", false)
	_materials.clear()
	if not _gpu.is_empty():
		RenderingServer.call_on_render_thread(_server.gpu.free_guest.bind(_gpu))
		_gpu = {}


## Where the object is. Scaled to zero (it pops up, or shrinks away) it has no inverse: the last size
## it had stands in, or its own if it was never seen with one.
func _place() -> Transform3D:
	if is_instance_valid(target) and target.is_inside_tree():
		var now := target.global_transform
		_last = now if now.basis.determinant() != 0.0 else Transform3D(_last.basis, now.origin)
	return _last


## Middle of its underside, where the box of the flames stands.
func _foot() -> Vector3:
	return _place() * Vector3(_box.get_center().x, _box.position.y, _box.get_center().z)


## Where a node of the object is, in target space. Not through the global transforms: an object that
## pops up from scale zero could not be measured.
func _in_target(n: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var at: Node = n
	while at != target:
		if not at is Node3D or (at as Node3D).top_level:
			return _place().affine_inverse() * n.global_transform
		xf = (at as Node3D).transform * xf
		at = at.get_parent()
	return xf


func _collect(n: Node) -> void:
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null and not n is AnyFireBurnable:
		_meshes.append(n)
	for c in n.get_children():
		if not c is AnyFire:
			_collect(c)


static func _named(n: Node, names: PackedStringArray) -> bool:
	for s in names:
		if String(n.name).containsn(s):
			return true
	return false


## Walks every triangle in steps smaller than a cell and adds its area to the cells it crosses.
func _sample(m: MeshInstance3D, xf: Transform3D, acc: PackedFloat32Array) -> void:
	var inv := 1.0 / _cell
	var o := _box.position
	var nx := _cells.x
	var nxy := _cells.x * _cells.y
	var unit := inv * inv
	for s in m.mesh.get_surface_count():
		var arrays := m.mesh.surface_get_arrays(s)
		var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var idx := PackedInt32Array()
		if arrays[Mesh.ARRAY_INDEX] != null:
			idx = arrays[Mesh.ARRAY_INDEX]
		var g := PackedVector3Array()
		g.resize(v.size())
		for i in v.size():
			g[i] = (xf * v[i] - o) * inv
		var count := idx.size() if not idx.is_empty() else v.size()
		for t in range(0, count - 2, 3):
			var a := g[idx[t]] if not idx.is_empty() else g[t]
			var b := (g[idx[t + 1]] if not idx.is_empty() else g[t + 1]) - a
			var c := (g[idx[t + 2]] if not idx.is_empty() else g[t + 2]) - a
			var steps := clampi(ceili(maxf(b.length(), maxf(c.length(), (b - c).length())) * 1.4), 1, 64)
			var area := b.cross(c).length() * 0.5 / (steps * steps)
			for i in steps:
				for j in steps:
					var u := (i + 0.5) / steps
					var w := (j + 0.5) / steps
					if u + w > 1.0:
						u = 1.0 - u
						w = 1.0 - w
					var p := a + b * u + c * w
					var k := int(p.x) + int(p.y) * nx + int(p.z) * nxy
					if k >= 0 and k < acc.size():
						acc[k] += area
	# (areas are already in cells²: `unit` cancels out)
	@warning_ignore("unused_variable")
	var _u := unit


func _swap_materials() -> void:
	var to_field := Transform3D(Basis.from_scale(_box.size), _box.position).affine_inverse()
	for m in _meshes:
		if _named(m, fireproof):
			continue
		var place := Projection(to_field * _in_target(m))
		var swapped := false
		for s in m.mesh.get_surface_count():
			var mat := burnable_material(m.get_active_material(s))
			if mat == null:
				continue
			swapped = true
			mat.set_shader_parameter("mesh_to_field", place)
			mat.set_shader_parameter("variation", _seed)
			mat.set_shader_parameter("vanish", 1.0 if _named(m, vanishing) else 0.0)
			mat.set_shader_parameter("char_size", char_size)
			m.set_surface_override_material(s, mat)
			_materials.append(mat)
		if swapped:
			m.material_override = null


## A burning copy of a StandardMaterial3D / ORMMaterial3D. A ShaderMaterial is kept when it
## already has the `burn_field` uniform (include it in your own shaders); others are left alone.
static func burnable_material(src: Material) -> ShaderMaterial:
	if src is ShaderMaterial:
		var sm := src as ShaderMaterial
		if sm.shader != null:
			for u: Dictionary in sm.shader.get_shader_uniform_list():
				if u.name == "burn_field":
					return sm.duplicate()
		return null
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://addons/anyfire/shaders/anyfire_burnable.gdshader")
	var b := src as BaseMaterial3D
	if b == null:
		return mat
	if b.cull_mode == BaseMaterial3D.CULL_DISABLED:
		mat.shader = preload("res://addons/anyfire/shaders/anyfire_burnable_double.gdshader")
	mat.set_shader_parameter("albedo", b.albedo_color)
	mat.set_shader_parameter("albedo_tex", b.albedo_texture)
	mat.set_shader_parameter("uv_scale", b.uv1_scale)
	mat.set_shader_parameter("uv_offset", b.uv1_offset)
	mat.set_shader_parameter("vertex_color", b.vertex_color_use_as_albedo)
	if b.normal_enabled and b.normal_texture != null:
		mat.set_shader_parameter("use_normal", true)
		mat.set_shader_parameter("normal_tex", b.normal_texture)
		mat.set_shader_parameter("normal_scale", b.normal_scale)
	const CH: Array[Vector4] = [Vector4(1, 0, 0, 0), Vector4(0, 1, 0, 0), Vector4(0, 0, 1, 0), Vector4(0, 0, 0, 1), Vector4(0.333, 0.333, 0.333, 0)]
	if b is ORMMaterial3D:
		mat.set_shader_parameter("rough_tex", b.orm_texture)
		mat.set_shader_parameter("metal_tex", b.orm_texture)
		mat.set_shader_parameter("roughness", 1.0)
		mat.set_shader_parameter("metallic", 1.0 if b.orm_texture != null else 0.0)
	else:
		mat.set_shader_parameter("roughness", b.roughness)
		mat.set_shader_parameter("metallic", b.metallic)
		if b.roughness_texture != null:
			mat.set_shader_parameter("rough_tex", b.roughness_texture)
			mat.set_shader_parameter("rough_channel", CH[b.roughness_texture_channel])
		if b.metallic_texture != null:
			mat.set_shader_parameter("metal_tex", b.metallic_texture)
			mat.set_shader_parameter("metal_channel", CH[b.metallic_texture_channel])
	if b.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
		mat.set_shader_parameter("scissor", b.alpha_scissor_threshold if b.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR else 0.4)
	if b.backlight_enabled:
		mat.set_shader_parameter("backlight", b.backlight)
	return mat


# ---- for AnyFire -----------------------------------------------------------------------------

func field_rid() -> RID:
	return _gpu.get("field", RID())


## World → uvw of the burn field.
func world_to_field() -> Transform3D:
	var place := _place()
	return Transform3D(place.basis.orthonormalized().scaled_local(place.basis.get_scale().abs() * _box.size), place * _box.position).affine_inverse()


func spark_strength() -> float:
	return clampf(burning * 3.0, 0.0, 1.0) if _active else 0.0


func spark_frame() -> Transform3D:
	var place := _place()
	return Transform3D(place.basis.orthonormalized(), place * (_box.position + _box.size * _centre))


func spark_extents() -> Vector3:
	return _world_size() * 0.3


## Of the spots in flames, the one closest to a point (world space). The simulated field does
## without it: there the gas of the flames is what touches other objects.
func nearest_flame(point: Vector3) -> Vector3:
	if _spots == null:
		return spark_frame().origin
	var place := spots_frame()
	var from := place.affine_inverse() * point
	var best := Vector3.INF
	for i in _spots.at.size():
		if _spots.flame[i] > 0.3 and _spots.at[i].distance_squared_to(from) < best.distance_squared_to(from):
			best = _spots.at[i]
	return place * best if best.is_finite() else spark_frame().origin


## The flames without compute shaders, and the frame their positions are in.
func spots() -> AnyFireBurnSpots:
	return _spots


func spots_frame() -> Transform3D:
	var place := _place()
	return Transform3D(place.basis.orthonormalized(), place * _box.position)


func _world_size() -> Vector3:
	return _box.size * _place().basis.get_scale().abs()


# ---- simulation ------------------------------------------------------------------------------

func _wake() -> void:
	_calm = 0.0
	_wake_field()
	if fire == null:
		_make_fire()
	if not fire.emitting:
		fire.play()


## Starts the burn field alone: something hot is touching it, but it may never catch.
func _wake_field() -> void:
	if _active:
		return
	_active = true
	_calm = 0.0
	if _spots != null or not _gpu.is_empty():
		return
	if _server.fallback:
		_spots = AnyFireBurnSpots.new(_surface, _cells, _world_size())
	else:
		RenderingServer.call_on_render_thread(_create_gpu)
	for m in _materials:
		m.set_shader_parameter("burn_field", _spots.texture if _spots != null else _field_tex)
		m.set_shader_parameter("field_size", _world_size())
		m.set_shader_parameter("burnable", true)


## Box of the object in world space.
func world_aabb() -> AABB:
	return _place() * _box


## The (up to two) hottest fires whose gas reaches the object. A few times per second.
func _find_contacts() -> void:
	_contacts.clear()
	if _surface.is_empty() or not catches_fire or consumed > 0.97 or not is_visible_in_tree():
		return
	var box := world_aabb()
	for f in _server.fires():
		if f == fire or f.ignites <= 0.0 or not f.is_hot():
			continue
		var gas := f.volume_aabb()
		if gas.size == Vector3.ZERO:
			_touch_card(f, box)
		elif gas.intersects(box):
			_contacts.append(f)
	if _contacts.size() > 2:
		_contacts.sort_custom(func(a: AnyFire, b: AnyFire) -> bool: return a.emission() * a.ignites > b.emission() * b.ignites)
		_contacts.resize(2)
	if not _contacts.is_empty():
		_wake_field()


## 2D fires have no gas in space: the flame is taken as a line from the emitter to its tip, with
## the heat around it. (Measured against the 3D fires: same reach, same time to catch.)
func _touch_card(f: AnyFire, box: AABB) -> void:
	if f.representation() == "asleep" and not _server.fallback:
		return
	var jet := f.profile.shape == AnyFireProfile.Shape.JET
	var from := f.heat_end()
	var to := f.heat_centre()
	var radius := f.heat_radius() * 0.45
	if not jet:
		var rise := to - f.root_of_flame()
		from = f.nearest_flame(box.get_center())
		to = _stopped(from, from + rise * (1.5 if _server.fallback else 1.0))
		# (a wide fire gives off more, but what is next to it feels the same flame)
		radius = minf(f.heat_radius() * 0.7, rise.length() * 0.9)
	radius += 1.4 * _cell * absf(_place().basis.get_scale().x)
	box = box.grow(radius)
	for i in 6:
		var p := from.lerp(to, i / 5.0)
		if not box.has_point(p):
			continue
		var at := _surface_near(p, radius)
		if at.is_finite() and at.distance_to(p) < radius:
			_wake_field()
			var power := 0.8 * f.ignites * flame_contact * _look / 60.0
			if f.burn_field != null:
				power *= lerpf(0.4, 1.0, f.burn_field.spark_strength())
			# a jet burns where it hits
			_requests.append([at, radius * 0.7, power, Vector3.ZERO] if jet else [from, radius, power, to - from])
			return


## Where a flame that goes from one point to another ends: it runs along the object, or stops
## where it hits it, but does not come out on the other side.
func _stopped(from: Vector3, to: Vector3) -> Vector3:
	var back := _place().affine_inverse()
	var a := (back * from - _box.position) / _cell
	var b := (back * to - _box.position) / _cell
	var n := maxi(ceili(minf(a.distance_to(b), 160.0)), 1)
	var last := -1
	for i in n + 1:
		var c := Vector3i(a.lerp(b, i / float(n)).floor())
		if c == c.clamp(Vector3i.ZERO, _cells - Vector3i.ONE) and _surface[c.x + (c.y + c.z * _cells.y) * _cells.x] >= 2:
			last = i
		elif last >= 0:
			return from.lerp(to, last / float(n))
	return to


func _flames() -> AnyFireProfile:
	return profile if profile != null else load("res://addons/anyfire/profiles/burning_object.tres")


func _make_fire() -> void:
	var size := _world_size().max(Vector3.ONE * 0.05)
	var p := _flames().variant()
	# flames in proportion to the object; the profile describes one about 1.5 m across
	var s := clampf(maxf(size.x, maxf(size.y * 0.7, size.z)) / 1.5, 0.1, 12.0) * flame_scale
	p.volume_size = Vector3(size.x * flame_room.x + 0.5 * s, size.y * flame_room.y, size.z * flame_room.x + 0.5 * s) / s
	p.volume_anchor = Vector3(0.5, 0.02, 0.5)
	p.shape = AnyFireProfile.Shape.NONE
	p.duration = 0.0
	p.detail = flame_detail if flame_detail > 0 else int(clampf(76.0 + 34.0 * s, 72.0, 144.0) / 8.0) * 8
	fire = AnyFire.new()
	fire.name = "Flames"
	fire.profile = p
	fire.mode = AnyFire.Mode.VOLUME
	fire.burn_field = self
	fire.loop_sound = loop_sound
	fire.sound_db = sound_db
	# a small object burns with a thinner voice
	fire.sound_pitch = clampf(pow(1.6 / s, 0.12), 0.9, 1.15)
	fire.size = s
	fire.floor_enabled = true
	fire.top_level = true
	add_child(fire, false, Node.INTERNAL_MODE_BACK)
	var base := _foot()
	fire.global_position = base
	fire.floor_offset = global_position.y + ground_offset - base.y


## Called by AnyFireServer every frame, before the fires.
func advance(steps: int, dt: float, time: float) -> void:
	if not is_instance_valid(target):
		if not _surface.is_empty():
			_forget()       # the object was freed, and this node lives somewhere else
		return
	if not target.is_inside_tree() or target.global_basis.determinant() == 0.0:
		if fire != null and fire.emitting:
			fire.stop()     # out of the scene, or scaled to nothing: it goes on when it is back
		return
	if steps == 0:
		return
	# counted in steps, not in frames: a 2D torch lights a crate as quickly at 30 fps as at 144
	_look -= steps
	if _look <= 0:
		_look = 8 + int(_seed * 4.0)
		_find_contacts()
	if not _active or (_gpu.is_empty() and _spots == null):
		return
	for m in _materials:
		m.set_shader_parameter("clock", time)
	if fire != null and fire.is_inside_tree():
		fire.global_position = _foot()
	_tick += steps
	# half the rate of the gas is plenty
	if _tick < 2:
		return
	var span := dt * _tick
	_tick = 0
	var xf := world_to_field()
	var world := absf(_last.basis.get_scale().x)
	var up := _last.basis.orthonormalized().transposed() * Vector3.UP
	if _spots != null:
		for r: Array in _requests:
			_spots.touch(xf * (r[0] as Vector3) * _world_size(), r[1], r[2], xf.basis * (r[3] as Vector3) * _world_size())
		_requests.clear()
		if _spots.step(span, up, spread_speed, climb, burn_time, ember_time):
			burning = _spots.burning
			consumed = _spots.consumed
			_centre = _spots.centre
			_report()
		_settle(span)
		return
	# own flames, then the two fires that touch it: field uvw → world → uvw of the fire's box
	var gases: Array = [fire] + _contacts
	var vols: Array = [null, null, null]
	var rows: Array[Transform3D] = [Transform3D.IDENTITY, Transform3D.IDENTITY, Transform3D.IDENTITY]
	var gain: Array[float] = [0.0, 0.0, 0.0]
	for i in gases.size():
		var f: AnyFire = gases[i] if is_instance_valid(gases[i]) else null
		if f == null or f._volume == null or not f._volume.ready or not f._box_ready:
			continue
		vols[i] = f._volume
		rows[i] = Transform3D(f._box_frame.basis.scaled_local(f._box_size), f._box_frame.origin).affine_inverse() * xf.affine_inverse()
		gain[i] = 1.0 if i == 0 else f.ignites * flame_contact * 1.6
	var data := PackedFloat32Array([
		_cells.x, _cells.y, _cells.z, _cell * world,
		span, time, _seed, float(mini(_requests.size(), MAX_REQUESTS)),
		up.x, up.y, up.z, climb,
		spread_speed, burn_time, flame_contact, 1.0 / ember_time,
	])
	for i in 3:
		var t := rows[i]
		data.append_array([t.basis.x.x, t.basis.y.x, t.basis.z.x, t.origin.x,
			t.basis.x.y, t.basis.y.y, t.basis.z.y, t.origin.y,
			t.basis.x.z, t.basis.y.z, t.basis.z.z, t.origin.z])
		if i == 0:
			data.append_array([gain[0], gain[1], gain[2], 0.0])
	for i in mini(_requests.size(), MAX_REQUESTS):
		var r: Array = _requests.pop_front()
		var at: Vector3 = xf * (r[0] as Vector3)
		var way: Vector3 = xf.basis * (r[3] as Vector3)
		data.append_array([at.x, at.y, at.z, r[1], r[2], way.x, way.y, way.z])
	data.resize((HEAD_VEC4S + MAX_REQUESTS * 2) * 4)
	RenderingServer.call_on_render_thread(_step.bind(data.to_byte_array(), vols, _epoch))
	_settle(span)


## Follows what the field reported: lights the flames, puts them out, goes back to sleep.
func _settle(span: float) -> void:
	if burning > 0.0:
		_calm = 0.0
		if fire == null or not fire.emitting:
			_wake()       # it caught from another fire
	elif not _contacts.is_empty():
		_calm = minf(_calm, 2.0)
	else:
		_calm += span
		# flames gone, embers cold: back to zero cost
		if _calm > 3.0 and fire != null and fire.emitting:
			fire.stop()
			if _lit:
				_lit = false
				burnt_out.emit(consumed)
		if _calm > 3.0 + ember_time * 3.0:
			_active = false


func _create_gpu() -> void:
	var gpu := _server.gpu
	var f := RDTextureFormat.new()
	f.texture_type = RenderingDevice.TEXTURE_TYPE_3D
	f.width = _cells.x
	f.height = _cells.y
	f.depth = _cells.z
	f.format = RenderingDevice.DATA_FORMAT_R8_UNORM
	f.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
	_gpu = {
		"surface": gpu.rd.texture_create(f, RDTextureView.new(), [_surface]),
		"field": gpu.texture(_cells, AnyFireGpu.RGBA16F, "anyfire_burn"),
		"next": gpu.texture(_cells, AnyFireGpu.RGBA16F, "anyfire_burn_next"),
		"none": gpu.texture(Vector3i(4, 4, 4), AnyFireGpu.RGBA16F, "anyfire_no_gas"),
		"params": gpu.uniform_buffer((HEAD_VEC4S + MAX_REQUESTS * 2) * 4),
		"stats": gpu.storage_buffer(8),
	}
	gpu.guests.append(_gpu)
	_gpu["pass_stats"] = gpu.make_pass("burn_stats", [gpu.tex(_gpu.field), AnyFireGpu.ssbo(_gpu.stats)], Vector3i(1, 1, 1))
	_field_tex.texture_rd_rid = _gpu.field
	_gpu["wrapper"] = _field_tex


func _step(params: PackedByteArray, vols: Array, epoch: int) -> void:
	if _gpu.is_empty():
		return
	var gpu := _server.gpu
	var rd := gpu.rd
	rd.capture_timestamp("anyfire:burn")
	# a volume that went back to the pool may have been freed since: read it only while it lives
	for i in 3:
		if vols[i] != null and not (vols[i] as AnyFireVolume).ready:
			vols[i] = null
	if not _gpu.has("pass") or _bound != vols:
		_bound = vols
		gpu.free_pass(_gpu.get("pass"))
		var gas: Array = vols.map(func(v: AnyFireVolume) -> RDUniform: return gpu.tex(v._gas if v != null else _gpu.none))
		_gpu["pass"] = gpu.make_pass("burn_step", [AnyFireGpu.ubo(_gpu.params), gpu.tex(_gpu.field), gpu.tex(_gpu.surface), gas[0],
			gpu.tex_repeat(gpu.noise), gas[1], gas[2], AnyFireGpu.image(_gpu.next)], AnyFireGpu.groups(_cells))
	rd.buffer_update(_gpu.params, 0, params.size(), params)
	gpu.run(_gpu["pass"])
	rd.texture_copy(_gpu.next, _gpu.field, Vector3.ZERO, Vector3.ZERO, Vector3(_cells), 0, 0, 0, 0)
	if not _pending:
		_pending = true
		gpu.run(_gpu.pass_stats)
		rd.buffer_get_data_async(_gpu.stats, _on_stats.bind(epoch))
	rd.capture_timestamp("anyfire:burn_end")


func _on_stats(bytes: PackedByteArray, epoch: int) -> void:
	_pending = false
	if epoch != _epoch:
		return
	var f := bytes.to_float32_array()
	var total := maxf(f[0], 1e-6)
	burning = f[1] / total
	if burning < 0.0002:
		burning = 0.0
	consumed = f[2] / total
	if f[1] > 1e-5:
		_centre = Vector3(f[4], f[5], f[6]) / f[1]
	_report.call_deferred()


func _report() -> void:
	if burning > 0.0 and not _lit:
		_lit = true
		ignited.emit()
	if _lit:
		burn_progress.emit(consumed, burning)
