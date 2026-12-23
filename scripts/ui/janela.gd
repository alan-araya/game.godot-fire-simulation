class_name Janela
extends CanvasLayer
## A janela das cenas: tamanho na partida, tamanho da letra, resolução do 3D, tela cheia (F11) e um
## aviso quando a imagem congela. Cada cena chama Janela.fit() ao abrir.
##
## As travadas: em notebook com duas placas, a imagem da placa dedicada passa pela composição do
## Windows para chegar à tela do próprio notebook. Na máquina de referência (RTX 4060 + Intel) isso
## congela qualquer cena em janela por 0,2 a 0,5 s, umas dez vezes em 15 s, até uma cena vazia
## (tools/hitch_probe.gd). Num monitor externo ou em tela cheia exclusiva não acontece.

## Tamanho da janela no project.godot.
const BASE := Vector2(1600, 900)
## Pixels de 3D acima dos quais a cena passa a ser ampliada em vez de desenhada inteira.
const MAX_PIXELS := 2.1e6
## O mesmo para o dragão e o corredor: 1600×900, onde o `inferno` foi ajustado (com mais pixels
## ele cai de 60 para 45 a 55 fps e o fogo anda em câmera lenta).
const LAB_PIXELS := 1.44e6

static var _watcher: Janela

var _last := 0
var _clock := 0.0
var _quiet := 3.0
var _typical := 16.0
var _scene: Node
var _frozen: Array[float] = []
var _told := false
var _notice: Control
var _notice_left := 0.0


## A letra cresce com a janela (stretch canvas_items no project.godot). Com o Windows a 150%, uma
## janela de 1600×900 aparece um terço menor do que deveria (nos monitores externos também), e a
## letra vai junto: na partida a janela cresce com a escala da tela e a letra completa o resto.
## `pixels_3d`: em janela maior que isso o 3D é desenhado menor e ampliado (a letra não).
static func fit(window: Window, pixels_3d := MAX_PIXELS) -> void:
	window.set_meta("pixels_3d", pixels_3d)
	if not window.has_meta("fit"):
		window.set_meta("fit", true)
		window.size_changed.connect(_limit.bind(window))
		if _saved_fullscreen() and not _asked(["shot", "profile", "quit-after", "window", "input"]):
			toggle_fullscreen(window)
		else:
			_grow(window)
		_watcher = Janela.new()
		_watcher.name = "Janela"
		window.add_child.call_deferred(_watcher)
	_limit(window)


## Tela cheia exclusiva, não a comum: é a que não trava (veja o topo do arquivo). A escolha vale
## também para a próxima vez que o projeto abrir.
static func toggle_fullscreen(window: Window) -> void:
	if Engine.is_embedded_in_editor():
		return
	window.mode = Window.MODE_WINDOWED if is_fullscreen(window) else Window.MODE_EXCLUSIVE_FULLSCREEN
	if not _asked(["input"]):
		var cfg := ConfigFile.new()
		cfg.load(Idioma.FILE)
		cfg.set_value("ui", "fullscreen", is_fullscreen(window))
		cfg.save(Idioma.FILE)


## O quadro em curso demorou por um motivo conhecido (uma foto): não conta como travada.
static func forgive_frame() -> void:
	if is_instance_valid(_watcher):
		_watcher._last = 0


static func is_fullscreen(window: Window) -> bool:
	return window.mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]


## Quanto o sistema amplia a interface nesta tela (1,5 = 150%).
static func screen_scale(window: Window) -> float:
	if DisplayServer.get_name() == "headless":
		return 1.0
	if OS.get_name() == "Windows":
		return DisplayServer.screen_get_dpi(window.current_screen) / 96.0
	return DisplayServer.screen_get_scale(window.current_screen)


static func _saved_fullscreen() -> bool:
	var cfg := ConfigFile.new()
	return cfg.load(Idioma.FILE) == OK and bool(cfg.get_value("ui", "fullscreen", false)) and not Engine.is_embedded_in_editor()


## Algum destes argumentos (ou um que comece assim) veio na linha de comando?
static func _asked(names: Array[String]) -> bool:
	for a in OS.get_cmdline_user_args():
		for n in names:
			if a.begins_with("--" + n):
				return true
	return false


## Só na partida e só se ninguém pediu outro tamanho. Medição e foto ficam no tamanho pedido.
static func _grow(window: Window) -> void:
	var k := screen_scale(window)
	if k < 1.1 or window.mode != Window.MODE_WINDOWED or window.size != Vector2i(BASE) or Engine.is_embedded_in_editor() or OS.has_feature("movie"):
		return
	if _asked(["shot", "profile", "quit-after", "window"]):
		return
	var room := Vector2(DisplayServer.screen_get_usable_rect(window.current_screen).size) * 0.88
	k = minf(k, minf(room.x / BASE.x, room.y / BASE.y))
	if k > 1.0:
		window.size = Vector2i(BASE * k)
		window.move_to_center()


static func _limit(window: Window) -> void:
	var px := float(window.size.x) * float(window.size.y)
	var stretch := minf(window.size.x / BASE.x, window.size.y / BASE.y)
	window.content_scale_factor = clampf(screen_scale(window) / maxf(stretch, 0.1), 1.0, 1.25)
	var most := float(window.get_meta("pixels_3d", MAX_PIXELS))
	var over := px > most * 1.05
	# bilinear, não FSR: o fogo é desenhado em quartetos de pixels e a nitidez do FSR vira um xadrez
	window.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	window.scaling_3d_scale = clampf(sqrt(most / px), 0.5, 1.0) if over else 1.0


# ---- aviso de travada --------------------------------------------------------------------------

func _init() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS


## Quatro quadros de mais de 0,18 s em 12 s, com os outros rápidos: é a tela que trava, não a cena
## que pesa. Os 3 s depois de cada troca de cena não contam (o Godot compila shaders ali).
func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	var s := (now - _last) / 1e6 if _last > 0 else 0.0
	_last = now
	_clock += s
	if _notice != null:
		_notice_left -= s
		if _notice_left <= 0.0 or is_fullscreen(get_window()):
			_notice.queue_free()
			_notice = null
	if get_tree().current_scene != _scene:
		_scene = get_tree().current_scene
		_quiet = 3.0
		_frozen.clear()
	_quiet -= s
	if _told or _quiet > 0.0 or is_fullscreen(get_window()) or Engine.is_embedded_in_editor() or not get_window().has_focus():
		return
	if s > 0.18 and _typical < 0.04:
		_frozen.append(_clock)
	else:
		_typical = lerpf(_typical, s, 0.05)
	while not _frozen.is_empty() and _clock - _frozen[0] > 12.0:
		_frozen.pop_front()
	if _frozen.size() >= 4:
		_told = true
		_tell()


func _tell() -> void:
	_notice = CenterContainer.new()
	_notice.set_anchors_preset(Control.PRESET_FULL_RECT)
	_notice.anchor_bottom = 0.6
	_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_notice)
	var p := Estilo.panel(true, Vector2(22, 14))
	_notice.add_child(p)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(row)
	row.add_child(Estilo.label("The window is freezing on this display.", Estilo.STATUS, Estilo.TEXT, Estilo.sans(600)))
	row.add_child(Estilo.key_cap("F11"))
	row.add_child(Estilo.label("full screen usually fixes it", Estilo.STATUS, Estilo.TEXT, Estilo.sans(600)))
	_notice_left = 12.0
