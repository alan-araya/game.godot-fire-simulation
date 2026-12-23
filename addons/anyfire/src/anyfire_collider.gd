@tool
@icon("res://addons/anyfire/icons/collider.svg")
class_name AnyFireCollider
extends Node3D
## A solid the fire flows around: sphere, box or capsule. Put it inside a character, a wall, a
## pot... Each 3D fire takes the 8 nearest ones. (The 2D version ignores them.)

enum Shape { SPHERE, BOX, CAPSULE }

## Shape of the solid.
@export var shape: Shape = Shape.SPHERE
## Sphere and capsule (m).
@export_range(0.01, 50.0, 0.01) var radius := 0.5
## Box size, or capsule height in y (m).
@export var size := Vector3.ONE


func _enter_tree() -> void:
	AnyFireServer.join(self)


func _exit_tree() -> void:
	AnyFireServer.leave(self)


## (Negative in a mirrored node: only its size matters.)
func _scale() -> float:
	return absf(global_basis.get_scale().x)


## Radius of a sphere that contains it.
func reach() -> float:
	var s := _scale()
	return (size.length() * 0.5 if shape == Shape.BOX else radius + (size.y * 0.5 if shape == Shape.CAPSULE else 0.0)) * s


## Distance from a point (world space) to its surface; negative inside.
func distance_to(point: Vector3) -> float:
	var s := _scale()
	var q := (global_basis.orthonormalized().transposed() * (point - global_position)) / s
	match shape:
		Shape.BOX:
			var d := q.abs() - size * 0.5
			return (d.max(Vector3.ZERO).length() + minf(maxf(d.x, maxf(d.y, d.z)), 0.0)) * s
		Shape.CAPSULE:
			var h := maxf(size.y * 0.5 - radius, 0.0)
			q.y -= clampf(q.y, -h, h)
	return (q.length() - radius) * s


## Distance along the segment a → b to where it enters the solid (INF: it misses).
func ray_distance(a: Vector3, b: Vector3) -> float:
	var length := a.distance_to(b)
	var dir := (b - a) / maxf(length, 1e-5)
	var t := 0.0
	for i in 24:
		var d := distance_to(a + dir * t)
		if d < 0.01:
			return t
		t += d
		if t > length:
			break
	return INF


## Five vec4, as in vol_common.glslinc. `to_box` takes the world to the axes of the fire's box.
func pack(to_box: Transform3D) -> PackedFloat32Array:
	var s := _scale()
	var p := to_box * global_position
	# rows: box axes → collider axes
	var r := (to_box.basis * global_basis.orthonormalized()).transposed()
	var half := size * 0.5 * s
	if shape == Shape.CAPSULE:
		half.y = maxf(half.y - radius * s, 0.0)
	return PackedFloat32Array([
		p.x, p.y, p.z, float(shape),
		half.x, half.y, half.z, radius * s,
		r.x.x, r.y.x, r.z.x, 0.0,
		r.x.y, r.y.y, r.z.y, 0.0,
		r.x.z, r.y.z, r.z.z, 0.0])
