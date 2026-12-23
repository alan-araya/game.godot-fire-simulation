@tool
@icon("res://addons/anyfire/icons/wind.svg")
class_name AnyFireWind
extends Node3D
## Wind for the fires: blows towards -Z of this node, with gusts. Several of them add up.

## Mean speed (m/s).
@export_range(0.0, 40.0, 0.1) var strength := 2.0
## How much the gusts vary the speed (0: steady).
@export_range(0.0, 2.0, 0.01) var gusts := 0.6
## Gusts per second, more or less.
@export_range(0.01, 5.0, 0.01) var gust_speed := 0.4
## Metres around the node (0: the whole world).
@export_range(0.0, 500.0, 0.1) var radius := 0.0


func _enter_tree() -> void:
	AnyFireServer.join(self)


func _exit_tree() -> void:
	AnyFireServer.leave(self)


func wind_at(pos: Vector3, time: float) -> Vector3:
	if not is_visible_in_tree():
		return Vector3.ZERO
	var fall := 1.0
	if radius > 0.0:
		fall = 1.0 - smoothstep(0.5, 1.0, pos.distance_to(global_position) / radius)
	var dir := -global_basis.z.normalized()
	# gusts travel with the wind: far fires feel them later
	var t := time * gust_speed * TAU - pos.dot(dir) * 0.35
	var g := 0.5 * sin(t) + 0.3 * sin(t * 2.17 + 1.3) + 0.2 * sin(t * 4.31 + 4.1)
	var side := dir.cross(Vector3.UP) * (0.3 * sin(t * 0.73 + 2.0) * gusts)
	return (dir * maxf(0.0, 1.0 + g * gusts) + side) * strength * fall
