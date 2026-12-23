extends Control
## Menu inicial: escolhe a cena, o idioma e a qualidade. Setas ou mouse; Enter abre; Esc sai.
##
## Com argumentos de linha de comando (depois de `--`) o menu nem aparece: `--cena=<id>` abre
## a cena pedida e, sem --cena, os argumentos são os da cena do dragão (os comandos antigos do
## projeto continuam valendo). `--menu` força o menu.

const GAP := 14.0
const ROWS := 3
## Última cena aberta: ao voltar com Esc, o foco volta para ela.
static var last := 0

var _cards: Array[Button] = []
var _languages: Array[Button] = []
var _qualities: Array[Button] = []

@onready var _scroll: ScrollContainer = $Rolagem
@onready var _grid: GridContainer = %Grid
@onready var _side: VBoxContainer = %Side
@onready var _keys: HBoxContainer = %Keys
@onready var _fire: AnyFire = %Fogo
@onready var _camera: Camera3D = %Camera


func _ready() -> void:
	var args := SceneCatalog.args()
	Idioma.ensure()
	if not FireConfig.scene_chosen and not args.is_empty() and not args.has("menu"):
		FireConfig.scene_chosen = true
		var s := SceneCatalog.find(str(args.get("cena", "dragao")))
		if not s.is_empty():
			get_tree().change_scene_to_file.call_deferred(s.path)
			return
		var ids := SceneCatalog.SCENES.map(func(c: Dictionary) -> String: return c.id)
		push_warning("--cena: cena desconhecida: %s. Valem: %s" % [args.cena, ", ".join(ids)])
	FireConfig.scene_chosen = true
	Janela.fit(get_window())
	EntradaSimulada.start(self, args)
	var refresh := DisplayServer.screen_get_refresh_rate()
	Engine.max_fps = roundi(refresh) if refresh > 1.0 else 60
	get_viewport().screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA
	for s in SceneCatalog.SCENES:
		var card := _card(s, _cards.size())
		_grid.add_child(card)
		_cards.append(card)
	_build_side()
	for h: Array in [["← ↑ ↓ →", "choose"], ["Enter", "open"], ["F11", "full screen"], ["Esc", "quit"]]:
		_keys.add_child(Estilo.hint(h[0], h[1]))
	_scroll.resized.connect(_fit_cards)
	_fit_cards()
	_cards[last].grab_focus()
	if args.has("shot"):
		await get_tree().create_timer(float(args.get("shot-after", "4"))).timeout
		get_viewport().get_texture().get_image().save_png(args.shot)
		if args.has("quit-after-shot"):
			get_tree().quit()


## Três fileiras cabem na tela sem rolar; quem cede é a altura da foto.
func _fit_cards() -> void:
	var h := clampf(floorf((_scroll.size.y - GAP * (ROWS - 1) - 10.0) / ROWS), 150.0, 260.0)
	for c in _cards:
		c.custom_minimum_size.y = h


func _card(s: Dictionary, index: int) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(200, 150)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.clip_contents = true
	b.add_theme_stylebox_override("normal", Estilo.box(Color(0.03, 0.03, 0.038, 0.92), Color(1, 1, 1, 0.16), 8))
	b.add_theme_stylebox_override("hover", Estilo.box(Color(0.1, 0.055, 0.03, 0.96), Estilo.EMBER, 8))
	b.add_theme_stylebox_override("pressed", Estilo.box(Color(0.16, 0.08, 0.03, 0.98), Estilo.EMBER, 8))
	var f := Estilo.box(Color(0, 0, 0, 0), Estilo.EMBER, 8)
	f.set_border_width_all(3)
	f.draw_center = false
	b.add_theme_stylebox_override("focus", f)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 3
	box.offset_right = -3
	box.offset_top = 3
	box.offset_bottom = -7
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 4)
	b.add_child(box)
	# a moldura recorta os cantos de cima da foto, para ela caber na borda arredondada
	var frame := Panel.new()
	var shape := StyleBoxFlat.new()
	shape.corner_radius_top_left = 5
	shape.corner_radius_top_right = 5
	frame.add_theme_stylebox_override("panel", shape)
	frame.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(frame)
	var pic := TextureRect.new()
	pic.texture = SceneCatalog.thumb(s.id)
	pic.set_anchors_preset(Control.PRESET_FULL_RECT)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(pic)
	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 11)
	pad.add_theme_constant_override("margin_right", 7)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(pad)
	var words := VBoxContainer.new()
	words.add_theme_constant_override("separation", 0)
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_child(words)
	words.add_child(Estilo.label(s.title, 20, Estilo.TEXT, Estilo.sans(700)))
	var t := Estilo.label(s.text, 16, Estilo.DIM)
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	t.max_lines_visible = 2
	t.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	t.add_theme_constant_override("line_spacing", -2)
	# duas linhas sempre: as fotos ficam da mesma altura
	t.custom_minimum_size = Vector2(0, 46)
	words.add_child(t)
	b.pressed.connect(func() -> void:
		last = index
		get_tree().change_scene_to_file.call_deferred(s.path))
	# passar o mouse também muda o foco: um destaque só na tela
	b.mouse_entered.connect(b.grab_focus)
	b.focus_entered.connect(func() -> void: last = index)
	return b


func _build_side() -> void:
	var p := Estilo.panel(true, Vector2(16, 14))
	_side.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	p.add_child(v)
	v.add_child(Estilo.label("Language", 18, Estilo.EMBER, Estilo.sans(700)))
	for l: Array in Idioma.LOCALES:
		var b := _choice(v, l[1])
		b.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		b.pressed.connect(func() -> void:
			Idioma.choose(l[0])
			_paint())
		_languages.append(b)
	var gap := Control.new()
	gap.custom_minimum_size.y = 6
	v.add_child(gap)
	v.add_child(Estilo.label("Fire quality", 18, Estilo.EMBER, Estilo.sans(700)))
	var two := GridContainer.new()
	two.columns = 2
	two.add_theme_constant_override("h_separation", 8)
	two.add_theme_constant_override("v_separation", 8)
	v.add_child(two)
	for i in FireDemo.QUALITY.size():
		var b := _choice(two, FireDemo.QUALITY[i])
		b.pressed.connect(func() -> void:
			AnyFireServer.quality = i as AnyFireServer.Quality
			_fire.restart()
			_paint())
		_qualities.append(b)
	_paint()


func _choice(parent: Control, text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	parent.add_child(b)
	return b


func _paint() -> void:
	for i in _languages.size():
		Estilo.paint_choice(_languages[i], Idioma.LOCALES[i][0] == Idioma.current())
	for i in _qualities.size():
		Estilo.paint_choice(_qualities[i], i == AnyFireServer.quality)


func _process(_delta: float) -> void:
	# a tocha do fundo segue o cursor com atraso: a chama do menu também é simulada
	var size_ := get_viewport_rect().size
	var m := get_viewport().get_mouse_position() / size_ - Vector2(0.5, 0.5)
	var hand := _fire.get_parent() as Node3D
	var half := _camera.position.z * tan(deg_to_rad(_camera.fov * 0.5)) * size_.x / maxf(size_.y, 1.0)
	# no meio da coluna da direita
	var goal := half * (1.0 - 2.0 * 174.0 / size_.x) + clampf(m.x, -0.5, 0.5) * 0.16
	var before := hand.position.x
	hand.position.x = lerpf(hand.position.x, goal, 0.07)
	hand.rotation.z = lerpf(hand.rotation.z, clampf((before - hand.position.x) * 14.0, -0.5, 0.5), 0.12)


func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k.pressed and k.physical_keycode == KEY_ESCAPE:
		get_tree().quit()
	elif k.pressed and k.physical_keycode == KEY_F11:
		Janela.toggle_fullscreen(get_window())
