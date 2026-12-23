@tool
class_name AnyFireEmbers
extends Node
## Makes meshes glow with a fire: coals, burnt logs, runes, the wax of a candle. Lays an
## additive material over them (material_overlay), whatever their own material is; the glow
## comes up with the fire and cools down slowly when it goes out.

## The fire it follows.
@export var fire: AnyFire
## What glows.
@export var meshes: Array[MeshInstance3D] = []
## Colour of the glow.
@export var color := Color(1.0, 0.3, 0.06):
	set(v):
		color = v
		_dirty = true
## Strength of the glow at full fire.
@export_range(0.0, 50.0, 0.05) var energy := 4.0:
	set(v):
		energy = v
		_dirty = true
## Size of the glowing patches (m).
@export_range(0.001, 2.0, 0.001) var noise_size := 0.05:
	set(v):
		noise_size = v
		_dirty = true
## How patchy the glow is (0: even).
@export_range(0.0, 1.0, 0.01) var noise_amount := 1.0:
	set(v):
		noise_amount = v
		_dirty = true
## Share of the surface that glows.
@export_range(0.0, 1.0, 0.01) var coverage := 0.5:
	set(v):
		coverage = v
		_dirty = true
## How fast the patches change.
@export_range(0.0, 5.0, 0.01) var speed := 0.5
## Radius of a halo around the fire (m); 0 glows everywhere.
@export_range(0.0, 5.0, 0.001) var falloff := 0.0
## Seconds to cool down.
@export_range(0.1, 60.0, 0.1) var cool_time := 6.0

var _material: ShaderMaterial
var _dirty := true
var _heat := 0.0


func _ready() -> void:
	_material = ShaderMaterial.new()
	_material.shader = preload("res://addons/anyfire/shaders/anyfire_embers.gdshader")
	for m in meshes:
		if m != null:
			m.material_overlay = _material


func _process(delta: float) -> void:
	if fire == null or _material == null:
		return
	if _dirty:
		_dirty = false
		_material.set_shader_parameter("color", color)
		_material.set_shader_parameter("energy", energy)
		_material.set_shader_parameter("noise_size", noise_size)
		_material.set_shader_parameter("noise_amount", noise_amount)
		_material.set_shader_parameter("coverage", coverage)
		_material.set_shader_parameter("speed", speed)
		_material.set_shader_parameter("falloff", falloff)
	var want := clampf(fire.intensity, 0.0, 1.0) if fire.emitting else 0.0
	_heat = lerpf(_heat, want, 1.0 - exp(-delta * (1.5 if want > _heat else 2.5 / cool_time)))
	_material.set_shader_parameter("strength", _heat)
	if falloff > 0.0:
		_material.set_shader_parameter("centre", fire.global_position)
