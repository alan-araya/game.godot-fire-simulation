class_name DemoHud
extends Control
## Interface das cenas do AnyFire: título e situação à esquerda, custo do fogo à direita e os
## atalhos embaixo. Os textos chegam em inglês e os Label traduzem sozinhos (ver Idioma).

const MARGIN := 24.0
## segundos com o texto de explicação na tela
const READ_TIME := 11.0
## largura máxima do texto
const WIDTH := 470.0
## espaço entre duas teclas da barra e dela até a borda
const GAP := 19.0
const PAD := 16.0

var _fps: Label
var _stats: Label
var _status: Label
var _body: Label
var _keys: HFlowContainer
var _age := 0.0


func _init() -> void:
	name = "DemoHud"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func setup(title: String, text: String, hints: Array) -> void:
	# dentro de um contêiner o painel encolhe sozinho quando o texto muda
	var corner := MarginContainer.new()
	corner.set_anchors_preset(Control.PRESET_FULL_RECT)
	corner.offset_left = MARGIN
	corner.offset_top = MARGIN
	corner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(corner)
	var left := Estilo.panel(true)
	left.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	left.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	corner.add_child(left)
	var words := VBoxContainer.new()
	words.add_theme_constant_override("separation", 4)
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(words)
	var head := Estilo.label(title, Estilo.TITLE, Estilo.TEXT, Estilo.serif())
	head.uppercase = true
	words.add_child(head)
	var body := Estilo.label(text, Estilo.BODY, Estilo.DIM)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(WIDTH, 0)
	words.add_child(body)
	_body = body
	_status = Estilo.label("", Estilo.STATUS, Estilo.EMBER, Estilo.sans(700))
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.visible = false
	words.add_child(_status)

	var right := Estilo.panel(false, Vector2(16, 8))
	right.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	right.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	right.offset_right = -MARGIN
	right.offset_top = MARGIN
	add_child(right)
	var numbers := VBoxContainer.new()
	numbers.add_theme_constant_override("separation", 0)
	numbers.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right.add_child(numbers)
	_fps = Estilo.label("", 26, Estilo.EMBER, Estilo.sans(700))
	_fps.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	numbers.add_child(_fps)
	_stats = Estilo.label("", Estilo.SMALL, Estilo.TEXT)
	_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	numbers.add_child(_stats)

	var foot := MarginContainer.new()
	foot.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	foot.grow_vertical = Control.GROW_DIRECTION_BEGIN
	foot.offset_left = MARGIN
	foot.offset_right = -MARGIN
	foot.offset_bottom = -MARGIN * 0.75
	foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(foot)
	var bar := Estilo.panel(false, Vector2(PAD, 9))
	bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	foot.add_child(bar)
	_keys = HFlowContainer.new()
	_keys.alignment = FlowContainer.ALIGNMENT_CENTER
	_keys.add_theme_constant_override("h_separation", int(GAP))
	_keys.add_theme_constant_override("v_separation", 7)
	_keys.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(_keys)
	for h: Array in hints:
		_keys.add_child(Estilo.hint(h[0], h[1]))
	resized.connect(_fit_keys)
	_fit_keys.call_deferred()


## A barra só ocupa o que precisa. Se não cabe numa linha, divide as teclas por igual, em vez de
## deixar uma sozinha embaixo.
func _fit_keys() -> void:
	var widths: Array[float] = []
	var total := 0.0
	for c: Control in _keys.get_children():
		widths.append(c.get_combined_minimum_size().x)
		total += widths[-1] + GAP
	var room := size.x - (MARGIN + PAD) * 2.0
	var lines := _lines(widths, room)
	var wide := total / lines
	while wide < room and _lines(widths, wide) > lines:
		wide += 8.0
	_keys.custom_minimum_size.x = minf(wide, room)


func _lines(widths: Array[float], room: float) -> int:
	var n := 1
	var x := 0.0
	for w in widths:
		if x > 0.0 and x + w > room:
			n += 1
			x = 0.0
		x += w + GAP
	return n


## A explicação fica o tempo de ler e sai da frente do fogo; o título e a situação continuam.
func _process(delta: float) -> void:
	_age += delta
	if _body != null and _age > READ_TIME:
		_body.modulate.a = 1.0 - clampf((_age - READ_TIME) / 0.6, 0.0, 1.0)
		if _age > READ_TIME + 0.6:
			_body.visible = false
			_body = null


func set_stats(fps: int, text: String) -> void:
	_fps.text = "%d fps" % fps
	_stats.text = text


func set_status(text: String) -> void:
	if text == _status.text:
		return
	_status.text = text
	_status.visible = text != ""
	var font := _status.get_theme_font("font")
	var wide := font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, Estilo.STATUS).x
	_status.custom_minimum_size.x = minf(ceilf(wide) + 10.0, WIDTH)
