extends FireDemo
## Galeria: um pedestal por prefab. As setas passam de um para o outro; cada item (filho de
## Itens) diz no próprio nó o nome, a descrição e de onde a câmera olha (metadados `titulo`,
## `texto`, `foco`, `dist`, `altura`, `lado`) e quanta contraluz pede (`contraluz`: a fumaça só
## recebe luz direcional). Só o item em foco tem som e luz de vitrine.

@onready var items: Node3D = $Itens
@onready var back_light: DirectionalLight3D = $Contraluz

var _index := 0
var _t := 1.0
var _from := [Vector3.ZERO, Vector3.ZERO]
var _loud := {}                      # AnyFire -> volume (dB) do prefab


func _demo_hints() -> Array:
	return [["← →", "next fire"], ["Drag", "orbit"], ["Scroll", "zoom"], ["M", "3D, 2D or automatic"], ["Space", "put out / light"]]


func _demo_ready() -> void:
	AnyFireServer.max_volumes = 5
	var start := 0
	for i in items.get_child_count():
		if String(items.get_child(i).name).to_lower() == str(args.get("item", "")).to_lower():
			start = i
	for f: AnyFire in items.find_children("*", "AnyFire", true, false):
		_loud[f] = f.sound_db
	_go(start, true)


func _go(i: int, now := false) -> void:
	_index = posmod(i, items.get_child_count())
	var it := items.get_child(_index) as Node3D
	_from = [camera.global_position, camera.target]
	_t = 1.0 if now else 0.0
	if now:
		camera.place(_view(it)[0], _view(it)[1])


func _view(it: Node3D) -> Array:
	var focus := it.global_position + Vector3.UP * float(it.get_meta("foco", 1.0))
	var dist := float(it.get_meta("dist", 2.5))
	return [focus + Vector3(float(it.get_meta("lado", 0.35)), float(it.get_meta("altura", 0.16)), 1.0).normalized() * dist, focus]


func _fires() -> Array:
	return items.get_child(_index).find_children("*", "AnyFire", true, false)


func _demo_status() -> String:
	var it := items.get_child(_index)
	var f := _fires()
	var how: String = [tr("automatic (2D far, 3D near)"), tr("3D volume"), tr("2D card")][(f[0] as AnyFire).mode] if not f.is_empty() else ""
	return "%d/%d  %s\n%s\n%s" % [_index + 1, items.get_child_count(), tr(it.get_meta("titulo", it.name)), tr(it.get_meta("texto", "")), how]


func _demo_key(key: Key) -> bool:
	match key:
		KEY_RIGHT, KEY_D:
			_go(_index + 1)
		KEY_LEFT, KEY_A:
			_go(_index - 1)
		KEY_M:
			for f: AnyFire in _fires():
				f.mode = ((f.mode + 1) % 3) as AnyFire.Mode
		KEY_SPACE:
			for f: AnyFire in _fires():
				if f.emitting:
					f.stop()
				else:
					f.play()
		_:
			return false
	return true


func _demo_process(delta: float) -> void:
	var focused := _fires()
	for f: AnyFire in _loud:
		f.sound_db = move_toward(f.sound_db, _loud[f] if focused.has(f) else -80.0, delta * (90.0 if focused.has(f) else 60.0))
	for i in items.get_child_count():
		(items.get_child(i).get_node("Luz") as Light3D).visible = i == _index
	back_light.light_energy = lerpf(back_light.light_energy, float(items.get_child(_index).get_meta("contraluz", 0.17)), 1.0 - exp(-delta * 3.0))
	if auto and fmod(clock, 5.0) < delta:
		_go(_index + 1)
	if _t < 1.0:
		_t = minf(_t + delta / 1.1, 1.0)
		var k := smoothstep(0.0, 1.0, _t)
		var v := _view(items.get_child(_index) as Node3D)
		var at: Vector3 = (_from[0] as Vector3).lerp(v[0], k) + Vector3(0, 0, sin(k * PI) * 0.9)
		camera.place(at, (_from[1] as Vector3).lerp(v[1], k))
