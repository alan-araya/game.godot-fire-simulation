extends FireDemo
## A tocha na mão: segue o mouse como um objeto com peso. A mesma tocha em 3D (volume) e em 2D
## (cartão que encara a câmera), lado a lado ou uma de cada vez.

enum Ver { VOLUME, CARTAO, DUAS }

@onready var hands: Array[Node3D] = [$Mao3D, $Mao2D]

var ver := Ver.DUAS
var _pos: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _vel: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _goal := Vector3(0, 1.25, 0)
var _idle := 0.0


func _demo_hints() -> Array:
	return [["Mouse", "swing the torch"], ["Drag", "orbit"], ["1 2 3", "3D, 2D, both"], ["F", "show the 2D card"], ["Space", "put out / light"]]


func _demo_ready() -> void:
	(hands[0].get_node("Tocha/Fire") as AnyFire).mode = AnyFire.Mode.VOLUME
	(hands[1].get_node("Tocha/Fire") as AnyFire).mode = AnyFire.Mode.CARD
	AnyFireServer.show_cards = args.has("cartao")
	_set_view([Ver.DUAS, Ver.VOLUME, Ver.CARTAO][int(args.get("ver", "0"))])
	_idle = 99.0 if auto else 0.0


func _exit_tree() -> void:
	AnyFireServer.show_cards = false
	super()


func _set_view(v: Ver) -> void:
	ver = v
	hands[0].visible = v != Ver.CARTAO
	hands[1].visible = v != Ver.VOLUME
	for i in 2:
		_pos[i] = _target(i)


func _demo_status() -> String:
	return {Ver.VOLUME: tr("3D volume"), Ver.CARTAO: tr("2D card"), Ver.DUAS: tr("left: 3D volume · right: 2D card")}[ver]


func _target(i: int) -> Vector3:
	var right := camera.global_basis.x
	right.y = 0.0
	return _goal + right.normalized() * ((i * 2 - 1) * 0.52 if ver == Ver.DUAS else 0.0)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and not auto:
		var mm := event as InputEventMouseMotion
		if mm.button_mask == 0:
			_idle = 0.0
			var plane := Plane(-camera.global_basis.z, camera.target)
			var hit: Variant = plane.intersects_ray(camera.project_ray_origin(mm.position), camera.project_ray_normal(mm.position))
			if hit != null:
				_goal = (hit as Vector3).clamp(Vector3(-1.2, 0.5, -1.2), Vector3(1.2, 2.0, 1.2))


func _demo_key(key: Key) -> bool:
	match key:
		KEY_1:
			_set_view(Ver.VOLUME)
		KEY_2:
			_set_view(Ver.CARTAO)
		KEY_3:
			_set_view(Ver.DUAS)
		KEY_F:
			AnyFireServer.show_cards = not AnyFireServer.show_cards
		KEY_SPACE:
			for h in hands:
				var f := h.get_node("Tocha/Fire") as AnyFire
				f.emitting = not f.emitting
		_:
			return false
	return true


func _demo_process(delta: float) -> void:
	_idle += delta
	if _idle > 4.0:
		# ninguém mexe: a tocha passeia sozinha, com paradas
		var t := clock * 0.9
		var lively := smoothstep(-0.2, 0.5, sin(clock * 0.45))
		_goal = Vector3(sin(t * 2.6) * 0.3 * lively, 1.22 + sin(t * 1.7) * 0.12 * lively, cos(t * 1.9) * 0.14 * lively)
	var dt := minf(delta, 0.033)
	for i in 2:
		# mola amortecida: a mão atrasa, passa um pouco e volta
		_vel[i] += ((_target(i) - _pos[i]) * 140.0 - _vel[i] * 17.0) * dt
		_pos[i] += _vel[i] * dt
		hands[i].global_position = _pos[i]
		var right := camera.global_basis.x
		var lean := clampf(_vel[i].dot(right) * 0.16, -0.6, 0.6)
		var axis := -camera.global_basis.z
		axis.y = 0.0
		var goal := Basis(axis.normalized(), lean)
		hands[i].basis = hands[i].basis.orthonormalized().slerp(goal, 1.0 - exp(-10.0 * dt))
