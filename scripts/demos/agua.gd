extends Node3D
## Água jogada nos objetos (Shift + clique): respingos e vapor onde ela bate.

var _drops: GPUParticles3D
var _steam: GPUParticles3D
var _left := 0.0


func _ready() -> void:
	_drops = _emitter(110, 0.55, 0.045, Color(0.72, 0.82, 0.95, 0.8))
	var d := _drops.process_material as ParticleProcessMaterial
	d.spread = 70.0
	d.initial_velocity_min = 1.2
	d.initial_velocity_max = 4.2
	d.gravity = Vector3(0, -9.8, 0)
	_steam = _emitter(30, 1.9, 1.1, Color(0.44, 0.48, 0.54, 0.13))
	var s := _steam.process_material as ParticleProcessMaterial
	s.spread = 80.0
	s.initial_velocity_min = 0.2
	s.initial_velocity_max = 0.9
	s.gravity = Vector3(0, 1.3, 0)
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.25))
	grow.add_point(Vector2(1.0, 1.0))
	var grow_tex := CurveTexture.new()
	grow_tex.curve = grow
	s.scale_curve = grow_tex


func _emitter(amount: int, life: float, width: float, color: Color) -> GPUParticles3D:
	var soft := GradientTexture2D.new()
	soft.width = 64
	soft.height = 64
	soft.fill = GradientTexture2D.FILL_RADIAL
	soft.fill_from = Vector2(0.5, 0.5)
	soft.fill_to = Vector2(1.0, 0.5)
	soft.gradient = Gradient.new()
	soft.gradient.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	soft.gradient.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0.45), Color(1, 1, 1, 0)])
	var look := StandardMaterial3D.new()
	look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	look.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	look.vertex_color_use_as_albedo = true
	look.albedo_texture = soft
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * width
	quad.material = look
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.12, 1.0])
	fade.colors = PackedColorArray([Color(color, 0.0), color, Color(color, 0.0)])
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	var how := ParticleProcessMaterial.new()
	how.color_ramp = ramp
	how.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.draw_pass_1 = quad
	p.process_material = how
	p.emitting = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3.ONE * -8.0, Vector3.ONE * 16.0)
	add_child(p)
	return p


## Joga água num ponto; chame de novo enquanto o botão estiver apertado.
func splash(at: Vector3, normal: Vector3, radius: float) -> void:
	global_position = at + normal * 0.08
	for p: GPUParticles3D in [_drops, _steam]:
		var how := p.process_material as ParticleProcessMaterial
		how.direction = normal
		how.emission_sphere_radius = radius * 0.4
	_left = 0.22


func _process(delta: float) -> void:
	_left -= delta
	_drops.emitting = _left > 0.0
	_steam.emitting = _left > 0.0
