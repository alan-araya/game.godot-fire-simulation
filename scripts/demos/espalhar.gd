@tool
extends MultiMeshInstance3D
## Espalha cópias de um modelo (capim) num disco em volta do nó, com um círculo limpo no meio.

@export var source: PackedScene
@export var count := 1000
@export var radius := 10.0
@export var clear_radius := 0.0
@export var tint := Color.WHITE


func _ready() -> void:
	if source == null:
		return
	var s := source.instantiate()
	var found: Array[Node] = [s] if s is MeshInstance3D else s.find_children("*", "MeshInstance3D", true, false)
	if found.is_empty():
		s.free()
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = (found[0] as MeshInstance3D).mesh
	mm.instance_count = count
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for i in count:
		# mais denso perto do meio, onde a câmera olha
		var r := lerpf(clear_radius, radius, pow(rng.randf(), 0.65))
		var a := rng.randf() * TAU
		var k := rng.randf_range(0.6, 1.35)
		var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(k, k * rng.randf_range(0.7, 1.2), k))
		mm.set_instance_transform(i, Transform3D(b, Vector3(cos(a) * r, 0.0, sin(a) * r)))
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if tint != Color.WHITE and mm.mesh.surface_get_material(0) is BaseMaterial3D:
		var m := mm.mesh.surface_get_material(0).duplicate() as BaseMaterial3D
		m.albedo_color *= tint
		material_override = m
	multimesh = mm
	s.free()
