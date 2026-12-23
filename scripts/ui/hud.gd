class_name Hud
extends Control
## HUD das cenas do laboratório (dragão e corredor): título, estatísticas (fps, passos/s, grade,
## GPU, presets), barra do alvo, calor por parte, atalhos e a tela de abertura. Tudo montado em
## código com as peças de Estilo; os textos estão em inglês e são a chave da tradução (Idioma).

signal quality_selected(preset: String)

## cor de cada faixa de BurnablePart.HeatState (frio → em chamas)
const PART_COLORS: Array[Color] = [Color("a5e88c"), Color("e4eb84"), Color("ffd24a"), Color("ff9238"), Color("ff5a44"), Color("ff7a3a")]
const MARGIN := 24.0

var panel: TunablesPanel
## "dragao" ou "corredor": muda o título e os atalhos (definir antes de entrar na árvore)
var scene := "dragao"

var _fps: Label
var _stats: Label
var _grid_text := ""
var _rock_value: Label
var _rock_name: Label
var _done_title: Label
var _bar_fill: TextureRect
var _done: Control
var _fire_key: PanelContainer
var _parts_panel: PanelContainer
var _parts_grid: GridContainer
var _part_cells: Array[Label] = []
var _boot: ColorRect
var _hideable: Control


func _init() -> void:
	name = "HudRoot"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func setup(quality: Dictionary, grid: Vector3i, cells: int, gpu_name: String) -> void:
	_hideable = Control.new()
	_hideable.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hideable.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hideable)
	var title := str(SceneCatalog.find(scene).get("title", "AnyFire"))
	_build_title(title)
	_build_stats(quality, grid, cells, gpu_name)
	_build_foot()
	_build_parts()
	_build_done()
	panel = TunablesPanel.new()
	add_child(panel)
	_build_boot(title)


func _column(parent: Control, separation := 2) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", separation)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(v)
	return v


func _build_title(title: String) -> void:
	var p := Estilo.panel(true)
	p.position = Vector2(MARGIN, MARGIN)
	_hideable.add_child(p)
	var v := _column(p)
	var head := Estilo.label(title, Estilo.TITLE, Estilo.TEXT, Estilo.serif())
	head.uppercase = true
	v.add_child(head)
	v.add_child(Estilo.label("3D fluid simulation in compute shaders", Estilo.BODY, Estilo.DIM))


func _build_stats(quality: Dictionary, grid: Vector3i, cells: int, gpu_name: String) -> void:
	var p := Estilo.panel(false, Vector2(16, 8))
	p.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	p.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	p.offset_right = -MARGIN
	p.offset_top = MARGIN
	_hideable.add_child(p)
	var v := _column(p, 0)
	_fps = Estilo.label("", 26, Estilo.EMBER, Estilo.sans(700))
	_stats = Estilo.label("", Estilo.SMALL)
	var gpu := Estilo.label(gpu_name, Estilo.SMALL)
	for l: Label in [_fps, _stats, gpu]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		v.add_child(l)
	_grid_text = "%d×%d×%d · %s M" % [grid.x, grid.y, grid.z, Idioma.num(cells / 1e6)]

	var links := HBoxContainer.new()
	links.alignment = BoxContainer.ALIGNMENT_END
	links.add_theme_constant_override("separation", 4)
	v.add_child(links)
	var word := Estilo.label("quality", Estilo.SMALL, Estilo.DIM)
	links.add_child(word)
	for preset in FireConfig.ORDER:
		var b := Button.new()
		b.text = preset
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var active: bool = preset == quality.name
		b.add_theme_font_override("font", Estilo.sans(700 if active else 500))
		b.add_theme_font_size_override("font_size", 15)
		b.add_theme_color_override("font_color", Color("17130f") if active else Estilo.TEXT)
		b.add_theme_color_override("font_hover_color", Color("17130f") if active else Estilo.EMBER)
		b.add_theme_color_override("font_pressed_color", Estilo.EMBER)
		var plain := StyleBoxEmpty.new()
		plain.content_margin_left = 6
		plain.content_margin_right = 6
		var lit := Estilo.box(Estilo.EMBER, Estilo.EMBER, 5, Vector2(6, 0))
		for state in ["normal", "hover", "pressed", "focus"]:
			b.add_theme_stylebox_override(state, lit if active else plain)
		b.pressed.connect(func() -> void: quality_selected.emit(preset))
		links.add_child(b)


## Embaixo: a barra do alvo e, sob ela, os atalhos (que quebram de linha em janela estreita).
func _build_foot() -> void:
	var foot := _column(_hideable, 10)
	# já está na árvore: só mudar as âncoras manteria a posição antiga (o canto de cima)
	foot.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	foot.grow_vertical = Control.GROW_DIRECTION_BEGIN
	foot.offset_top = -MARGIN * 0.75
	foot.offset_left = MARGIN
	foot.offset_right = -MARGIN
	foot.offset_bottom = -MARGIN * 0.75

	var rock_panel := Estilo.panel(false, Vector2(16, 7))
	rock_panel.custom_minimum_size = Vector2(500, 0)
	rock_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	foot.add_child(rock_panel)
	var rock := _column(rock_panel, 5)
	var row := HBoxContainer.new()
	rock.add_child(row)
	_rock_name = Estilo.label("", 18, Estilo.TEXT, Estilo.sans(700))
	_rock_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_rock_name)
	_rock_value = Estilo.label("20 °C · 100%", 18, Estilo.EMBER, Estilo.sans(700))
	row.add_child(_rock_value)
	var bar := Panel.new()
	bar.custom_minimum_size = Vector2(0, 8)
	bar.add_theme_stylebox_override("panel", Estilo.box(Color(1, 1, 1, 0.16), Color(0, 0, 0, 0), 4, Vector2.ZERO))
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rock.add_child(bar)
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	gradient.colors = PackedColorArray([Color("a02c0c"), Color("ff6a14"), Color("ffd98c")])
	var gradient_tex := GradientTexture1D.new()
	gradient_tex.gradient = gradient
	_bar_fill = TextureRect.new()
	_bar_fill.texture = gradient_tex
	_bar_fill.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_bar_fill.stretch_mode = TextureRect.STRETCH_SCALE
	_bar_fill.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bar_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(_bar_fill)

	var bar_panel := Estilo.panel(false, Vector2(16, 9))
	foot.add_child(bar_panel)
	var flow := HFlowContainer.new()
	flow.alignment = FlowContainer.ALIGNMENT_CENTER
	flow.add_theme_constant_override("h_separation", 16)
	flow.add_theme_constant_override("v_separation", 7)
	flow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar_panel.add_child(flow)
	var keys := [
		["Space", "breathe fire"], ["Drag", "orbit"], ["Scroll", "zoom"], ["C", "cinema camera"],
		["T", "next target"], ["Q E", "turn target"], ["R", "restart"], ["L", "studio light"],
		["G", "settings"], ["H", "hide"], ["Tab", "next scene"], ["Esc", "menu"]]
	if scene == "corredor":
		keys = [
			["WASD", "walk"], ["Q E", "down, up"], ["Shift", "run"], ["Hold mouse", "look"],
			["Scroll", "speed"], ["C", "cinema camera"], ["R", "light again"],
			["G", "settings"], ["H", "hide"], ["Tab", "next scene"], ["Esc", "menu"]]
	for k: Array in keys:
		var h := Estilo.hint(k[0], k[1])
		flow.add_child(h)
		if k[1] == "breathe fire":
			_fire_key = h.get_child(0) as PanelContainer


## Calor de cada parte (alvos com partes: o boneco).
func _build_parts() -> void:
	_parts_panel = Estilo.panel(true, Vector2(14, 10))
	_parts_panel.position = Vector2(MARGIN, 132)
	_parts_panel.visible = false
	_hideable.add_child(_parts_panel)
	_parts_grid = GridContainer.new()
	_parts_grid.columns = 4
	_parts_grid.add_theme_constant_override("h_separation", 16)
	_parts_grid.add_theme_constant_override("v_separation", 0)
	_parts_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_parts_panel.add_child(_parts_grid)


func _build_done() -> void:
	_done = CenterContainer.new()
	_done.set_anchors_preset(Control.PRESET_FULL_RECT)
	_done.anchor_bottom = 0.72
	_done.modulate.a = 0.0
	_done.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hideable.add_child(_done)
	var p := Estilo.panel(false, Vector2(34, 16))
	_done.add_child(p)
	var v := _column(p, 6)
	_done_title = Estilo.label("", 36, Estilo.EMBER, Estilo.serif())
	v.add_child(_done_title)
	v.add_child(Estilo.label("R lights them again · Tab changes the scene" if scene == "corredor" else "R restarts · T changes the target", Estilo.BODY))
	for l: Label in v.get_children():
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _build_boot(title: String) -> void:
	_boot = ColorRect.new()
	_boot.color = Color("050608")
	_boot.set_anchors_preset(Control.PRESET_FULL_RECT)
	_boot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_boot)
	var box := _column(_boot, 14)
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	var head := Estilo.label(title, 48, Estilo.TEXT, Estilo.serif(8))
	head.uppercase = true
	box.add_child(head)
	box.add_child(Estilo.label("Compiling the fluid shaders on the GPU…", 20, Estilo.DIM))
	for l: Label in box.get_children():
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


# ---- atualização -------------------------------------------------------------

func set_stats(fps: float, sim_rate: float) -> void:
	_fps.text = "%d fps" % roundi(fps)
	_stats.text = tr("simulation %d Hz · grid %s cells") % [roundi(sim_rate), _grid_text]


## Nome do corpo que queima e a mensagem de quando ele acaba (do BurnableMaterial).
func set_body(body_name: String, done_message: String) -> void:
	_rock_name.text = body_name
	_done_title.text = done_message


func set_body_state(left: float, peak_celsius: float) -> void:
	_bar_fill.anchor_right = clampf(left, 0.0, 1.0)
	_rock_value.text = "%d °C · %d%%" % [roundi(peak_celsius), roundi(left * 100.0)]


## Calor de cada parte do alvo (Burnable.part_report). Vazio esconde o painel.
func set_parts(report: Array[Dictionary]) -> void:
	_parts_panel.visible = not report.is_empty()
	if report.is_empty():
		return
	if _part_cells.size() != report.size() * 4:
		for child in _parts_grid.get_children():
			child.queue_free()
		_part_cells.clear()
		for k: String in ["part", "skin", "state", "fire on it"]:
			_parts_grid.add_child(Estilo.label(k, 15, Estilo.DIM))
		for i in report.size() * 4:
			var l := Estilo.label("", Estilo.SMALL, Estilo.TEXT, Estilo.sans(600))
			if i % 2 == 1:
				l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			_parts_grid.add_child(l)
			_part_cells.append(l)
	for i in report.size():
		var r: Dictionary = report[i]
		var state: int = r.state
		_part_cells[i * 4].text = r.label
		_part_cells[i * 4 + 1].text = "%d °C" % roundi(r.celsius)
		_part_cells[i * 4 + 2].text = BurnablePart.STATE_NAMES[state]
		# fogo: o gás mais quente que toca a parte agora (· quando nada toca)
		_part_cells[i * 4 + 3].text = "%d °C" % roundi(r.fire_max_celsius) if r.hit else "·"
		for k in 4:
			_part_cells[i * 4 + k].add_theme_color_override("font_color", PART_COLORS[state])


func set_firing(on: bool) -> void:
	if _fire_key != null:
		var s := Estilo.box(Estilo.EMBER if on else Color("ece5da"), Color("ffffff"), 5, Vector2(8, 0))
		if on:
			s.shadow_color = Color(1.0, 0.43, 0.08, 0.7)
			s.shadow_size = 8
		_fire_key.add_theme_stylebox_override("panel", s)


func set_done(on: bool, delta: float) -> void:
	_done.modulate.a = move_toward(_done.modulate.a, 1.0 if on else 0.0, delta / (1.2 if on else 0.3))


func toggle_hidden() -> void:
	_hideable.visible = not _hideable.visible


func toggle_panel() -> void:
	panel.visible = not panel.visible


## A abertura some depois dos primeiros quadros.
func fade_boot(delta: float) -> void:
	if _boot.visible:
		_boot.modulate.a = move_toward(_boot.modulate.a, 0.0, delta / 0.9)
		if _boot.modulate.a <= 0.0:
			_boot.visible = false
