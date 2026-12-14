class_name BonecoFireReceiver
extends FireReceiver
## Exemplo de FireReceiver para o boneco: cada segmento tem vida e perde vida enquanto está
## quente ou em chamas. É o ponto de partida para um personagem num jogo: troque o corpo
## destes métodos pelo que o jogo faz (tocar som, pôr o personagem para correr, apagar com
## água, derrubar). O escudo (madeira e ferro) não tem vida: só avisa quando pega fogo.
##
## Os números do dano estão nos @export, para ajustar no inspetor do prefab.

## Um segmento perdeu vida (a cada leitura em que esquentou acima do limite).
signal part_damaged(part: Node3D, health: float, info: Dictionary)
## Um segmento chegou a zero.
signal part_lost(part: Node3D, info: Dictionary)
## A cabeça ou o tronco chegou a zero.
signal knocked_down(part: Node3D)

## Vida de cada segmento.
@export var max_health := 100.0
## Acima desta temperatura (°C) o segmento perde vida...
@export var damage_from_celsius := 60.0
## ... tanto por segundo, por grau acima do limite.
@export var damage_per_degree := 0.05
## Vida por segundo a mais com o segmento em chamas.
@export var burning_damage := 6.0
## Partes que não perdem vida (o escudo).
@export var no_health: Array[String] = ["escudo (madeira)", "escudo (ferro)"]
## Segmentos que derrubam o boneco quando chegam a zero.
@export var vital: Array[String] = ["cabeça", "tronco"]

## vida de cada segmento (rótulo → vida)
var health := {}
var down := false


func _on_fire_hit(_part: Node3D, info: Dictionary) -> void:
	# exemplo: o jogo poderia tocar um som de impacto ou fazer o personagem recuar
	if info.jet > 0.3:
		_log("%s levou o jato de frente" % info.label)


func _on_part_state_changed(_part: Node3D, _old_state: int, new_state: int, info: Dictionary) -> void:
	# exemplo: a partir de "pelando" o personagem largaria o que segura, gritaria...
	if new_state == BurnablePart.HeatState.SCORCHING and info.label in no_health:
		_log("o escudo está pelando: o boneco largaria o escudo aqui")


func _on_part_ignited(_part: Node3D, info: Dictionary) -> void:
	if info.label in no_health:
		_log("o escudo pegou fogo")


func _on_parts_heated(report: Array[Dictionary], dt: float) -> void:
	if dt <= 0.0 or dt > 0.5:
		return
	for info in report:
		var label: String = info.label
		if label in no_health:
			continue
		var hp: float = health.get(label, max_health)
		if hp <= 0.0:
			continue
		var loss: float = maxf(0.0, info.celsius - damage_from_celsius) * damage_per_degree
		if info.burning > 0.05:
			loss += burning_damage
		if loss <= 0.0:
			continue
		hp = maxf(0.0, hp - loss * dt)
		health[label] = hp
		part_damaged.emit(info.node, hp, info)
		if hp <= 0.0:
			_log("%s perdeu toda a vida" % label)
			part_lost.emit(info.node, info)
			if label in vital and not down:
				down = true
				_log("o boneco caiu (%s)" % label)
				knocked_down.emit(info.node)


## Vida de volta para todo segmento (o R da cena chama junto com o reset do corpo).
func restore() -> void:
	health.clear()
	down = false
