extends FireDemo
## Explosões à luz do dia: barris (prefab explosive_barrel.tscn) que detonam uns aos outros.

const BARREL := preload("res://addons/anyfire/prefabs/explosive_barrel.tscn")

@onready var barrels: Node3D = $Barris

var _places: Array[Transform3D] = []
var _shake := 0.0
var _auto_next := 1.0


func _demo_hints() -> Array:
	return [["Click", "detonate"], ["Space", "detonate the nearest"], ["S", "slow motion"], ["R", "bring the barrels back"], ["Right drag", "orbit"], ["Scroll", "zoom"]]


func _demo_status() -> String:
	return tr("slow motion (1/5)") if Engine.time_scale < 0.5 else ""


func _demo_ready() -> void:
	AnyFireServer.max_volumes = 8
	many_fires = true
	AnyFireServer.prewarm(self, load("res://addons/anyfire/profiles/explosion.tres"), 2)
	for b: Node3D in barrels.get_children():
		_places.append(b.global_transform)
		_watch(b)


func _watch(b: Node3D) -> void:
	(b as AnyFireExplosiveBarrel).exploded.connect(func(x: AnyFireExplosiveBarrel) -> void:
		_shake = maxf(_shake, clampf(9.0 / maxf(camera.global_position.distance_to(x.global_position), 1.0), 0.2, 1.0)))


func _unhandled_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		var hit := pick(mb.position)
		if hit.is_empty():
			return
		if hit.collider is AnyFireExplosiveBarrel:
			hit.collider.explode()
		else:
			# clique no chão: uma carga ali mesmo
			var e := preload("res://addons/anyfire/prefabs/explosion.tscn").instantiate() as AnyFireExplosion
			e.size = 0.7
			add_child(e)
			e.global_position = hit.position + Vector3.UP * 0.1
			_shake = 0.5


func _demo_key(key: Key) -> bool:
	match key:
		KEY_SPACE:
			_detonate()
		KEY_S:
			_slow(Engine.time_scale > 0.5)
		KEY_R:
			_refill()
		_:
			return false
	return true


## Câmera lenta de verdade: física, partículas e fogo juntos.
func _slow(on: bool) -> void:
	Engine.time_scale = 0.2 if on else 1.0


func _exit_tree() -> void:
	Engine.time_scale = 1.0
	super()


## O barril mais perto da câmera, de preferência um que se vê (os outros podem tê-lo jogado
## para trás dela).
func _detonate() -> void:
	var best: AnyFireExplosiveBarrel = null
	var nearest := INF
	for b: Node3D in barrels.get_children():
		var d := b.global_position.distance_to(camera.global_position)
		if not camera.is_position_in_frustum(b.global_position):
			d += 1000.0
		if d < nearest:
			nearest = d
			best = b as AnyFireExplosiveBarrel
	if best != null:
		best.explode()


func _refill() -> void:
	for b in barrels.get_children():
		b.queue_free()
	for t in _places:
		var b := BARREL.instantiate() as Node3D
		barrels.add_child(b)
		b.global_transform = t
		_watch(b)


func _demo_process(delta: float) -> void:
	_shake = maxf(0.0, _shake - delta * 1.6)
	var s := _shake * _shake * 0.02
	camera.h_offset = (sin(clock * 71.0) + sin(clock * 113.0)) * s
	camera.v_offset = (sin(clock * 83.0) + sin(clock * 127.0)) * s
	if auto:
		_auto_next -= delta
		if _auto_next <= 0.0:
			_auto_next = 9.0
			if barrels.get_child_count() == 0:
				_refill()
				_auto_next = 1.0
			else:
				_detonate()
