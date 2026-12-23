extends FireDemo
## Bola de fogo: clique para arremessar (prefab fireball.tscn). Onde bate, explode, empurra os
## caixotes (RigidBody3D) e acende o que tem AnyFireBurnable.

const BALL := preload("res://addons/anyfire/prefabs/fireball.tscn")

@export var speed := 15.0

@onready var hand: Node3D = $Mao
@onready var targets: Node3D = $Alvos

var _thrown := 0
var _next := 1.2
var _cast: AudioStreamPlayer3D


func _demo_hints() -> Array:
	return [["Click", "throw"], ["Right drag", "orbit"], ["Scroll", "zoom"], ["S", "slow motion"], ["R", "restart"]]


func _demo_status() -> String:
	return tr("fireballs thrown: %d") % _thrown if _thrown > 0 else ""


func _demo_ready() -> void:
	AnyFireServer.prewarm(self, load("res://addons/anyfire/profiles/fireball.tres"), 2)
	# a explosão do impacto também (0,45 é o impact_size da bola)
	AnyFireServer.prewarm(self, load("res://addons/anyfire/profiles/explosion.tres"), 2, 0.45)
	_cast = AudioStreamPlayer3D.new()
	_cast.stream = preload("res://addons/anyfire/sounds/fireball_cast.wav")
	_cast.unit_size = 6.0
	hand.add_child(_cast)
	if args.has("lenta"):
		_slow(true)


func _unhandled_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		var hit := pick(mb.position)
		var at: Vector3 = hit.position if not hit.is_empty() else camera.project_ray_origin(mb.position) + camera.project_ray_normal(mb.position) * 18.0
		throw_at(at)


func throw_at(at: Vector3) -> void:
	var ball := BALL.instantiate() as AnyFireProjectile
	add_child(ball)
	var from := hand.global_position
	var dir := at - from
	# compensa a queda no caminho
	var t := dir.length() / speed
	dir += Vector3.UP * 0.5 * ball.fall * t * t
	ball.launch(from, dir.normalized() * speed)
	_thrown += 1
	_cast.pitch_scale = randf_range(0.9, 1.1)
	_cast.play()


func _demo_process(delta: float) -> void:
	if not auto:
		return
	_next -= delta
	if _next <= 0.0:
		_next = 2.6
		var list := targets.get_children()
		if not list.is_empty():
			throw_at((list[(_thrown * 3) % list.size()] as Node3D).global_position + Vector3.UP * 0.9)


## Física, partículas e fogo juntos: o AnyFire segue o Engine.time_scale.
func _slow(on: bool) -> void:
	Engine.time_scale = 0.25 if on else 1.0


func _exit_tree() -> void:
	Engine.time_scale = 1.0
	super()


func _demo_key(key: Key) -> bool:
	match key:
		KEY_S:
			_slow(Engine.time_scale > 0.5)
		KEY_R:
			get_tree().reload_current_scene.call_deferred()
		_:
			return false
	return true
