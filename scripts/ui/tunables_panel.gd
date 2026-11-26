class_name TunablesPanel
extends PanelContainer
## Painel de ajustes (tecla G): seções dobráveis com um controle deslizante por
## parâmetro. Cada item é um Dictionary:
##   {"label": String, "lo": float, "hi": float, "getter": Callable, "setter": Callable}

const ASH := Color("c9c2b8")
const DIM := Color(0.788, 0.761, 0.722, 0.62)
const EMBER := Color("ff7a1a")

var _list: VBoxContainer


func _init() -> void:
	name = "TunablesPanel"
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_TOP_RIGHT)
	anchor_left = 1.0
	anchor_right = 1.0
	offset_left = -372.0
	offset_right = -24.0
	offset_top = 118.0
	offset_bottom = 760.0

	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.03, 0.035, 0.045, 0.9)
	box.border_color = Color(1.0, 0.48, 0.1, 0.35)
	box.set_border_width_all(1)
	box.set_corner_radius_all(8)
	box.set_content_margin_all(12)
	add_theme_stylebox_override("panel", box)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	add_child(column)

	var title := Label.new()
	title.text = "Ajustes do fogo"
	title.add_theme_color_override("font_color", ASH)
	title.add_theme_font_size_override("font_size", 14)
	column.add_child(title)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)

	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_list)


## Itens a partir de uma lista [chave, rótulo, mínimo, máximo] que edita um Dictionary.
static func items_for(values: Dictionary, tunables: Array) -> Array:
	var items := []
	for row: Array in tunables:
		var key: String = row[0]
		items.append({
			"label": row[1], "lo": row[2], "hi": row[3],
			"getter": func() -> float: return values[key],
			"setter": func(v: float) -> void: values[key] = v,
		})
	return items


func add_section(title: String, items: Array, folded: bool = true) -> void:
	var section := FoldableContainer.new()
	section.title = title
	section.folded = folded
	section.focus_mode = Control.FOCUS_NONE
	_list.add_child(section)

	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 2)
	section.add_child(rows)

	for item: Dictionary in items:
		var lo: float = item["lo"]
		var hi: float = item["hi"]
		var getter: Callable = item["getter"]
		var setter: Callable = item["setter"]

		var row := VBoxContainer.new()
		row.add_theme_constant_override("separation", 0)
		rows.add_child(row)

		var head := HBoxContainer.new()
		row.add_child(head)
		var label := Label.new()
		label.text = item["label"]
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.add_theme_color_override("font_color", DIM)
		label.add_theme_font_size_override("font_size", 12)
		head.add_child(label)
		var value := Label.new()
		value.add_theme_color_override("font_color", ASH)
		value.add_theme_font_size_override("font_size", 12)
		head.add_child(value)

		var slider := HSlider.new()
		slider.min_value = lo
		slider.max_value = hi
		slider.step = (hi - lo) / 400.0
		slider.focus_mode = Control.FOCUS_NONE
		slider.custom_minimum_size = Vector2(0, 18)
		var current: float = getter.call()
		slider.value = current
		value.text = _format(current, hi - lo)
		slider.value_changed.connect(func(v: float) -> void:
			setter.call(v)
			value.text = _format(v, hi - lo))
		row.add_child(slider)


static func _format(v: float, span: float) -> String:
	if span <= 0.5:
		return "%.3f" % v
	if span <= 20.0:
		return "%.2f" % v
	return "%.1f" % v
