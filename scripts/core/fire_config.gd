class_name FireConfig
extends RefCounted
## Presets de qualidade e layout do mundo (metros).
##
## grid      resolução da grade de gás (fuligem / temperatura / combustível);
##           velocidade e pressão rodam em metade disso (8x mais barato)
## steps     passos do raymarch (o filtro temporal média o ruído do passo aleatório)
## scale     escala de resolução do raymarch · max_width = teto em pixels
## mac       advecção MacCormack no gás (mais nítida, um passe a mais)
## jacobi    iterações do solver de pressão (sempre par)
## embers    quantidade de brasas (partículas na GPU)
## shadow    tamanho do mapa de sombra do luar

const PRESETS: Dictionary = {
	"potato": {"grid": Vector3i(96, 48, 48), "steps": 40, "scale": 0.4, "max_width": 640, "jacobi": 8, "mac": false, "embers": 2000, "shadow": 1024},
	"low": {"grid": Vector3i(128, 64, 64), "steps": 56, "scale": 0.5, "max_width": 800, "jacobi": 12, "mac": false, "embers": 6000, "shadow": 1024},
	"medium": {"grid": Vector3i(192, 96, 96), "steps": 72, "scale": 0.5, "max_width": 960, "jacobi": 16, "mac": true, "embers": 12000, "shadow": 2048},
	"high": {"grid": Vector3i(256, 128, 128), "steps": 96, "scale": 0.6, "max_width": 1152, "jacobi": 20, "mac": true, "embers": 24000, "shadow": 2048},
	"ultra": {"grid": Vector3i(320, 160, 160), "steps": 128, "scale": 0.8, "max_width": 1600, "jacobi": 28, "mac": true, "embers": 40000, "shadow": 4096},
	"inferno": {"grid": Vector3i(384, 192, 192), "steps": 176, "scale": 1.0, "max_width": 4096, "jacobi": 40, "mac": true, "embers": 80000, "shadow": 4096},
	# acima do alvo: 33,5 M voxels, para captura ou GPU mais forte (não sustenta 60 passos/s numa RTX 4060)
	"cataclismo": {"grid": Vector3i(512, 256, 256), "steps": 224, "scale": 1.0, "max_width": 4096, "jacobi": 48, "mac": true, "embers": 120000, "shadow": 8192},
}

const ORDER: Array[String] = ["potato", "low", "medium", "high", "ultra", "inferno", "cataclismo"]

# O jato sai da boca do dragão em +X e desce levemente até a pedra.
# O volume simulado é uma caixa alinhada aos eixos.
# (a caixa se repete em shaders/inc/fire_gi.gdshaderinc)
const BOX_MIN := Vector3(-6.0, 0.0, -4.0)
const BOX_SIZE := Vector3(16.0, 8.0, 8.0)

const MOUTH_POS := Vector3(-4.7, 3.15, 0.0)
const ROCK_CENTER := Vector3(2.4, 1.2, 0.0)
const ROCK_RADIUS := 1.35

## temperatura normalizada: a LUT cobre 0..LUT_TMAX
const LUT_TMAX := 2.0
const SIM_DT := 1.0 / 60.0

static var JET_DIR: Vector3 = (ROCK_CENTER + Vector3(0.0, 0.15, 0.0) - MOUTH_POS).normalized()
static var MOON_DIR: Vector3 = Vector3(-0.55, 0.5, -0.67).normalized()
static var JET_REACH: float = MOUTH_POS.distance_to(ROCK_CENTER)

## Preset escolhido no HUD (vale mais que --q); a cena é recarregada ao trocar.
static var requested: String = ""

## Cenas (tecla Tab troca na ordem): o dragão diante do alvo e o corredor do castelo com tochas.
## Cada uma é um arquivo .tscn com a raiz derivada de FireApp.
const SCENES := {
	"dragao": "res://scenes/main.tscn",
	"corredor": "res://scenes/corredor.tscn",
}
## O --cena já foi atendido (só a primeira cena da execução troca para a cena pedida).
static var scene_chosen := false
## O --cena-after já trocou de cena (o teste troca uma vez só).
static var scene_switched := false


## Preset pelo nome; sem nome válido, segue o tipo de GPU (dedicada = inferno, o alvo do projeto).
static func resolve(preset_name: String) -> Dictionary:
	var name := preset_name
	var auto := false
	if not PRESETS.has(name):
		auto = true
		match RenderingServer.get_video_adapter_type():
			RenderingDevice.DEVICE_TYPE_DISCRETE_GPU:
				name = "inferno"
			RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU:
				name = "low"
			RenderingDevice.DEVICE_TYPE_CPU:
				name = "potato"
			_:
				name = "high"
	var q: Dictionary = (PRESETS[name] as Dictionary).duplicate()
	q["name"] = name
	q["auto"] = auto
	return q
