class_name SceneCatalog
extends RefCounted
## As cenas do projeto, na ordem do menu (e da tecla Tab). `id` é o nome usado em `--cena=`.
## A miniatura de cada uma é assets/ui/menu/<id>.jpg (`tools/cenas/miniaturas.sh` refaz todas).
## Os textos estão em inglês e são a chave da tradução (ver Idioma).

const MENU := "res://scenes/menu.tscn"
const THUMBS := "res://assets/ui/menu/"

const SCENES: Array[Dictionary] = [
	{"id": "galeria", "path": "res://scenes/anyfire/galeria.tscn",
		"title": "Gallery", "text": "Every ready-made fire, from candle to rocket"},
	{"id": "tocha", "path": "res://scenes/anyfire/tocha.tscn",
		"title": "Hand torch", "text": "Swing it with the mouse: 3D flame next to 2D"},
	{"id": "fogueira", "path": "res://scenes/anyfire/fogueira.tscn",
		"title": "Campfire", "text": "A night clearing with embers and smoke"},
	{"id": "bola", "path": "res://scenes/anyfire/bola_de_fogo.tscn",
		"title": "Fireball", "text": "Throw it: it explodes, pushes and sets fire"},
	{"id": "explosao", "path": "res://scenes/anyfire/explosao.tscn",
		"title": "Explosion", "text": "Chain reaction, also in slow motion"},
	{"id": "objetos", "path": "res://scenes/anyfire/objetos.tscn",
		"title": "Burning objects", "text": "Light a tree, hay, a cart or a crate with a click"},
	{"id": "casa", "path": "res://scenes/anyfire/casa.tscn",
		"title": "The house", "text": "From door to roof, until only the frame stands"},
	{"id": "lanca", "path": "res://scenes/anyfire/lanca_chamas.tscn",
		"title": "Flamethrower", "text": "The stream hits, wraps around and ignites"},
	{"id": "cem", "path": "res://scenes/anyfire/cem_tochas.tscn",
		"title": "Hundred torches", "text": "Performance test: 3D up close, 2D far away"},
	{"id": "dragao", "path": "res://scenes/main.tscn",
		"title": "Dracarys", "text": "The dragon and a 14-million-cell simulation"},
	{"id": "corredor", "path": "res://scenes/corredor.tscn",
		"title": "Torch corridor", "text": "Ten volumetric torches and steel shields"},
]

## Argumentos do projeto (o que vem depois de `--`), como dicionário.
static func args() -> Dictionary:
	var out := {}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--"):
			var kv := a.substr(2).split("=", true, 1)
			out[kv[0]] = kv[1] if kv.size() > 1 else "1"
	return out


static func find(id: String) -> Dictionary:
	for s in SCENES:
		if s.id == id:
			return s
	return {}


static func next_path(id: String, step := 1) -> String:
	for i in SCENES.size():
		if SCENES[i].id == id:
			return SCENES[posmod(i + step, SCENES.size())].path
	return SCENES[0].path


static func thumb(id: String) -> Texture2D:
	var p := THUMBS + id + ".jpg"
	return load(p) as Texture2D if ResourceLoader.exists(p) else null
