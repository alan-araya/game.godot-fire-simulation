@tool
class_name BurnableMaterial
extends Resource
## Física e aparência de um corpo que queima (pedra, madeira, ferro...).
##
## Um .tres por material em assets/burnables/. O Burnable manda estes números para os
## compute shaders (bloco BodyParams de shaders/compute/inc/body_common.glslinc) e para a
## simulação do fogo (FireSim.body). Para criar um material novo, duplique um .tres e
## ajuste; para um objeto novo, duplique um prefab de scenes/burnables/.
##
## Unidades: calor normalizado (1 ≈ escala_celsius °C, ver hud_celsius), tempo em segundos,
## distâncias em metros.

@export_group("Nome")
## Nome no HUD (em maiúsculas).
@export var hud_name := "ROCK"
## Mensagem quando o corpo acaba.
@export var done_message := "THE ROCK TURNED TO LAVA"
## °C que correspondem a calor 1 (só para o HUD).
@export var hud_celsius := 1380.0

@export_group("Calor")
## Quanto cada vértice se aproxima, por segundo, da média dos vizinhos. Ferro conduz
## muito (o calor se espalha pela chapa), madeira quase nada (a superfície esquenta sozinha).
@export_range(0.0, 60.0, 0.1) var conductivity := 2.2
## Passos de condução por atualização (condução alta precisa de mais para ficar estável).
@export_range(1, 8) var substeps := 1
## Fração do calor do jato que entra. O metal polido reflete boa parte.
@export_range(0.0, 2.0, 0.01) var absorption := 0.62
## Multiplica o aquecimento pelo jato.
@export_range(0.0, 4.0, 0.01) var jet_gain := 1.0
## Distância (m) do eixo do jato até onde ele aquece direto. A pedra pega o jato inteiro
## (100); num corpo comprido, o jato só aquece em volta do ponto de impacto.
@export_range(0.1, 100.0, 0.05) var jet_reach := 100.0
## Aquecimento pelo gás quente em volta (as chamas que sobem acendem o que está acima).
## O vértice se aproxima de 85% da temperatura do gás a gas_heating · absorption por segundo:
## com hud_celsius = Burnable.GAS_CELSIUS (1600) o calor fica na mesma escala do gás.
@export_range(0.0, 8.0, 0.01) var gas_heating := 0.0
## Troca de calor (por segundo) com outra parte encostada nesta: a mão no escudo, a coxa no
## tronco. 0: a parte não recebe calor de outra.
@export_range(0.0, 10.0, 0.01) var contact_conductance := 0.0
## Resfriamento: h -= h (base + radiativo · h) dt.
@export_range(0.0, 1.0, 0.001) var cooling := 0.035
@export_range(0.0, 1.0, 0.001) var radiative_cooling := 0.11
@export_range(0.1, 3.0, 0.01) var max_heat := 1.45

@export_group("Derretimento")
## Acima deste calor o vértice derrete. 9 ou mais: não derrete.
@export_range(0.0, 9.0, 0.01) var melt_point := 0.72
@export_range(0.0, 2.0, 0.001) var melt_rate := 0.16
## Como a forma muda com o derretimento ou o consumo.
@export_enum("Escorre para a base", "Erode para dentro", "Cede para baixo") var deform := 0

@export_group("Queima")
## Acima deste calor o material acende (madeira). 0: não queima.
@export_range(0.0, 2.0, 0.01) var ignition_point := 0.0
## Calor que a queima gera (por segundo, com a queima toda acesa): sustenta o fogo sozinho.
@export_range(0.0, 2.0, 0.001) var burn_heat := 0.0
## Quanto do vértice a queima consome por segundo.
@export_range(0.0, 1.0, 0.001) var burn_rate := 0.0
## Quanto a superfície recua (m) quando o vértice vira cinza.
@export_range(0.0, 1.0, 0.01) var erode_depth := 0.0
## Gás combustível que a superfície acesa solta na simulação (vira chama em volta do corpo).
@export_range(0.0, 2.0, 0.01) var released_fuel := 0.0
## Fuligem que a superfície acesa solta (fumaça).
@export_range(0.0, 20.0, 0.01) var released_soot := 0.0
## Calor com que o corpo começa (acima da ignição ele já nasce aceso: a ponta da tocha).
@export_range(0.0, 2.0, 0.01) var start_heat := 0.0

@export_group("Fluxo e brasas")
## Espessura somada ao obstáculo no fluido (m). Chapa fina some entre as células da
## velocidade (8 cm no inferno): o escudo precisa de alguns centímetros a mais.
@export_range(0.0, 0.3, 0.005) var solid_margin := 0.0
## 0: o fluxo só escorrega na pele. 1: a componente que entra volta inteira (metal liso
## devolve o jato para os lados).
@export_range(0.0, 1.0, 0.01) var flow_bounce := 0.0
## Multiplica o abraço das chamas em volta do corpo (WRAP).
@export_range(0.0, 3.0, 0.01) var wrap_gain := 1.0
## Fumaça da casca quente.
@export_range(0.0, 3.0, 0.01) var shell_smoke := 1.0
## Brasas que batem no corpo: quanto da velocidade normal volta e quanto da tangencial fica.
@export_range(0.0, 1.0, 0.01) var ember_bounce := 0.25
## Brasas que sobem do corpo quente ou em chamas (a madeira solta muitas; o ferro quase nenhuma).
@export_range(0.0, 3.0, 0.01) var glow_embers := 1.0
@export_range(0.0, 1.0, 0.01) var ember_friction := 0.5

@export_group("Restos")
## Cor das gotas que caem (HDR): lava, ferro derretido, pedaço de brasa.
@export var drip_color := Color(5.0, 1.5, 0.2)
## Gotas por segundo enquanto há material derretendo ou queimando.
@export_range(0.0, 80.0, 0.5) var drip_rate := 34.0
## Calor máximo da poça (lava, ferro derretido ou monte de brasas) no chão.
@export_range(0.0, 1.6, 0.01) var pool_heat := 1.05

@export_group("Aparência")
## 0 pedra (textura triplanar) · 1 madeira (carvão e brasa nas rachaduras) · 2 ferro (metal,
## cores de revenido) · 3 boneco (cada parte inteira pintada pelo calor médio dela: verde
## frio → amarelo → laranja → vermelho → em brasa; usa `tint` como a cor fria)
@export_enum("Pedra", "Madeira", "Ferro", "Boneco") var look := 0
## Cor fria do boneco (look 3); nas outras aparências multiplica a textura.
@export var tint := Color(1, 1, 1)
## Repetição da textura (UV × escala): malha procedural com UV em metros.
@export_range(0.05, 20.0, 0.05) var uv_scale := 1.0
## Tamanho das células de carvão e da tremulação da brasa (madeira): 1 = tora; maior = células menores.
@export_range(0.2, 12.0, 0.1) var char_scale := 1.0
@export var albedo: Texture2D
@export var normal_map: Texture2D
## Oclusão, rugosidade e metal (preset "Godot 4 (ORM)" do TextureCraft).
@export var orm: Texture2D
