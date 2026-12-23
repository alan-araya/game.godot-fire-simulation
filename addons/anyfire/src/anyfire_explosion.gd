@icon("res://addons/anyfire/icons/fire.svg")
class_name AnyFireExplosion
extends Node3D
## An explosion ready to drop in a game: simulated fireball and smoke, flash, sparks, dirt, burning
## pieces, dust, shock wave, sound, burn mark, push on RigidBody3D and fire on the AnyFireBurnable
## around it.
##
##     var e := preload("res://addons/anyfire/prefabs/explosion.tscn").instantiate()
##     get_tree().current_scene.add_child(e)
##     e.global_position = where
##
## It goes off when it enters the tree (autoplay) and frees itself when nothing of it is left.
## Anything hit with a method `on_blast(from: Vector3, power: float)` gets a call too.

## The blast has just gone off.
signal exploded
## The fire is over: no flame, no smoke, and nothing burning on the ground. (The burn mark may
## still be there.)
signal finished

## Explodes as soon as it enters the scene.
@export var autoplay := true
## Frees the node when flame, smoke, sound and burn mark are gone.
@export var free_when_finished := true
## Reach of the push and of the damage (m).
@export_range(0.1, 100.0, 0.1) var blast_radius := 6.0
## Push on rigid bodies at the centre (N·s per kg).
@export_range(0.0, 200.0, 0.1) var impulse := 14.0
## Physics layers it pushes, and where it looks for the ground.
@export_flags_3d_physics var blast_mask := 0xFFFFFFFF
## Lights the AnyFireBurnable objects it reaches.
@export var ignites := true
## Leaves a burn mark on the ground when it goes off near it.
@export var scorch := true
## Seconds the burn mark stays.
@export_range(0.0, 600.0, 0.5) var scorch_life := 25.0
## Small fires left burning on the ground around it (only when it goes off near it).
@export_range(0, 16) var ground_fires := 5
## Seconds the last of them burns.
@export_range(0.5, 120.0, 0.5) var ground_fire_life := 6.0
## Overall scale of the effect.
@export_range(0.05, 10.0, 0.01) var size := 1.0

@export_group("Particles")
## How much is thrown around. It multiplies the numbers below; 0 leaves only the fire, the smoke and
## the flash.
@export_range(0.0, 3.0, 0.05) var particles := 1.0
## Sparks: a halo of fine ones and some heavy ones that fly in arcs and bounce.
@export_range(0, 4000) var sparks := 900
## Bits of dirt.
@export_range(0, 2000) var dirt := 520
## Broken pieces that tumble, bounce and lie on the ground for a while.
@export_range(0, 200) var pieces := 26
## Burning pieces, each with its tail of flame and smoke.
@export_range(0, 40) var burning_pieces := 12
## Puffs of the dust that runs along the ground (only when it goes off near it).
@export_range(0, 300) var dust := 84
## Trails of dirt that shoot out before the fire.
@export_range(0, 600) var dirt_spray := 120
## Colour of the dust and the dirt: that of the ground.
@export var dust_color := Color(0.5, 0.45, 0.38)
## Strength of the flash of light of the first instant.
@export_range(0.0, 4.0, 0.05) var flash := 1.0

@onready var fire: AnyFire = get_node_or_null("Fire")
@onready var shock: MeshInstance3D = get_node_or_null("Shock")
@onready var sound: AudioStreamPlayer3D = get_node_or_null("Sound")
@onready var mark: MeshInstance3D = get_node_or_null("Scorch")

const SHOCK_TIME := 0.15
const GROUND_FIRE := preload("res://addons/anyfire/profiles/ground_fire.tres")

var _clock := -1.0
var _burning := false                   # something is still on fire
var _fireball_over := false
var _marked := false
var _blast_parts: AnyFireBlast
var _left := {}                         # the fires on the ground: when each is lit and when it goes out


func _ready() -> void:
	if shock != null:
		shock.visible = false
		shock.material_override = shock.material_override.duplicate()
	if mark != null:
		mark.visible = false
		mark.material_override = mark.material_override.duplicate()
	if fire != null:
		fire.finished.connect(_on_finished)
	_make_parts()
	if autoplay:
		explode.call_deferred()


## Goes off. It can be called again: the explosion starts over.
func explode() -> void:
	_clock = 0.0
	_burning = fire != null
	_fireball_over = false
	var ground := _ground()
	var high := INF if ground.is_empty() else maxf(global_position.y - (ground.position as Vector3).y, 0.0)
	if fire != null:
		fire.size = size
		_settle(high)
		fire.restart()
	if sound != null:
		sound.pitch_scale = randf_range(0.92, 1.06) / pow(size, 0.2)
		sound.play()
	if _blast_parts != null:
		var server := AnyFireServer.get_instance(self)
		_blast_parts.start(global_position, size, high, server.wind_at(global_position), server.ambient_for(self))
	_marked = mark != null and scorch and scorch_life > 0.0 and high < 1.6 * size
	if mark != null:
		mark.visible = _marked
	if _marked:
		# flat on the ground, turned any way, smaller the higher it goes off
		var up: Vector3 = ground.normal
		var side := up.cross(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
		var b := Basis(side, up, side.cross(up)).rotated(up, randf() * TAU)
		var wide := 7.6 * size * (1.0 - 0.35 * high / size)
		mark.global_transform = Transform3D(b.scaled_local(Vector3(wide, 1.4 * size, wide)), ground.position)
	_leave_fires(high)
	_show(0.0)
	_blast()
	exploded.emit()


## Prepares the layers of particles. Done once, when the node enters the scene: change the numbers
## before that.
func _make_parts() -> void:
	var ramp: Texture2D = null
	if fire != null and fire.profile != null:
		ramp = fire.profile.lut()
	if ramp == null:
		return
	if mark != null:
		(mark.material_override as ShaderMaterial).set_shader_parameter("ramp", ramp)
	if particles <= 0.0 and flash <= 0.0:
		return
	var p := AnyFireBlast.new()
	p.sparks = roundi(sparks * particles)
	p.dirt = roundi(dirt * particles)
	p.pieces = roundi(pieces * particles)
	p.chunks = roundi(burning_pieces * particles)
	p.dust = roundi(dust * particles)
	p.spray = roundi(dirt_spray * particles)
	p.dust_color = dust_color
	p.flash = flash
	add_child(p, false, Node.INTERNAL_MODE_BACK)
	p.set_up(ramp)
	_blast_parts = p


## What burns on the ground after the fireball: fuel that splashed and pieces that fell.
func _leave_fires(high: float) -> void:
	for f: AnyFire in _left:
		f.queue_free()
	_left.clear()
	if high > 1.6 * size or GROUND_FIRE == null:
		return
	# lights are what costs: two are enough, and no shadows
	var lit := 1 if AnyFireServer.get_instance(self).few_lights else 2
	for i in ground_fires:
		# the first one where it went off, the others around
		var a := TAU * (i * 0.382 + randf() * 0.2)
		var r := (0.3 if i == 0 else randf_range(1.2, 3.6)) * size
		var at := global_position + Vector3(cos(a), 0.0, sin(a)) * r
		var hit := _ground(at, 1.0, 2.5)
		if hit.is_empty() or (hit.normal as Vector3).y < 0.6:
			continue
		var f := AnyFire.new()
		f.profile = GROUND_FIRE
		f.mode = AnyFire.Mode.CARD
		f.size = size * (1.15 if i == 0 else randf_range(0.4, 0.85))
		f.emitting = false
		f.share_cards = false
		f.sparks_enabled = i == 0
		f.smoke_enabled = false
		f.light_enabled = i < lit
		f.shadow_enabled = false
		f.rotation.y = randf() * TAU
		f.light_scale = 3.0
		f.top_level = true
		f.free_when_finished = true
		f.finished.connect(func() -> void: _left.erase(f))
		add_child(f, false, Node.INTERNAL_MODE_BACK)
		f.global_position = hit.position
		_left[f] = Vector2(randf_range(0.25, 0.7) * sqrt(size), ground_fire_life * (1.0 if i == 0 else randf_range(0.45, 0.95)))


## Where the ground is below a point: the first thing that is not a loose body (empty: none near).
func _ground(from := global_position, above := 0.3, below := 12.0) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from + Vector3.UP * above * size, from + Vector3.DOWN * below * size, blast_mask)
	var skip: Array[RID] = []
	for i in 8:
		q.exclude = skip
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if hit.is_empty() or not (hit.collider is RigidBody3D or hit.collider is CharacterBody3D):
			return hit
		skip.append(hit.rid)
	return {}


## On the ground the blast spreads over it. In mid-air it needs room below, and no floor.
func _settle(high: float) -> void:
	var box := fire.profile.volume_size.y * fire.world_size()
	var up := fire.global_position.y - global_position.y
	var below := fire.profile.volume_anchor.y * box
	fire.floor_enabled = high < INF
	fire.floor_offset = -(high + up) if high < INF else 0.0
	fire.room_below = clampf(high + up - below, 0.0, box * 0.26)


func _process(delta: float) -> void:
	if _clock < 0.0:
		return
	_clock += delta * AnyFireServer.time_scale
	_show(_clock)
	if _burning and _fireball_over and _left.is_empty():
		_burning = false
		finished.emit()
	if not _burning and _clock > _whole_life():
		_clock = -1.0
		if free_when_finished:
			if sound != null and sound.playing:
				await sound.finished
			queue_free()


## Seconds until nothing is left, besides the fire.
func _whole_life() -> float:
	return maxf(scorch_life if _marked else 0.0, AnyFireBlast.LIFE * sqrt(size) if _blast_parts != null else 0.0)


func _show(t: float) -> void:
	for f: AnyFire in _left.keys():
		var burns: bool = t >= _left[f].x and t < _left[f].y
		if burns:
			# it dies down before it goes out
			f.intensity = clampf((_left[f].y - t) / 1.5, 0.35, 1.0)
		if burns != f.emitting:
			f.emitting = burns
	if shock != null:
		var u := t / (SHOCK_TIME * sqrt(size))
		shock.visible = u < 1.0
		if u < 1.0:
			shock.scale = Vector3.ONE * (0.8 + blast_radius * 1.9 * (1.0 - pow(1.0 - u, 1.6))) * size
			(shock.material_override as ShaderMaterial).set_shader_parameter("strength", (1.0 - u) * (1.0 - u))
	if _blast_parts != null:
		var middle := global_position + Vector3.UP * size
		if fire != null and fire.representation() == "volume":
			middle = fire.volume_aabb().get_center()
		_blast_parts.show_at(t, middle, fire.main_light() if fire != null else null)
	if _marked:
		var m := mark.material_override as ShaderMaterial
		var fade := minf(scorch_life * 0.3, 5.0)
		m.set_shader_parameter("opacity", smoothstep(0.0, 0.12, t) * (1.0 - smoothstep(scorch_life - fade, scorch_life, t)))
		m.set_shader_parameter("heat", 1.05 * exp(-t / (9.0 * sqrt(size))))
		mark.visible = t < scorch_life


func _blast() -> void:
	var r := blast_radius * size
	var at := global_position
	if ignites:
		var server := AnyFireServer.get_instance(self)
		for b: AnyFireBurnable in server.burnables():
			var near := b.nearest_point(at)
			var d := near.distance_to(at)
			if d < r * 0.7:
				b.ignite(near, r * 0.28 * (1.2 - d / r))
	if impulse <= 0.0:
		return
	var q := PhysicsShapeQueryParameters3D.new()
	var ball := SphereShape3D.new()
	ball.radius = r
	q.shape = ball
	q.transform.origin = at
	q.collision_mask = blast_mask
	for hit in get_world_3d().direct_space_state.intersect_shape(q, 64):
		var body: Object = hit.collider
		if not body is Node3D or is_ancestor_of(body as Node):
			continue
		var to := (body as Node3D).global_position - at
		var k := clampf(1.0 - to.length() / r, 0.05, 1.0)
		if body.has_method("on_blast"):
			body.on_blast(at, k)
		if body is RigidBody3D and is_instance_valid(body):
			var dir := (to + Vector3.UP * 0.8).normalized()
			(body as RigidBody3D).apply_impulse(dir * impulse * k * (body as RigidBody3D).mass, Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5) * 0.3)


func _on_finished() -> void:
	_fireball_over = true
