class_name Estilo
extends RefCounted
## Cores, fontes e peças de interface comuns a todas as cenas. Texto claro sobre painel escuro:
## a cena por trás pode ser de noite, de dia ou o próprio fogo.

const EMBER := Color("ff9238")
const TEXT := Color("f7f2ea")
const DIM := Color("d3ccc1")
const NIGHT := Color("08090c")
const PANEL := Color(0.022, 0.022, 0.03, 0.78)

## Tamanhos de letra (px numa janela de 1600×900; a interface cresce com a janela).
const TITLE := 30
const BODY := 19
const STATUS := 20
const HINT := 17
const SMALL := 16


## Uma fonte por família e peso, guardada: um botão que troca de fonte ainda desenha com a antiga
## no meio da troca, e uma fonte nova por rótulo refaria os mesmos glifos.
static var _fonts := {}


static func serif(spacing := 4) -> Font:
	var key := "serif%d" % spacing
	if not _fonts.has(key):
		var v := FontVariation.new()
		v.base_font = _system(["Cinzel", "Trajan Pro", "Georgia", "Times New Roman", "serif"], 700)
		v.spacing_glyph = spacing
		_fonts[key] = v
	return _fonts[key]


static func sans(weight := 500) -> Font:
	return _system(["Segoe UI", "SF Pro Text", "Helvetica Neue", "Noto Sans", "Arial", "sans-serif"], weight)


static func _system(names: Array[String], weight: int) -> Font:
	var key := "%s%d" % [names[0], weight]
	if not _fonts.has(key):
		var f := SystemFont.new()
		f.font_names = PackedStringArray(names)
		f.font_weight = weight
		_fonts[key] = f
	return _fonts[key]


static func label(text: String, size: int, color := TEXT, font: Font = null) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 4)
	l.add_theme_font_override("font", font if font != null else sans())
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func box(bg: Color, border: Color, radius := 6, margin := Vector2(9, 2)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(radius)
	s.content_margin_left = margin.x
	s.content_margin_right = margin.x
	s.content_margin_top = margin.y
	s.content_margin_bottom = margin.y
	return s


## Painel escuro onde o texto mora; `accent` põe a faixa laranja à esquerda.
static func panel(accent := false, margin := Vector2(18, 12)) -> PanelContainer:
	var p := PanelContainer.new()
	var s := box(PANEL, Color(1, 1, 1, 0.08), 10, margin)
	if accent:
		s.border_width_left = 4
		s.border_color = EMBER
		s.border_blend = false
	p.add_theme_stylebox_override("panel", s)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


## Tecla desenhada (clara, letra escura) + o que ela faz.
static func hint(key: String, text: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(key_cap(key))
	h.add_child(label(text, HINT))
	return h


static func key_cap(key: String) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", box(Color("ece5da"), Color("ffffff"), 5, Vector2(7, 0)))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var l := label(key, SMALL, Color("17130f"), sans(700))
	l.add_theme_constant_override("outline_size", 0)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p.add_child(l)
	return p


## Botão de texto (idiomas, qualidade); `on` acende.
static func paint_choice(b: Button, on: bool) -> void:
	b.add_theme_font_override("font", sans(700 if on else 500))
	b.add_theme_font_size_override("font_size", 17)
	b.add_theme_color_override("font_color", Color("17130f") if on else TEXT)
	b.add_theme_color_override("font_hover_color", Color("17130f") if on else EMBER)
	b.add_theme_color_override("font_pressed_color", Color("17130f"))
	var normal := box(EMBER if on else Color(1, 1, 1, 0.07), EMBER if on else Color(1, 1, 1, 0.22), 6, Vector2(12, 4))
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("pressed", box(EMBER, EMBER, 6, Vector2(12, 4)))
	b.add_theme_stylebox_override("hover", normal if on else box(Color(1.0, 0.5, 0.15, 0.16), EMBER, 6, Vector2(12, 4)))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
