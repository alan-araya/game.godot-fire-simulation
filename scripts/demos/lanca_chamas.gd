extends FireDemo
## Lança-chamas: o jato é um AnyFire com a forma JET (gotas de combustível que voam e queimam no
## caminho). Quem acende os alvos é o próprio gás simulado: cada um tem um AnyFireBurnable e o
## fogo do jato tem `ignites` alto. Não há raio nem script de dano aqui, só mira e gatilho.

## Alvos que o modo --auto varre, na ordem.
@export var sweep: Array[NodePath] = []

@onready var gun: Node3D = $Lanca
@onready var fire: AnyFire = $Lanca/Flamethrower/Fire

var firing := false
var _aim := Vector3(0, 1, -6)


func _demo_hints() -> Array:
	return [["Mouse", "aim"], ["Hold click", "fire"], ["Right drag", "orbit"], ["Scroll", "zoom"], ["R", "restart"]]


func _demo_status() -> String:
	var burning := 0
	for b: AnyFireBurnable in AnyFireServer.get_instance(self).burnables():
		if b.is_burning():
			burning += 1
	return tr("%d on fire") % burning if burning > 0 else ""


func _demo_ready() -> void:
	AnyFireServer.max_volumes = 8
	many_fires = true
	fire.emitting = false
	make_clickable($Objetos)


func _unhandled_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb != null and mb.button_index == MOUSE_BUTTON_LEFT:
		firing = mb.pressed


func _demo_key(key: Key) -> bool:
	match key:
		KEY_R:
			get_tree().reload_current_scene.call_deferred()
		KEY_SPACE:
			firing = not firing
		_:
			return false
	return true


func _demo_process(delta: float) -> void:
	if auto and not sweep.is_empty():
		var turn := clock / 2.6
		firing = clock > 0.8 and int(turn) < sweep.size() * 2
		var b := burnable_of(get_node(sweep[int(turn) % sweep.size()]))
		_aim = b.world_aabb().get_center() + Vector3(sin(clock * 2.1) * 0.25, sin(clock * 3.3) * 0.2, 0)
	else:
		var hit := pick()
		if not hit.is_empty():
			_aim = hit.position
	var to := _aim - gun.global_position
	if to.length() > 0.3:
		var goal := Basis.looking_at(to.normalized(), Vector3.UP)
		gun.basis = gun.basis.orthonormalized().slerp(goal, 1.0 - exp(-9.0 * delta))
	fire.emitting = firing
