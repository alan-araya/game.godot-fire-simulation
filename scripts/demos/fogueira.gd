extends FireDemo
## Fogueira numa clareira: o prefab campfire.tscn com vento, brasas e fumaça ao luar.

@onready var fire: AnyFire = $Fogueira/Fire
@onready var wind_node: AnyFireWind = $Vento


func _demo_hints() -> Array:
	return [["Drag", "orbit"], ["Scroll", "zoom"], ["↑ ↓", "firewood"], ["V", "breeze"], ["Space", "put out / light"], ["C", "camera tour"]]


func _demo_status() -> String:
	return tr("firewood %d%%") % roundi(fire.intensity * 100.0) + " · " + (tr("breeze on") if wind_node.visible else tr("breeze off"))


func _demo_ready() -> void:
	wind_node.visible = args.has("vento")
	camera.cinematic_path = func(t: float) -> Array:
		var a := 0.6 + sin(t * 0.07) * 0.9
		return [Vector3(sin(a) * 4.4, 1.35 + sin(t * 0.11) * 0.35, cos(a) * 4.4), Vector3(0, 0.75, 0)]
	camera.cinematic = auto


func _demo_key(key: Key) -> bool:
	match key:
		KEY_UP:
			fire.intensity = minf(fire.intensity + 0.1, 1.5)
		KEY_DOWN:
			fire.intensity = maxf(fire.intensity - 0.1, 0.1)
		KEY_V:
			wind_node.visible = not wind_node.visible
		KEY_C:
			camera.cinematic = not camera.cinematic
		KEY_SPACE:
			fire.emitting = not fire.emitting
		_:
			return false
	return true
