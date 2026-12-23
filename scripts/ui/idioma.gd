class_name Idioma
extends RefCounted
## Idioma da interface. Os textos do projeto são escritos em inglês e o próprio texto é a chave
## da tradução (translations/*.po, registrados no project.godot). O padrão é inglês, seja qual
## for o idioma do sistema; o que o menu escolher fica em user://settings.cfg.
##
## `--lang=en|pt|es` vale só para aquela execução. `python tools/i18n/conferir.py` acusa texto
## sem tradução.

const FILE := "user://settings.cfg"
## [locale, nome escrito no próprio idioma]
const LOCALES: Array[Array] = [["en", "English"], ["pt_BR", "Português"], ["es", "Español"]]

static var _chosen := false


## Chame na entrada de cada cena; só a primeira chamada faz efeito.
static func ensure() -> void:
	if _chosen:
		return
	_chosen = true
	var want := "en"
	var cfg := ConfigFile.new()
	if cfg.load(FILE) == OK:
		want = str(cfg.get_value("ui", "locale", want))
	var asked := str(SceneCatalog.args().get("lang", ""))
	if asked != "":
		want = asked
	TranslationServer.set_locale(_known(want))


static func current() -> String:
	return _known(TranslationServer.get_locale())


static func choose(locale: String) -> void:
	_chosen = true
	TranslationServer.set_locale(_known(locale))
	var cfg := ConfigFile.new()
	cfg.load(FILE)
	cfg.set_value("ui", "locale", current())
	cfg.save(FILE)


## Número com uma casa decimal: vírgula em português e espanhol.
static func num(x: float) -> String:
	var s := "%.1f" % x
	return s if current() == "en" else s.replace(".", ",")


## "pt", "pt_BR" ou "pt-PT" → "pt_BR"; desconhecido → "en".
static func _known(locale: String) -> String:
	for l in LOCALES:
		if locale.left(2).to_lower() == (l[0] as String).left(2):
			return l[0]
	return "en"
