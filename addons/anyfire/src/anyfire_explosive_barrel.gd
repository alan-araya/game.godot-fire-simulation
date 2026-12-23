class_name AnyFireExplosiveBarrel
extends RigidBody3D
## Barrel that blows up when hit by a blast, when it has been in the flames for a while, or
## when you call explode(). Leaves torn pieces and lights what is around. See
## prefabs/explosive_barrel.tscn.

## It went off. The barrel is about to be freed.
signal exploded(barrel: AnyFireExplosiveBarrel)

## Scene of the explosion, with an AnyFireExplosion at the root (null: none).
@export var explosion: PackedScene
## Size of that explosion.
@export_range(0.05, 10.0, 0.01) var explosion_size := 1.0
## Scene with MeshInstance3D pieces (Piece0...), thrown as rigid bodies.
@export var debris: PackedScene
## Seconds inside the flames before it goes off.
@export_range(0.0, 60.0, 0.1) var fuse := 2.5
## Delay when set off by another blast (chain reactions read better with it).
@export var chain_delay := Vector2(0.12, 0.45)
## Seconds the pieces stay in the scene.
@export_range(1.0, 120.0, 0.5) var debris_life := 12.0

var _heat := 0.0
var _gone := false
var _clock := 0.0


func _physics_process(delta: float) -> void:
	_clock += delta
	if _gone or fuse <= 0.0 or _clock < 0.2:
		return
	var hot := AnyFireServer.heat_at(global_position + global_basis.y * 0.45)
	_heat = maxf(0.0, _heat + (_clock if hot > 0.55 else -_clock * 0.5))
	_clock = 0.0
	if _heat > fuse:
		explode()


func on_blast(_from: Vector3, power: float) -> void:
	if power > 0.2 and not _gone:
		get_tree().create_timer(randf_range(chain_delay.x, chain_delay.y) / maxf(AnyFireServer.time_scale, 0.05)).timeout.connect(explode)


func explode() -> void:
	if _gone:
		return
	_gone = true
	var parent := get_parent()
	var at := global_transform
	if debris != null:
		_throw(parent, at)
	if explosion != null:
		var e := explosion.instantiate() as AnyFireExplosion
		e.size = explosion_size
		parent.add_child(e)
		e.global_position = at.origin + Vector3.UP * 0.15
	exploded.emit(self)
	queue_free()


func _throw(parent: Node, at: Transform3D) -> void:
	var src := debris.instantiate()
	for m: MeshInstance3D in src.find_children("*", "MeshInstance3D", true, false):
		var body := RigidBody3D.new()
		body.mass = 2.0
		body.collision_layer = 0
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		var b := m.mesh.get_aabb()
		box.size = b.size.max(Vector3.ONE * 0.03)
		shape.shape = box
		shape.position = b.get_center()
		var copy := MeshInstance3D.new()
		copy.mesh = m.mesh
		for s in m.mesh.get_surface_count():
			copy.set_surface_override_material(s, m.get_active_material(s))
		body.add_child(copy)
		body.add_child(shape)
		var local := m.transform
		var n := m.get_parent()
		while n is Node3D and n != src:
			local = (n as Node3D).transform * local
			n = n.get_parent()
		parent.add_child(body)
		body.global_transform = at * local
		var out := (body.global_position - at.origin - at.basis.y * 0.35).normalized() + Vector3.UP * randf_range(0.4, 1.4)
		body.linear_velocity = (out * randf_range(4.0, 11.0) + Vector3(randf() - 0.5, 0, randf() - 0.5) * 3.0) * sqrt(explosion_size)
		body.angular_velocity = Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5) * 22.0
		get_tree().create_timer(debris_life * randf_range(0.7, 1.2)).timeout.connect(body.queue_free)
	src.free()
