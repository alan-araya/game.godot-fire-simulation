extends SceneTree
# Conta quadros longos (> 50 ms) numa cena vazia: separa travadas do sistema das do projeto.
var _clock := 0.0
var _hitches := 0

func _initialize() -> void:
	var cam := Camera3D.new()
	root.add_child(cam)

func _process(delta: float) -> bool:
	_clock += delta
	if delta > 0.05 and _clock > 0.5:
		_hitches += 1
		print("HITCH t=%.2f %.0f ms" % [_clock, delta * 1000.0])
	if _clock > 7.0:
		print("PROBE travadas=%d" % _hitches)
		return true
	return false
