@icon("res://addons/anyfire/icons/fire.svg")
class_name AnyFireProjectile
extends Node3D
## A fireball that flies along its -Z, hits, and leaves an explosion. See prefabs/fireball.tscn.
##
##     var f := preload("res://addons/anyfire/prefabs/fireball.tscn").instantiate()
##     get_tree().current_scene.add_child(f)
##     f.launch(from, direction * 18.0)

## Something was hit. `collision` is the dictionary of intersect_ray (collider, position, normal).
signal hit(collision: Dictionary)

## Speed along its -Z when launch() is not called (m/s).
@export_range(0.1, 200.0, 0.1) var speed := 16.0
## Gravity on the ball (m/s²): 0 flies straight.
@export_range(0.0, 30.0, 0.1) var fall := 1.5
## Seconds it flies before it dies out in mid-air.
@export_range(0.1, 60.0, 0.1) var life := 5.0
## Physics layers it hits.
@export_flags_3d_physics var hit_mask := 0xFFFFFFFF
## Instanced where it hits (null: nothing).
@export var impact: PackedScene
## Size of `impact` when it is an AnyFireExplosion.
@export_range(0.01, 10.0, 0.01) var impact_size := 0.45

@onready var fire: AnyFire = $Fire

var velocity := Vector3.ZERO
var _age := 0.0
var _over := false


func _ready() -> void:
	if velocity == Vector3.ZERO:
		velocity = -global_basis.z * speed
	fire.finished.connect(queue_free)


func launch(from: Vector3, with_velocity: Vector3) -> void:
	velocity = with_velocity
	look_at_from_position(from, from + velocity, Vector3.UP if absf(velocity.normalized().y) < 0.99 else Vector3.RIGHT)


func _physics_process(delta: float) -> void:
	if _over:
		return
	var dt := delta * AnyFireServer.time_scale
	_age += dt
	velocity.y -= fall * dt
	var from := global_position
	var to := from + velocity * dt
	var q := PhysicsRayQueryParameters3D.create(from, to + velocity.normalized() * 0.15, hit_mask)
	var c := get_world_3d().direct_space_state.intersect_ray(q)
	if not c.is_empty():
		global_position = c.position
		_land(c)
		return
	# the ball keeps the orientation of the launch: the simulated box does not have to turn
	global_position = to
	if _age > life:
		_fade()


func _land(c: Dictionary) -> void:
	hit.emit(c)
	if impact != null:
		var e := impact.instantiate() as Node3D
		if e is AnyFireExplosion:
			e.size = impact_size
		get_parent().add_child(e)
		e.global_position = c.position + c.normal * 0.12
	_fade()


func _fade() -> void:
	_over = true
	fire.stop()
