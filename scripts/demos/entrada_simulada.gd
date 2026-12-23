class_name EntradaSimulada
extends Node
## Mouse e teclado de mentira para testar as cenas pela linha de comando. Os eventos entram por
## Input.parse_input_event, então passam pela interface e pelos _unhandled_input como os de
## verdade. O nó fica na raiz da árvore: continua valendo quando a cena troca.
##
##   --input="1:move:800,450; 1.2:down; 3:up; 3.5:key:Tab; 6:shot:C:/tmp/a.png; 7:quit"
##
## Posições em pixels da janela ou, até 1, em fração dela (0.5,0.5 é o centro).
## Ações: move:x,y · drag:x,y,s (leva o mouse até lá em s segundos) · down · sdown · up · rdown · rup ·
## click[:x,y] · rclick:x,y · sclick:x,y (com Shift) · wheel:n (n > 0 aproxima) · key:Nome ·
## shot:<png> · say:<texto> (imprime com a cena atual) · quit

static var _instance: EntradaSimulada

var _queue: Array = []
var _clock := 0.0
var _at := Vector2(800, 450)
var _mask := 0
var _from := Vector2.ZERO
var _to := Vector2.ZERO
var _t := 1.0
var _span := 0.0


## Cria o roteiro na primeira chamada (as cenas chamam ao abrir; as seguintes não fazem nada).
static func start(from: Node, args: Dictionary) -> void:
	if not args.has("input") or is_instance_valid(_instance):
		return
	_instance = EntradaSimulada.new()
	_instance.name = "EntradaSimulada"
	for raw in str(args.input).split(";", false):
		var p := raw.strip_edges().split(":", true, 2)
		if p.size() >= 2:
			_instance._queue.append([float(p[0]), p[1], p[2] if p.size() > 2 else ""])
	from.get_tree().root.add_child.call_deferred(_instance)


func _process(delta: float) -> void:
	_clock += delta
	if _t < 1.0:
		_t = minf(_t + delta / maxf(_span, 0.001), 1.0)
		_move(_from.lerp(_to, _t))
	while not _queue.is_empty() and _clock >= _queue[0][0]:
		var e: Array = _queue.pop_front()
		_run(e[1], e[2])


func _point(text: String) -> Vector2:
	var c := text.split_floats(",")
	if c.size() < 2:
		return _at
	var at := Vector2(c[0], c[1])
	# até 1 é fração da janela: o mesmo roteiro vale em qualquer tamanho
	return at * Vector2(get_window().size) if at.x <= 1.0 and at.y <= 1.0 else at


func _run(action: String, value: String) -> void:
	match action:
		"move":
			_move(_point(value))
		"drag":
			var c := value.split_floats(",")
			_from = _at
			_to = _point(value)
			_span = c[2] if c.size() > 2 else 0.5
			_t = 0.0
		"down", "sdown":
			_button(MOUSE_BUTTON_LEFT, true, action == "sdown")
		"up":
			_button(MOUSE_BUTTON_LEFT, false)
		"rdown":
			_button(MOUSE_BUTTON_RIGHT, true)
		"rup":
			_button(MOUSE_BUTTON_RIGHT, false)
		"click", "sclick", "rclick":
			if value != "":
				_move(_point(value))
			var b := MOUSE_BUTTON_RIGHT if action == "rclick" else MOUSE_BUTTON_LEFT
			_button(b, true, action == "sclick")
			_button(b, false, action == "sclick")
		"wheel":
			for i in absi(int(value)):
				var w := MOUSE_BUTTON_WHEEL_UP if int(value) > 0 else MOUSE_BUTTON_WHEEL_DOWN
				_button(w, true)
				_button(w, false)
		"key":
			for on in [true, false]:
				var k := InputEventKey.new()
				k.physical_keycode = OS.find_keycode_from_string(value)
				k.keycode = k.physical_keycode
				k.pressed = on
				Input.parse_input_event(k)
		"shot":
			await RenderingServer.frame_post_draw
			var err := get_viewport().get_texture().get_image().save_png(value)
			Janela.forgive_frame()
			print("SHOT %s %s" % [value, "" if err == OK else "ERROR %d" % err])
		"say":
			var s := get_tree().current_scene
			print("SAY t=%.1f %s · cena %s" % [_clock, value, s.scene_file_path if s != null else "(nenhuma)"])
		"quit":
			get_tree().quit()
		_:
			push_error("--input: ação desconhecida: " + action)


func _move(at: Vector2) -> void:
	var m := InputEventMouseMotion.new()
	m.position = at
	m.global_position = at
	m.relative = at - _at
	m.button_mask = _mask
	_at = at
	Input.parse_input_event(m)


func _button(button: MouseButton, on: bool, shift := false) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = button
	e.pressed = on
	e.position = _at
	e.global_position = _at
	e.shift_pressed = shift
	var bit := 1 << (button - 1)
	_mask = (_mask | bit) if on and button < MOUSE_BUTTON_WHEEL_UP else (_mask & ~bit)
	e.button_mask = _mask
	Input.parse_input_event(e)
