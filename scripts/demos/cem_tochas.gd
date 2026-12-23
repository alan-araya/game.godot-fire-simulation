extends FireDemo
## Teste de desempenho: muitas tochas iguais. As mais próximas queimam como volume 3D, as outras
## como cartões 2D que dividem poucas simulações (AnyFireServer.max_volumes, share_cards).

const TORCH := preload("res://addons/anyfire/prefabs/hand_torch.tscn")
const COUNTS: Array[int] = [10, 25, 50, 100, 200, 400]

@onready var field: Node3D = $Tochas

var _count := 100
var _all_cards := false


func _demo_hints() -> Array:
	return [["WASD", "fly"], ["Hold mouse", "look"], ["↑ ↓", "how many"], ["1 2", "automatic, 2D only"], ["+ −", "3D volumes"], ["C", "camera tour"]]


func _demo_status() -> String:
	if _all_cards:
		return tr("%d torches, all in 2D") % _count
	return tr("%d torches, the nearest %d in 3D") % [_count, AnyFireServer.max_volumes]


func _demo_ready() -> void:
	_count = int(args.get("n", "100"))
	_all_cards = args.has("cartoes")
	AnyFireServer.max_volumes = int(args.get("volumes", "4"))
	many_fires = true
	camera.cinematic_path = func(t: float) -> Array:
		var z := 14.0 - fposmod(t * 1.1, 44.0)
		return [Vector3(sin(t * 0.21) * 1.6, 1.75 + sin(t * 0.3) * 0.25, z), Vector3(sin(t * 0.13) * 1.5, 1.35, z - 7.0)]
	camera.cinematic = auto
	_plant()


func _plant() -> void:
	for c in field.get_children():
		c.queue_free()
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	# alameda: pares dos dois lados do caminho e, com muitas, mais fileiras para fora
	var rows := ceili(_count / 2.0 / 22.0)
	for i in _count:
		var side := 1.0 if i % 2 == 0 else -1.0
		@warning_ignore("integer_division")
		var k := i / 2
		var row := k % rows
		@warning_ignore("integer_division")
		var along := k / rows
		var t := TORCH.instantiate() as Node3D
		t.position = Vector3(side * (2.5 + row * 2.1) + rng.randf_range(-0.15, 0.15), 0.85, 12.0 - along * 2.0 + rng.randf_range(-0.2, 0.2))
		t.rotation = Vector3(rng.randf_range(-0.06, 0.06), rng.randf() * TAU, rng.randf_range(-0.06, 0.06))
		t.scale = Vector3.ONE * 1.3
		field.add_child(t)
		var f := t.get_node("Fire") as AnyFire
		f.volume_distance = 6.0
		# cem luzes somadas: cada uma mais fraca que a de uma tocha sozinha
		f.light_scale = 0.4
		if _all_cards:
			f.mode = AnyFire.Mode.CARD


func _demo_key(key: Key) -> bool:
	match key:
		KEY_UP:
			_count = COUNTS[mini(COUNTS.find(_nearest()) + 1, COUNTS.size() - 1)]
			_plant()
		KEY_DOWN:
			_count = COUNTS[maxi(COUNTS.find(_nearest()) - 1, 0)]
			_plant()
		KEY_1, KEY_2:
			_all_cards = key == KEY_2
			for t in field.get_children():
				(t.get_node("Fire") as AnyFire).mode = AnyFire.Mode.CARD if _all_cards else AnyFire.Mode.AUTO
		KEY_EQUAL, KEY_KP_ADD:
			AnyFireServer.max_volumes = mini(AnyFireServer.max_volumes + 1, 16)
		KEY_MINUS, KEY_KP_SUBTRACT:
			AnyFireServer.max_volumes = maxi(AnyFireServer.max_volumes - 1, 0)
		KEY_C:
			camera.cinematic = not camera.cinematic
		_:
			return false
	return true


func _nearest() -> int:
	var best := COUNTS[0]
	for c in COUNTS:
		if absi(c - _count) < absi(best - _count):
			best = c
	return best
