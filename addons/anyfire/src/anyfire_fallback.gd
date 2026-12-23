@tool
class_name AnyFireFallback
extends MeshInstance3D
## What an AnyFire shows where there are no compute shaders (Compatibility renderer, web): a few
## quads that face the camera, drawn by anyfire_fallback.gdshader from the same profile, or a ball of
## puffs (AnyFireBlast) for a blast.
## Internal: AnyFire creates it by itself.

## Half width of the emitter that the ball of puffs was made for (that of explosion.tres).
const BALL_EMITTER := 2.1

## Light given off and where it comes from (world), as the simulation would report them.
var emission := 0.0
var centre := Vector3.ZERO

var _profile: AnyFireProfile
var _material := ShaderMaterial.new()
var _ball: AnyFireBlast
var _ball_clock := 0.0
var _ball_scale := 1.0
var _last_age := INF
var _half := Vector2.ONE         # half width and length of a flame at scale 1 (m)
var _reach := 1.0
var _spots: AnyFireBurnSpots     # laid out over a burning object


func _init() -> void:
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_material.shader = preload("res://addons/anyfire/shaders/anyfire_fallback.gdshader")
	material_override = _material


## One quad per flame. CUSTOM0 holds where it stands (axes of the node) and its luck.
func _lay_out(p: AnyFireProfile) -> void:
	_profile = p
	if _ball != null:
		_ball.queue_free()
		_ball = null
	if _is_blast():
		mesh = null
		_last_age = INF
		_ball = AnyFireBlast.new()
		for what: String in ["sparks", "dirt", "pieces", "chunks", "dust", "spray", "flash"]:
			_ball.set(what, 0)
		_ball.ball = AnyFireBlast.MAX_LUMPS
		add_child(_ball, false, Node.INTERNAL_MODE_BACK)
		_ball.set_up(p.lut())
		return
	var e := p.emitter_size
	var tall := (p.card_height if p.card_height > 0.0 else p.volume_size.y) * 0.62
	var at := PackedVector3Array([Vector3.ZERO])
	var foot := 0.3
	var head := 0.16
	var below := 0.05
	_half = Vector2(maxf(e.x * 2.6, tall * 0.24), tall)
	if p.shape == AnyFireProfile.Shape.JET:
		_half = Vector2(p.jet_length * 0.17, p.jet_length)
		foot = 0.1
		below = 0.0
	elif p.turns_with_node and p.velocity.length_squared() > 1.0:
		tall = p.volume_size.z * 0.8
		_half = Vector2(e.x * 2.6, tall)
		foot = 0.6
		head = 0.3
		below = 0.0
	elif p.turns_with_node:
		# a comet: round in front, a tail behind
		tall = p.volume_size.z * 0.7
		_half = Vector2(e.x * 2.6, tall)
		foot = 0.7
		head = e.x * 1.9 / tall
		below = head
	elif p.shape == AnyFireProfile.Shape.PORTS or p.shape == AnyFireProfile.Shape.RING:
		var ports := p.shape == AnyFireProfile.Shape.PORTS
		var n := p.ports if ports else clampi(roundi(TAU * e.x / maxf(e.y * 5.0, e.x * 0.35)), 6, 24)
		at.clear()
		for i in n:
			at.append(Vector3(cos(TAU * i / n), 0.0, sin(TAU * i / n)) * e.x)
		_half.x = TAU * e.x / n * (0.5 if ports else 1.1)
		if ports:
			_half.y = e.x * 0.5
		foot = 0.7
	elif p.shape == AnyFireProfile.Shape.BOX:
		var n := clampi(ceili(e.x / maxf(e.z * 1.3, 0.01)), 1, 9)
		at.clear()
		for i in n:
			at.append(Vector3(((i + 0.5) / n * 2.0 - 1.0) * e.x, 0.0, (fposmod(i * 0.618, 1.0) - 0.5) * e.z))
		_half.x = e.x / n * 2.6
		foot = 0.6
	elif _spots != null:
		# in metres: these flames stand on the spots that burn
		at = _spots.at
		_half = Vector2(_spots.gap * 1.15, _spots.gap * 3.4)
		foot = 0.62
		below = 0.1
	else:
		foot = clampf(e.x * 1.7 / _half.x, 0.2, 0.75)
		if e.x > 0.1:
			# a wide fire is made of several flames
			at = PackedVector3Array([Vector3(0.0, 0.0, 0.1) * e.x, Vector3(0.55, 0.0, 0.3) * e.x, Vector3(-0.5, 0.0, 0.25) * e.x, Vector3(0.05, 0.0, -0.55) * e.x])
			foot *= 0.8
	_build(at)
	_reach = 0.0
	for spot in at:
		_reach = maxf(_reach, spot.length())
	_reach += _half.length() * 1.2
	var m := _material
	m.set_shader_parameter("ramp", p.lut())
	m.set_shader_parameter("t_max", AnyFireProfile.T_MAX)
	m.set_shader_parameter("brightness", p.brightness)
	m.set_shader_parameter("hold_hue", p.hold_hue)
	m.set_shader_parameter("smoke_color", p.smoke_color)
	m.set_shader_parameter("peak", clampf(p.temperature * 1.5, 1.05, 1.6))
	m.set_shader_parameter("smoky", 1.0 if p.fuel <= 0.0 and p.temperature < 0.3 else 0.0)
	var blue := p.reaction_color.srgb_to_linear()
	m.set_shader_parameter("reaction", Vector3(blue.r, blue.g, blue.b))
	m.set_shader_parameter("gas", clampf(p.reaction_light / 20.0 - 0.1, 0.0, 1.0))
	m.set_shader_parameter("foot", foot)
	m.set_shader_parameter("head", head)
	m.set_shader_parameter("below", below)
	m.set_shader_parameter("opening", 1.0 if p.shape == AnyFireProfile.Shape.JET else 0.0)
	m.set_shader_parameter("uneven", _spots != null)
	m.set_shader_parameter("varied", 1.0 if p.shape == AnyFireProfile.Shape.BOX else 0.0)


func _build(at: PackedVector3Array) -> void:
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var spot := PackedFloat32Array()
	var idx := PackedInt32Array()
	for i in at.size():
		var luck := fposmod(i * 0.618034 + 0.13, 1.0)
		for c: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
			v.append(at[i])
			uv.append(c)
			spot.append_array([at[i].x, at[i].y, at[i].z, luck])
		for k: int in [0, 1, 2, 0, 2, 3]:
			idx.append(i * 4 + k)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_CUSTOM0] = spot
	arrays[Mesh.ARRAY_INDEX] = idx
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	mesh = am


func _is_blast() -> bool:
	if _profile.duration <= 0.0 or _profile.turns_with_node:
		return false
	return _profile.shape == AnyFireProfile.Shape.BLAST or _profile.radial_velocity > 4.0


## A blast: only its ball, its light and how long it lasts.
func _follow_blast(f: AnyFire, age: float, delta: float) -> bool:
	if age < _last_age:
		_ball_clock = 0.0
		_ball_scale = f.world_size() * maxf(_profile.emitter_size.x, 0.01) / BALL_EMITTER
		var server := AnyFireServer.get_instance(self)
		var at := f.global_position
		_ball.start(at, _ball_scale, -f.floor_offset if f.floor_enabled else INF, server.wind_at(at), server.ambient_for(self) + Vector3.ONE * 0.04)
	_last_age = age
	_ball_clock += delta
	_ball.show_at(_ball_clock, f.global_position)
	var t := _ball_clock / sqrt(_ball_scale)
	centre = f.global_position + Vector3.UP * (0.5 + 3.3 * minf(t, 2.4)) * _ball_scale
	# the light that the simulation of explosion.tres gives off
	emission = 200.0 * pow(_ball_scale, 3.0) * smoothstep(0.02, 0.35, t) * exp(-maxf(t - 0.42, 0.0) * 2.8)
	return t < AnyFireBlast.BALL_LIFE


## Follows its fire for a frame. False when there is nothing left to see.
func follow(f: AnyFire, age: float, strength: float, jet: float, past: Vector3, clock: float, delta: float, seed_: float) -> bool:
	var spots: AnyFireBurnSpots = f.burn_field.spots() if f.burn_field != null else null
	if f.burn_field != null and spots == null:
		return f.emitting
	if _profile != f.profile or spots != _spots:
		_spots = spots
		_lay_out(f.profile)
	if _ball != null:
		return _follow_blast(f, age, delta)
	var p := _profile
	var s := f.world_size()
	var m := _material
	var turn := f.global_basis.orthonormalized()
	var half := _half * s
	var axis := (Vector3.UP + past * 0.22 / sqrt(s)).normalized()
	var pace := 1.5 / sqrt(maxf(half.y, 0.001))
	var pos := f.global_position
	var e := p.emitter_size
	if p.shape == AnyFireProfile.Shape.JET:
		axis = -turn.z
		half = Vector2(jet * 0.17, jet)
		pace = p.velocity.length() / maxf(p.jet_length, 0.1) * 0.6
		emission = jet * jet * 0.02 * strength
	elif p.turns_with_node:
		axis = (turn * p.velocity).normalized() if p.velocity.length_squared() > 1.0 else turn.z
		pace = maxf(p.velocity.length() * 0.35, 4.0) / half.y
		emission = pow(e.x * s, 2.0) * half.y * 1.4 * strength
	elif spots != null:
		half = _half
		pace = 1.5 / sqrt(half.y)
		m.set_shader_parameter("power", spots.flame)
		emission = 1.2 * pow(spots.gap * 0.5, 2.0) * half.y * spots.burning * spots.at.size() * strength
	else:
		half.y *= lerpf(0.55, 1.0, clampf(strength, 0.0, 1.0)) * clampf(0.75 + strength * 0.25, 1.0, 1.4)
		var wide := maxf(e.x, 0.001) * maxf(e.z if p.shape == AnyFireProfile.Shape.BOX else e.x, 0.001)
		emission = 1.5 * wide * half.y * s * s * strength
		if p.shape == AnyFireProfile.Shape.PORTS:
			emission *= 0.02
	# the flicker of a real one, in two rhythms
	emission *= 0.88 + 0.09 * sin(clock * 11.0 + seed_ * 40.0) + 0.05 * sin(clock * 27.0 + seed_ * 90.0)
	centre = pos + axis * half.y * (0.25 if p.duration <= 0.0 else 0.0)
	global_transform = Transform3D(turn.scaled(Vector3.ONE * s), pos)
	if spots != null:
		global_transform = f.burn_field.spots_frame()
		centre = f.burn_field.spark_frame().origin + Vector3.UP * half.y * 0.3
	custom_aabb = AABB(Vector3.ONE * -_reach * 1.5, Vector3.ONE * _reach * 3.0)
	m.set_shader_parameter("size", half)
	m.set_shader_parameter("axis", axis)
	m.set_shader_parameter("pace", pace)
	m.set_shader_parameter("clock", clock + seed_ * 100.0)
	m.set_shader_parameter("strength", strength)
	m.set_shader_parameter("ambient", AnyFireServer.get_instance(self).ambient_for(self) + Vector3.ONE * 0.04)
	visible = strength > 0.01 and f.is_visible_in_tree()
	return f.emitting or strength > 0.0
