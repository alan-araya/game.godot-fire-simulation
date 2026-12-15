class_name FreeCamera
extends Camera3D
## Câmera livre (a do corredor): anda como num jogo em primeira pessoa, voando.
##
##   W A S D (ou as setas)   frente, esquerda, trás, direita (na direção para onde olha)
##   E / Q                   sobe / desce
##   Shift                   corre · Ctrl anda devagar
##   segurar um botão do mouse e mover   olha em volta (o cursor some enquanto segura)
##   roda do mouse           muda a velocidade
##
## Com `cinematic`, segue `cinematic_path` (tecla C); qualquer tecla de andar ou clique devolve o
## controle. `bounds` prende a câmera num volume (o corredor por dentro, sem atravessar parede).

signal user_moved

## velocidade de caminhada (m/s); a roda do mouse multiplica por 1,25
@export var speed := 1.4
@export var min_speed := 0.15
@export var max_speed := 12.0
@export var run_multiplier := 3.0
@export var slow_multiplier := 0.25
## radianos por pixel de mouse
@export var mouse_sensitivity := 0.0022
## quão rápido a velocidade chega na desejada (1/s): dá a inércia leve do movimento
@export var acceleration := 10.0
## prende a posição dentro de `bounds`
@export var confine := false
@export var bounds := AABB(Vector3(-50, -1, -50), Vector3(100, 50, 100))

var cinematic := false
## Trajeto da câmera cinema: recebe o tempo e devolve [posição, alvo].
var cinematic_path: Callable

var _yaw := 0.0
var _pitch := 0.0
var _velocity := Vector3.ZERO
var _looking := false


func _ready() -> void:
	_from_basis()


func _exit_tree() -> void:
	if _looking:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Coloca a câmera numa posição olhando para um alvo, sem animação.
func place(position_world: Vector3, look_target: Vector3) -> void:
	look_at_from_position(position_world, look_target, Vector3.UP)
	_from_basis()
	_velocity = Vector3.ZERO


func _from_basis() -> void:
	var f := -global_basis.z
	_yaw = atan2(-f.x, -f.z)
	_pitch = asin(clampf(f.y, -1.0, 1.0))


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE:
				var held := Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) \
					or Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE)
				_set_looking(mb.pressed or held)
				if mb.pressed:
					_interrupt()
			MOUSE_BUTTON_WHEEL_UP:
				if mb.pressed:
					speed = minf(max_speed, speed * 1.25)
			MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed:
					speed = maxf(min_speed, speed / 1.25)
	elif event is InputEventMouseMotion and _looking:
		var mm := event as InputEventMouseMotion
		_yaw -= mm.relative.x * mouse_sensitivity
		_pitch = clampf(_pitch - mm.relative.y * mouse_sensitivity, -1.5, 1.5)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_set_looking(false)


func _set_looking(on: bool) -> void:
	if on == _looking:
		return
	_looking = on
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if on else Input.MOUSE_MODE_VISIBLE


func _interrupt() -> void:
	if cinematic:
		cinematic = false
		_from_basis()
	user_moved.emit()


static func _key(a: Key, b: Key) -> float:
	return 1.0 if Input.is_physical_key_pressed(a) or Input.is_physical_key_pressed(b) else 0.0


## Chamar uma vez por frame (a cena controla a ordem). `time` é o tempo da simulação.
func update(delta: float, time: float) -> void:
	# (o Godot solta as teclas quando a janela perde o foco)
	var move := Vector3.ZERO
	move.x = _key(KEY_D, KEY_RIGHT) - _key(KEY_A, KEY_LEFT)
	move.z = _key(KEY_S, KEY_DOWN) - _key(KEY_W, KEY_UP)
	move.y = _key(KEY_E, KEY_PAGEUP) - _key(KEY_Q, KEY_PAGEDOWN)
	if cinematic and (move != Vector3.ZERO or _looking):
		_interrupt()

	if cinematic and cinematic_path.is_valid():
		var shot: Array = cinematic_path.call(time)
		look_at_from_position(shot[0], shot[1], Vector3.UP)
		_from_basis()
		_velocity = Vector3.ZERO
		return

	var look := Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, _pitch)
	# frente e lado seguem o olhar (voa para onde olha); E/Q sobem e descem na vertical
	var dir := look * Vector3(move.x, 0.0, move.z) + Vector3.UP * move.y
	if dir.length_squared() > 1.0:
		dir = dir.normalized()
	var s := speed
	if Input.is_physical_key_pressed(KEY_SHIFT):
		s *= run_multiplier
	if Input.is_physical_key_pressed(KEY_CTRL):
		s *= slow_multiplier
	_velocity = _velocity.lerp(dir * s, 1.0 - exp(-delta * acceleration))
	var p := global_position + _velocity * delta
	if confine:
		var clamped := p.clamp(bounds.position, bounds.end)
		# encostou na parede: a velocidade naquele eixo acaba
		_velocity *= Vector3(float(clamped.x == p.x), float(clamped.y == p.y), float(clamped.z == p.z))
		p = clamped
	global_transform = Transform3D(look, p)
