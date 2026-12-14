class_name FireReceiver
extends Node
## Modelo de quem recebe o fogo: ponha este nó (ou um script que herda dele) como filho de um
## Burnable e sobrescreva os métodos `_on_*` abaixo. Ele liga os sinais do corpo sozinho.
##
## De onde vêm os eventos: a cada atualização do corpo (30 Hz enquanto há fogo ou calor) a GPU
## mede, por parte, a temperatura da parte e quanto fogo a toca (gás quente logo fora da pele e
## jato direto, já com a sombra de quem está na frente, como o escudo). A leitura volta para a
## CPU de forma assíncrona e o Burnable emite os sinais no quadro seguinte, na thread principal:
##
##   fire_hit / fire_hit_ended    o fogo começou / parou de tocar a parte
##   part_state_changed           a parte mudou de faixa (frio, morno, quente, muito quente,
##                                pelando, em chamas: BurnablePart.HeatState)
##   part_ignited / extinguished  a parte pegou fogo / apagou
##   parts_heated                 toda leitura, com todas as partes (dano contínuo)
##
## `part` é o BurnablePart (ou o próprio Burnable, num corpo sem partes); `info` é a linha da
## parte em Burnable.part_report(): celsius, fire_celsius, jet, touch, state, hit, burning...
##
## Num corpo sem partes (a pedra, a tora) só há o calor geral do Burnable (avg_heat,
## peak_celsius(), burning); estes eventos são de corpos com BurnablePart.

## Corpo observado. Vazio: o pai.
@export var body: Burnable
## Imprime cada evento (depuração; `--eventos` liga no boneco da cena do dragão).
@export var log_events := false


func _ready() -> void:
	if body == null:
		body = get_parent() as Burnable
	if body == null:
		push_warning("FireReceiver %s: sem Burnable (ponha como filho de um, ou preencha `body`)." % name)
		return
	body.fire_hit.connect(_receive_hit)
	body.fire_hit_ended.connect(_receive_hit_ended)
	body.part_state_changed.connect(_receive_state)
	body.part_ignited.connect(_receive_ignited)
	body.part_extinguished.connect(_receive_extinguished)
	body.parts_heated.connect(_on_parts_heated)


# ---- sobrescreva estes ------------------------------------------------------------

## O fogo começou a tocar `part`.
func _on_fire_hit(_part: Node3D, _info: Dictionary) -> void:
	pass


## O fogo parou de tocar `part`.
func _on_fire_hit_ended(_part: Node3D, _info: Dictionary) -> void:
	pass


## `part` mudou de faixa de temperatura (BurnablePart.HeatState).
func _on_part_state_changed(_part: Node3D, _old_state: int, _new_state: int, _info: Dictionary) -> void:
	pass


## `part` pegou fogo.
func _on_part_ignited(_part: Node3D, _info: Dictionary) -> void:
	pass


## `part` apagou.
func _on_part_extinguished(_part: Node3D, _info: Dictionary) -> void:
	pass


## Toda leitura (todas as partes), `dt` segundos depois da anterior.
func _on_parts_heated(_report: Array[Dictionary], _dt: float) -> void:
	pass


# ---- ligação (o log fica aqui, para a subclasse não precisar chamar super) --------------

func _receive_hit(part: Node3D, info: Dictionary) -> void:
	_log("fogo atingiu %s: gás %d °C, jato %.2f, pele no fogo %d%%, parte a %d °C" % [
		info.label, roundi(info.fire_max_celsius), info.jet, roundi(info.touch * 100.0), roundi(info.celsius)])
	_on_fire_hit(part, info)


func _receive_hit_ended(part: Node3D, info: Dictionary) -> void:
	_log("fogo saiu de %s (parte a %d °C)" % [info.label, roundi(info.celsius)])
	_on_fire_hit_ended(part, info)


func _receive_state(part: Node3D, old_state: int, new_state: int, info: Dictionary) -> void:
	_log("%s: %s → %s (%d °C)" % [info.label, BurnablePart.STATE_NAMES[old_state],
		BurnablePart.STATE_NAMES[new_state], roundi(info.celsius)])
	_on_part_state_changed(part, old_state, new_state, info)


func _receive_ignited(part: Node3D, info: Dictionary) -> void:
	_log("%s pegou fogo (%d °C)" % [info.label, roundi(info.celsius)])
	_on_part_ignited(part, info)


func _receive_extinguished(part: Node3D, info: Dictionary) -> void:
	_log("%s apagou (%d °C)" % [info.label, roundi(info.celsius)])
	_on_part_extinguished(part, info)


func _log(text: String) -> void:
	if log_events:
		print("EVENTO %6.2f s  %s" % [Time.get_ticks_msec() * 0.001, text])
