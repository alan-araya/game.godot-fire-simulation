@tool
class_name BurnablePart
extends Node3D
## Uma parte de um Burnable com material próprio (cada segmento do boneco, a madeira e o
## ferro do escudo). As malhas filhas desta parte queimam com este material; as malhas do
## Burnable que não estão dentro de nenhuma parte usam o material do próprio Burnable.
##
## Cada parte conduz calor dentro dela; com outra parte só troca calor onde encosta nela
## (`contact_conductance` do material). O calor médio de cada parte e quanto fogo a toca saem
## da GPU a cada atualização (Burnable.part_report); o Burnable atualiza os campos abaixo e
## emite os sinais desta parte junto com os dele. Até 24 partes por corpo (MAX_PARTS).
##
## Uso num jogo: conecte os sinais de um segmento (`$Boneco/CoxaE.fire_hit.connect(...)`) ou
## os do Burnable (todas as partes). FireReceiver é o modelo pronto para isso.

## Faixas de temperatura da parte, de fria a em chamas.
enum HeatState { COLD, WARM, HOT, VERY_HOT, SCORCHING, BURNING }
const STATE_NAMES: Array[String] = ["frio", "morno", "quente", "muito quente", "pelando", "em chamas"]
## °C a partir dos quais a parte entra em cada faixa (a de "em chamas" é a queima, não a temperatura).
const STATE_CELSIUS: Array[float] = [-INF, 45.0, 85.0, 130.0, 185.0]
## Para voltar a uma faixa mais fria a parte tem de esfriar isto abaixo do limite (sem piscar
## entre duas faixas).
const STATE_HYSTERESIS := 4.0

## O fogo começou a tocar esta parte (gás quente em volta ou jato direto).
signal fire_hit(info: Dictionary)
## O fogo parou de tocar esta parte.
signal fire_hit_ended(info: Dictionary)
## Mudou de faixa de temperatura (HeatState).
signal state_changed(old_state: int, new_state: int, info: Dictionary)
## Pegou fogo / apagou.
signal ignited(info: Dictionary)
signal extinguished(info: Dictionary)

## Física e aparência desta parte. Vazio: a do Burnable.
@export var burn_material: BurnableMaterial
## Nome no HUD ("cabeça", "braço esquerdo"...). Vazio: o nome do nó.
@export var label := ""

# ---- estado (o Burnable atualiza a cada leitura da GPU) ----
## temperatura média da parte (°C)
var celsius := 20.0
## gás logo fora da pele (°C): médio e o mais quente
var fire_celsius := 20.0
var fire_max_celsius := 20.0
## jato direto médio (0 na sombra; ~1 de frente, no eixo do jato)
var jet := 0.0
## fração da pele dentro do fogo
var touch := 0.0
var state: int = HeatState.COLD
var hit := false
var burning := 0.0


## Faixa de temperatura para `c` °C (com histerese a partir da faixa anterior).
static func state_of(c: float, lit: bool, previous: int = HeatState.COLD) -> int:
	if lit:
		return HeatState.BURNING
	var s: int = HeatState.COLD
	for k in range(STATE_CELSIUS.size() - 1, 0, -1):
		if c >= STATE_CELSIUS[k]:
			s = k
			break
	# esfriando: só desce de faixa abaixo do limite menos a histerese
	var prev := mini(previous, HeatState.SCORCHING)
	if s < prev and c >= STATE_CELSIUS[prev] - STATE_HYSTERESIS:
		s = prev
	return s


func apply_info(info: Dictionary) -> void:
	celsius = info.celsius
	fire_celsius = info.fire_celsius
	fire_max_celsius = info.fire_max_celsius
	jet = info.jet
	touch = info.touch
	state = info.state
	hit = info.hit
	burning = info.burning
