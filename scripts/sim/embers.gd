class_name Embers
extends GPUParticles3D
## Brasas: GPUParticles3D com um shader de partícula próprio que amostra o campo
## de velocidade da simulação (Texture3DRD), então as brasas seguem os
## redemoinhos do fogo. A quantidade vem do preset de qualidade.
##
## O sistema nunca reinicia as partículas (tempo de vida enorme, tudo emitido de
## uma vez): quem controla nascer e morrer é o shader, como no compute do original.
## O passo usa o tempo simulado no frame (`sim_dt`), não o DELTA do Godot: se a
## simulação anda em câmera lenta, as brasas andam junto.

const PROCESS_SHADER := preload("res://shaders/particles/embers.gdshader")
const DRAW_SHADER := preload("res://shaders/spatial/ember_draw.gdshader")

## Volume dos emissores em relação ao original (1.05 = 5% mais volumosos).
const EMITTER_VOLUME := 1.05

var _material: ShaderMaterial
var _seed := 0
var emitter_volume := EMITTER_VOLUME


func setup(sim: FireSim, quality: Dictionary) -> void:
	name = "Embers"
	_material = ShaderMaterial.new()
	_material.shader = PROCESS_SHADER
	_material.set_shader_parameter("vel_tex", sim.vel_texture)
	_material.set_shader_parameter("noise_tex", sim.noise_texture)
	_material.set_shader_parameter("box_min", FireConfig.BOX_MIN)
	_material.set_shader_parameter("box_size", FireConfig.BOX_SIZE)
	_material.set_shader_parameter("body_tex", sim.body_texture)
	process_material = _material

	var draw := ShaderMaterial.new()
	draw.shader = DRAW_SHADER
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.material = draw
	draw_pass_1 = quad

	var base_amount: int = quality.embers
	amount = roundi(base_amount * EMITTER_VOLUME)
	lifetime = 1.0e6
	explosiveness = 1.0
	randomness = 0.0
	one_shot = false
	fixed_fps = 0
	interpolate = false
	fract_delta = false
	local_coords = false
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visibility_aabb = AABB(Vector3(-60, -4, -60), Vector3(120, 80, 120))
	emitting = true


func dispose() -> void:
	if _material != null:
		_material.set_shader_parameter("vel_tex", null)
		_material.set_shader_parameter("noise_tex", null)
		_material.set_shader_parameter("body_tex", null)


## Uma vez por frame. `sim_dt` = tempo simulado neste frame (passos × 1/60 s).
func update(sim_dt: float, fire: float, impact: float, mouth: Vector3, jet_dir: Vector3, jet_speed: float, body: Burnable) -> void:
	_seed = (_seed + 7919) % 1000003
	_material.set_shader_parameter("sim_dt", sim_dt)
	_material.set_shader_parameter("emitter_volume", emitter_volume)
	_material.set_shader_parameter("frame_seed", _seed)
	_material.set_shader_parameter("fire", fire)
	_material.set_shader_parameter("impact", 0.0 if body.done else impact)
	_material.set_shader_parameter("glow", minf(1.5, body.glow * 2.0 * body.burn_material.glow_embers))
	_material.set_shader_parameter("mouth", mouth)
	_material.set_shader_parameter("jet_dir", jet_dir)
	_material.set_shader_parameter("rock_center", body.obstacle_center)
	_material.set_shader_parameter("rock_radius", 1.4 if body.done else maxf(0.25, body.obstacle_radius))
	_material.set_shader_parameter("body_extent", Vector3(1.4, 1.4, 1.4) if body.done else body.extent)
	# colisão com o corpo: o volume de distância da simulação (FireSim.body_tex)
	var m := body.burn_material
	_material.set_shader_parameter("body_active", body.active and not body.done)
	_material.set_shader_parameter("body_min", body.volume_min)
	_material.set_shader_parameter("body_size", body.volume_size)
	_material.set_shader_parameter("body_margin", m.solid_margin)
	_material.set_shader_parameter("ember_bounce", m.ember_bounce)
	_material.set_shader_parameter("ember_friction", m.ember_friction)
	_material.set_shader_parameter("jet_speed", jet_speed)
