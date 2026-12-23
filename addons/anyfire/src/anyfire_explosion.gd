@icon("res://addons/anyfire/icons/fire.svg")
class_name AnyFireExplosion
extends Node3D
## An explosion ready to drop in a game: simulated fireball and smoke, shock wave, sound,
## scorch mark, push on RigidBody3D and fire on the AnyFireBurnable around it.
##
##     var e := preload("res://addons/anyfire/prefabs/explosion.tscn").instantiate()
##     get_tree().current_scene.add_child(e)
##     e.global_position = where
##
## It goes off when it enters the tree (autoplay) and frees itself when the smoke is gone.
## Anything hit with a method `on_blast(from: Vector3, power: float)` gets a call too.

## The blast has just gone off.
signal exploded
## Nothing is left: no flame, no smoke.
signal finished

## Explodes as soon as it enters the scene.
@export var autoplay := true
## Frees the node when flame, smoke and sound are over.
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
## Overall scale of the effect.
@export_range(0.05, 10.0, 0.01) var size := 1.0

@onready var fire: AnyFire = get_node_or_null("Fire")
@onready var shock: MeshInstance3D = get_node_or_null("Shock")
@onready var sound: AudioStreamPlayer3D = get_node_or_null("Sound")
@onready var mark: Decal = get_node_or_null("Scorch")

var _clock := -1.0


func _ready() -> void:
	if shock != null:
		shock.visible = false
		shock.material_override = shock.material_override.duplicate()
	if mark != null:
		mark.visible = false
	if fire != null:
		fire.finished.connect(_on_finished)
	if autoplay:
		explode.call_deferred()


func explode() -> void:
	_clock = 0.0
	var high := _height()
	if fire != null:
		fire.size = size
		_settle(high)
		fire.restart()
	if sound != null:
		sound.pitch_scale = randf_range(0.92, 1.06) / pow(size, 0.2)
		sound.play()
	if mark != null and scorch and high < 2.0 * size:
		mark.visible = true
		mark.global_position = global_position + Vector3.DOWN * high
		mark.rotation.y = randf() * TAU
		mark.size = Vector3(4.6, 1.2, 4.6) * size
	_blast()
	exploded.emit()


## Metres down to the ground: the first thing below that is not a loose body (INF: none near).
func _height() -> float:
	var reach := 12.0 * size
	var q := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 0.3 * size, global_position + Vector3.DOWN * reach, blast_mask)
	var skip: Array[RID] = []
	for i in 8:
		q.exclude = skip
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if hit.is_empty():
			return INF
		if not (hit.collider is RigidBody3D or hit.collider is CharacterBody3D):
			return maxf(global_position.y - hit.position.y, 0.0)
		skip.append(hit.rid)
	return INF


## On the ground the blast spreads over it. In mid-air it needs room below, and no floor.
func _settle(high: float) -> void:
	var box := fire.profile.volume_size.y * fire.world_size()
	var up := fire.global_position.y - global_position.y
	var below := fire.profile.volume_anchor.y * box
	fire.floor_enabled = high < INF
	fire.floor_offset = -(high + up) if high < INF else 0.0
	fire.room_below = clampf(high + up - below, 0.0, box * 0.36)


func _process(delta: float) -> void:
	if _clock < 0.0:
		return
	_clock += delta * AnyFireServer.time_scale
	if shock != null:
		var t := _clock / 0.32
		shock.visible = t < 1.0
		if t < 1.0:
			shock.scale = Vector3.ONE * (0.6 + blast_radius * 1.5 * (1.0 - pow(1.0 - t, 2.2))) * size
			(shock.material_override as ShaderMaterial).set_shader_parameter("strength", (1.0 - t) * (1.0 - t))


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
	finished.emit()
	if free_when_finished:
		if sound != null and sound.playing:
			await sound.finished
		queue_free()
