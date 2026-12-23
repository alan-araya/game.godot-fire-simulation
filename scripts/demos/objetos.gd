extends FireDemo
## Fogo em objetos: cada um é um modelo comum com um AnyFireBurnable dentro. Clique acende no
## ponto clicado; Shift + clique joga água enquanto o botão estiver apertado. Serve também à
## cena da casa.

## Onde o Espaço (e --auto) acende, em posições do mundo; vazio = um ponto em cada objeto.
@export var sparks: Array[Vector3] = []
@export var ignite_radius := 0.35
@export var water_radius := 0.9
@export var space_hint := "light them all"

@onready var things: Node3D = $Objetos

var _water := preload("res://scripts/demos/agua.gd").new()
var _pouring := false
var _pour_wait := 0.0
var _hiss: AudioStreamPlayer3D
var _whoosh: AudioStreamPlayer3D
var _done_auto := false
## [AnyFireBurnable, ponto] à espera da vez: um objeto a cada 0,3 s.
var _to_light: Array[Array] = []
var _next_light := 0.0


func _demo_hints() -> Array:
	return [["Click", "light"], ["Shift + click", "throw water"], ["Space", space_hint], ["Right drag", "orbit"], ["Scroll", "zoom"], ["R", "restart"]]


func _demo_status() -> String:
	var burning := 0
	var worst := 0.0
	for b: AnyFireBurnable in AnyFireServer.get_instance(self).burnables():
		if b.is_burning():
			burning += 1
		worst = maxf(worst, b.consumed)
	return tr("%d on fire · up to %d%% consumed") % [burning, roundi(worst * 100.0)] if burning > 0 or worst > 0.01 else ""


func _demo_ready() -> void:
	AnyFireServer.max_volumes = 8
	many_fires = true
	_hiss = _sound(preload("res://addons/anyfire/sounds/sizzle.wav"))
	_whoosh = _sound(preload("res://addons/anyfire/sounds/ignite.wav"))
	add_child(_water)
	make_clickable(things)


func _sound(stream: AudioStream) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = stream
	p.unit_size = 8.0
	add_child(p)
	return p


func _unhandled_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb == null or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	_pouring = mb.pressed and mb.shift_pressed
	if _pouring:
		_pour_wait = 0.1
		_pour()
	if _pouring or not mb.pressed:
		return
	var hit := pick(mb.position)
	if hit.is_empty():
		return
	var b := burnable_of(hit.collider)
	if b != null:
		b.ignite(hit.position, ignite_radius)
		_play(_whoosh, hit.position)


## Água no que está sob o mouse. Molha todos os objetos no raio: o fogo costuma estar na divisa.
func _pour() -> void:
	var hit := pick(mouse)
	if hit.is_empty():
		return
	_water.splash(hit.position, hit.normal, water_radius)
	for b: AnyFireBurnable in AnyFireServer.get_instance(self).burnables():
		if b.nearest_point(hit.position).distance_to(hit.position) < water_radius:
			b.extinguish(hit.position, water_radius)
			if b.is_burning() and not _hiss.playing:
				_play(_hiss, hit.position)


func _play(p: AudioStreamPlayer3D, at: Vector3) -> void:
	p.global_position = at
	p.play()


func light_all() -> void:
	_to_light.clear()
	var all := AnyFireServer.get_instance(self).burnables()
	for s in sparks:
		var best: AnyFireBurnable = null
		var d := INF
		for b: AnyFireBurnable in all:
			var near := b.nearest_point(s).distance_to(s)
			if near < d:
				d = near
				best = b
		if best != null:
			_to_light.append([best, s])
	if sparks.is_empty():
		var eye := camera.global_position
		for b: AnyFireBurnable in all:
			# embaixo, do lado de quem olha
			var at := b.world_aabb().get_center()
			at.y = 0.25
			_to_light.append([b, at + (eye - at).slide(Vector3.UP).limit_length(3.0)])
		_to_light.sort_custom(func(a: Array, b: Array) -> bool:
			return eye.distance_squared_to(a[1]) < eye.distance_squared_to(b[1]))


func _demo_key(key: Key) -> bool:
	match key:
		KEY_SPACE:
			light_all()
		KEY_R:
			get_tree().reload_current_scene.call_deferred()
		_:
			return false
	return true


func _demo_process(delta: float) -> void:
	if auto and not _done_auto and clock > 1.0:
		_done_auto = true
		light_all()
	_pour_wait -= delta
	if _pouring and _pour_wait <= 0.0:
		_pour_wait = 0.1
		_pour()
	if not _to_light.is_empty() and clock >= _next_light:
		_next_light = clock + 0.3
		var next: Array = _to_light.pop_front()
		if is_instance_valid(next[0]):
			var at: Vector3 = next[0].nearest_surface(next[1])
			next[0].ignite(at, ignite_radius)
			_play(_whoosh, at)
