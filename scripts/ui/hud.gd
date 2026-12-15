class_name Hud
extends Control
## HUD: título, estatísticas (fps, passos/s, grade, GPU, presets), barra da pedra,
## atalhos e a tela de abertura. Tudo montado em código.

signal quality_selected(preset: String)

const EMBER := Color("ff7a1a")
const ASH := Color("c9c2b8")
## cor de cada faixa de BurnablePart.HeatState (frio → em chamas)
const PART_COLORS: Array[Color] = [Color("8fdc74"), Color("d8e070"), Color("f2c330"), Color("ff7a1a"), Color("e8281a"), Color("ff5a1a")]
const DIM := Color(0.788, 0.761, 0.722, 0.62)

var panel: TunablesPanel

var _stats: Label
var _gpu: Label
var _rock_value: Label
var _rock_name: Label
var _done_title: Label
var _bar_fill: TextureRect
var _done: Control
var _space_key: PanelContainer
var _parts_panel: PanelContainer
var _parts_box: VBoxContainer
var _part_rows: Array[Label] = []
## "dragao" ou "corredor": muda os atalhos mostrados (definir antes de entrar na árvore)
var scene := "dragao"
var _boot: ColorRect
var _hideable: Control
var _serif: Font
var _mono: Font


func _init() -> void:
	name = "HudRoot"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	var serif := SystemFont.new()
	serif.font_names = PackedStringArray(["Cinzel", "Trajan Pro", "Georgia", "Times New Roman", "serif"])
	var spaced := FontVariation.new()
	spaced.base_font = serif
	spaced.spacing_glyph = 5
	_serif = spaced
	var mono := SystemFont.new()
	mono.font_names = PackedStringArray(["Cascadia Mono", "Consolas", "monospace"])
	_mono = mono


func setup(quality: Dictionary, grid: Vector3i, cells: int, gpu_name: String) -> void:
	_hideable = Control.new()
	_hideable.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hideable.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hideable)

	# ---- título ---------------------------------------------------------
	var title_box := VBoxContainer.new()
	title_box.position = Vector2(28, 20)
	title_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hideable.add_child(title_box)
	var title := _label("DRACARYS", 16, ASH, _serif)
	title.add_theme_color_override("font_shadow_color", Color(1.0, 0.43, 0.08, 0.22))
	title.add_theme_constant_override("shadow_outline_size", 6)
	title.add_theme_constant_override("shadow_offset_x", 0)
	title.add_theme_constant_override("shadow_offset_y", 0)
	title_box.add_child(title)
	title_box.add_child(_label("simulação de fluido 3D · compute shaders · Godot 4.8", 11, DIM))

	# ---- estatísticas ---------------------------------------------------
	var stats_box := VBoxContainer.new()
	stats_box.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	stats_box.anchor_left = 1.0
	stats_box.anchor_right = 1.0
	stats_box.offset_left = -720.0
	stats_box.offset_right = -28.0
	stats_box.offset_top = 20.0
	stats_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	stats_box.add_theme_constant_override("separation", 2)
	stats_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hideable.add_child(stats_box)

	_stats = _label("", 11, DIM, _mono)
	_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	stats_box.add_child(_stats)
	_gpu = _label("GPU " + gpu_name, 11, DIM, _mono)
	_gpu.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	stats_box.add_child(_gpu)
	_grid_text = "grade %d×%d×%d · %.1fM voxels" % [grid.x, grid.y, grid.z, cells / 1e6]

	var links := HBoxContainer.new()
	links.alignment = BoxContainer.ALIGNMENT_END
	links.add_theme_constant_override("separation", 2)
	stats_box.add_child(links)
	links.add_child(_label("qualidade", 11, DIM, _mono))
	for preset in FireConfig.ORDER:
		var button := Button.new()
		button.text = preset
		button.flat = true
		button.focus_mode = Control.FOCUS_NONE
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		button.add_theme_font_override("font", _mono)
		button.add_theme_font_size_override("font_size", 11)
		var active: bool = preset == quality.name
		button.add_theme_color_override("font_color", EMBER if active else DIM)
		button.add_theme_color_override("font_hover_color", EMBER)
		button.add_theme_color_override("font_pressed_color", EMBER)
		button.add_theme_constant_override("h_separation", 0)
		var empty := StyleBoxEmpty.new()
		empty.set_content_margin_all(2)
		for state in ["normal", "hover", "pressed", "focus"]:
			button.add_theme_stylebox_override(state, empty)
		button.pressed.connect(func() -> void: quality_selected.emit(preset))
		links.add_child(button)

	# ---- barra da pedra -------------------------------------------------
	var rock := VBoxContainer.new()
	rock.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	rock.anchor_left = 0.5
	rock.anchor_right = 0.5
	rock.anchor_top = 1.0
	rock.anchor_bottom = 1.0
	rock.offset_left = -230.0
	rock.offset_right = 230.0
	rock.offset_top = -112.0
	rock.offset_bottom = -84.0
	rock.add_theme_constant_override("separation", 7)
	rock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hideable.add_child(rock)

	var rock_row := HBoxContainer.new()
	rock.add_child(rock_row)
	_rock_name = _label("ROCHA", 11, DIM)
	_rock_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rock_row.add_child(_rock_name)
	_rock_value = _label("20 °C · 100%", 11, ASH)
	rock_row.add_child(_rock_value)

	var bar := Panel.new()
	bar.custom_minimum_size = Vector2(0, 5)
	var bar_style := StyleBoxFlat.new()
	bar_style.bg_color = Color(1, 1, 1, 0.09)
	bar_style.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("panel", bar_style)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rock.add_child(bar)
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	gradient.colors = PackedColorArray([Color("7a1c05"), Color("ff5a0a"), Color("ffd27a")])
	var gradient_tex := GradientTexture1D.new()
	gradient_tex.gradient = gradient
	_bar_fill = TextureRect.new()
	_bar_fill.texture = gradient_tex
	_bar_fill.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_bar_fill.stretch_mode = TextureRect.STRETCH_SCALE
	_bar_fill.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bar_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(_bar_fill)

	# ---- atalhos --------------------------------------------------------
	var hint := HBoxContainer.new()
	hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hint.anchor_left = 0.0
	hint.anchor_right = 1.0
	hint.anchor_top = 1.0
	hint.anchor_bottom = 1.0
	hint.offset_top = -58.0
	hint.offset_bottom = -30.0
	hint.alignment = BoxContainer.ALIGNMENT_CENTER
	hint.add_theme_constant_override("separation", 6)
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hideable.add_child(hint)
	var keys := [
		["ESPAÇO", "cuspir fogo"], ["arrastar", "orbitar"], ["scroll", "zoom"], ["C", "câmera cinema"],
		["T", "trocar alvo"], ["Q E", "girar alvo"], ["R", "recomeçar"], ["L", "luz de estúdio"], ["Tab", "corredor"],
		["G", "ajustes"], ["H", "ocultar"]]
	if scene == "corredor":
		keys = [
			["WASD", "andar"], ["Q E", "descer, subir"], ["Shift", "correr"], ["mouse", "segurar e olhar"],
			["scroll", "velocidade"], ["C", "câmera cinema"], ["R", "reacender"], ["Tab", "dragão"],
			["G", "ajustes"], ["H", "ocultar"]]
	for i in keys.size():
		var key_box := _key(keys[i][0], 96 if keys[i][0] == "ESPAÇO" else 22)
		if keys[i][0] == "ESPAÇO":
			_space_key = key_box
		hint.add_child(key_box)
		hint.add_child(_label(keys[i][1] + ("  ·" if i < keys.size() - 1 else ""), 12, DIM))

	# ---- calor de cada parte (alvos com partes: o boneco) -----------------
	# fundo escuro: o painel fica legível em cima do fogo
	_parts_panel = PanelContainer.new()
	_parts_panel.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	_parts_panel.anchor_top = 0.5
	_parts_panel.anchor_bottom = 0.5
	_parts_panel.offset_left = 20.0
	_parts_panel.offset_top = -180.0
	_parts_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.02, 0.02, 0.03, 0.62)
	panel_style.set_corner_radius_all(4)
	panel_style.set_content_margin_all(10)
	_parts_panel.add_theme_stylebox_override("panel", panel_style)
	_parts_panel.visible = false
	_hideable.add_child(_parts_panel)
	_parts_box = VBoxContainer.new()
	_parts_box.add_theme_constant_override("separation", 1)
	_parts_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_parts_panel.add_child(_parts_box)

	# ---- fim ------------------------------------------------------------
	var done := VBoxContainer.new()
	done.set_anchors_preset(Control.PRESET_CENTER)
	done.anchor_left = 0.0
	done.anchor_right = 1.0
	done.anchor_top = 0.38
	done.anchor_bottom = 0.38
	done.offset_top = -40.0
	done.offset_bottom = 40.0
	done.alignment = BoxContainer.ALIGNMENT_CENTER
	done.modulate.a = 0.0
	done.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var done_title := _label("A ROCHA VIROU LAVA", 26, ASH, _serif)
	_done_title = done_title
	done_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	done_title.add_theme_color_override("font_shadow_color", Color(1.0, 0.43, 0.08, 0.3))
	done_title.add_theme_constant_override("shadow_outline_size", 10)
	done_title.add_theme_constant_override("shadow_offset_x", 0)
	done_title.add_theme_constant_override("shadow_offset_y", 0)
	done.add_child(done_title)
	var done_hint := _label("R reacende · Tab troca de cena" if scene == "corredor" else "R recomeça · T troca o alvo", 12, DIM)
	done_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	done.add_child(done_hint)
	_hideable.add_child(done)
	_done = done

	# ---- painel de ajustes ----------------------------------------------
	panel = TunablesPanel.new()
	add_child(panel)

	# ---- abertura -------------------------------------------------------
	_boot = ColorRect.new()
	_boot.color = Color("050608")
	_boot.set_anchors_preset(Control.PRESET_FULL_RECT)
	_boot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_boot)
	var boot_box := VBoxContainer.new()
	boot_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	boot_box.alignment = BoxContainer.ALIGNMENT_CENTER
	boot_box.add_theme_constant_override("separation", 14)
	_boot.add_child(boot_box)
	var boot_title := _label("DRACARYS", 30, ASH, _serif)
	boot_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	boot_box.add_child(boot_title)
	var boot_text := _label("Compilando shaders de fluido na GPU…", 12, DIM)
	boot_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	boot_box.add_child(boot_text)


var _grid_text := ""


func _label(text: String, font_size: int, color: Color, font: Font = null) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	if font != null:
		l.add_theme_font_override("font", font)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _key_style(active: bool) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(1.0, 0.35, 0.04, 0.35) if active else Color(0, 0, 0, 0.35)
	s.border_color = EMBER if active else Color(0.788, 0.761, 0.722, 0.35)
	s.set_border_width_all(1)
	s.set_corner_radius_all(4)
	s.content_margin_left = 8
	s.content_margin_right = 8
	s.content_margin_top = 2
	s.content_margin_bottom = 2
	if active:
		s.shadow_color = Color(1.0, 0.43, 0.08, 0.7)
		s.shadow_size = 8
	return s


func _key(text: String, min_width: int) -> PanelContainer:
	var box := PanelContainer.new()
	box.custom_minimum_size = Vector2(min_width, 0)
	box.add_theme_stylebox_override("panel", _key_style(false))
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := _label(text, 11, ASH, _mono)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(l)
	return box


# ---- atualização -------------------------------------------------------------

func set_stats(fps: float, sim_rate: float) -> void:
	_stats.text = "%d fps · sim %d Hz · %s" % [roundi(fps), roundi(sim_rate), _grid_text]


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
	if _part_rows.size() != report.size() + 1:
		for child in _parts_box.get_children():
			child.queue_free()
		_part_rows.clear()
		var title := _label("%-22s %7s  %-12s %s" % ["CALOR POR PARTE", "", "", "FOGO NA PELE"], 11, DIM, _mono)
		_parts_box.add_child(title)
		_part_rows.append(title)
		for i in report.size():
			var row := _label("", 12, ASH, _mono)
			_parts_box.add_child(row)
			_part_rows.append(row)
	for i in report.size():
		var r: Dictionary = report[i]
		var row := _part_rows[i + 1]
		var state: int = r.state
		# fogo: o gás mais quente que toca a parte agora (· quando nada toca)
		var fire := "%5d °C" % roundi(r.fire_max_celsius) if r.hit else "      ·"
		row.text = "%-22s %4d °C  %-12s %s" % [r.label, roundi(r.celsius), BurnablePart.STATE_NAMES[state], fire]
		row.add_theme_color_override("font_color", PART_COLORS[state])


func set_firing(on: bool) -> void:
	if _space_key != null:
		_space_key.add_theme_stylebox_override("panel", _key_style(on))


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
