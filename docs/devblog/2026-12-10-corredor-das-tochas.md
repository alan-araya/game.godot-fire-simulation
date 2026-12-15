# Devblog interno · 10/12/2026 · O corredor das tochas

Segunda cena do Project Dracarys: um corredor de castelo, de teto baixo e 32 m de fundo, com
tochas de parede. A tecla **Tab** troca entre o dragão e o corredor. As tochas não são
partículas nem sprites. Cada chama é gás simulado na GPU pelo mesmo solver do dragão, e a ponta
de cada tocha é um `Burnable`, que se aquece, queima e alimenta a própria chama.

Os prints abaixo estão na ordem em que foram tirados, todos no preset `inferno`, numa RTX 4060
Laptop, em 1600 × 900.

## O problema: dez fogos pequenos e espalhados

A simulação é uma caixa alinhada aos eixos com uma grade 3D. No dragão, a caixa tem 16 × 8 × 8 m
e 14,2 M voxels. Uma tocha precisa do contrário: uma caixa de meio metro com células de
milímetros. E são dez, espalhadas por 25 m de corredor. Três saídas possíveis:

| ideia | por que não |
|---|---|
| uma grade que cobre o corredor inteiro | 25 m com células de 7,5 mm: bilhões de voxels |
| uma `FireSim` por tocha | cada passo da simulação tem ~60 passes de GPU; dez simulações dariam ~600 por quadro, só de despacho |
| **uma grade só, dividida em blocos** | **escolhida**: dez fogos pelo preço de despacho de um |

A grade do corredor tem dez blocos lado a lado em x (640 × 128 × 64 no `inferno`, 5,2 M voxels).
Cada bloco cobre 48 × 96 × 48 cm em volta de uma ponta de tocha. A grade fica num canto do mundo
que a câmera nunca vê (z = −80 m). O raymarch desenha cada bloco no lugar da sua tocha, com a
transformação daquela parede.

O que mudou no solver para isso funcionar:

- **Blocos** (`TILE_W` em `sim_common.glslinc`): as bordas de cada bloco viram faces abertas
  (a esponja que apaga o gás perto da borda trabalha dentro do bloco). O volume de distância do
  corpo se repete de bloco em bloco, então as dez tochas têm a mesma ponta. Mesmo assim, cada
  uma tem a sua chama: a turbulência depende da posição na grade, e cada bloco está num lugar
  diferente.
- **Escala do ruído** (`NOISE_FREQ`, `NTIME`): a turbulência do dragão tem redemoinhos de 9 a
  16 m. A tocha usa frequência 40 (redemoinhos de 22 a 40 cm) e ritmo 5 vezes mais rápido.
- **Escala do corpo** (`BODY_SCALE`): a casca em volta do alvo que solta gás (30 cm), a pele que
  desvia o fluxo (50 cm) e a região que entra na máscara de ocupação foram medidas em corpos de
  metro, como a pedra e a tora. A ponta da tocha tem 4 cm de raio e usa 20% dessas espessuras.
- **Luz por bloco** (`tile_light.comp`): um grupo de trabalho por bloco soma a emissão e o centro
  da emissão, e a CPU lê o resultado de volta sem esperar. A `OmniLight3D` de cada tocha pisca com
  a chama simulada e anda junto com ela. Por isso a sombra do suporte na parede treme com o fogo.

## 0. Antes de tudo: o dragão continua igual

Mexer no solver e no raymarch não pode mudar a primeira cena. Com a caixa e as instâncias novas,
o dragão sai idêntico e na mesma velocidade (86 fps):

![dragão depois da mudança](media/2026-12-10-corredor/00-regressao-dragao.jpg)

## 1. Primeira tocha: nada de fogo

![primeira tocha sem chama](media/2026-12-10-corredor/01-primeira-tocha-sem-chama.jpg)

A ponta ainda era uma cápsula provisória. A ponta nascia "acesa" na GPU (calor inicial no
estado), mas o `Burnable` só manda a GPU trabalhar se a estatística lida de volta disser que ele
está quente. Essa estatística começava em zero, então o laço nunca começava. Para corrigir, o
corpo que nasce aceso já começa quente na CPU também.

## 2. A chama existia, o corredor é que a escondia

Uma câmera de depuração (`--cam=grade`) olha a grade direto, sem a transformação das instâncias.
A chama estava lá, e já parecia uma chama:

![chama vista na grade](media/2026-12-10-corredor/02-chama-vista-na-grade.jpg)

Ela sumia no corredor porque a luz pontual da tocha deixava a parede mais clara que o próprio fogo.
Numa tocha de verdade a chama é centenas de vezes mais brilhante que a parede que ela ilumina.
Comparação do ganho da luz em 0,02, 0,08 e 0,25:

![três brilhos de luz](media/2026-12-10-corredor/03-brilho-da-luz-0.02-0.08-0.25.jpg)

Com a exposição automática, a parede fica parecida nos três casos; o que muda é quanto a chama
se destaca. O valor final ficou em 0,07.

## 3. Calibrar a chama: de vela a tocha

Com a turbulência do dragão, só reescalada pelo ruído, a chama sai lisa como a de uma vela
(quatro instantes com 0,25 s entre eles):

![chama lisa](media/2026-12-10-corredor/04-chama-lisa-de-vela.jpg)

Tocha de piche tem redemoinhos fortes, línguas que se soltam e fumaça escura. Com mais
turbulência e confinamento, a casca de gás mais grossa e uma queima mais lenta (a chama fica
mais alta), ela fica assim:

![com turbulência](media/2026-12-10-corredor/05-chama-com-turbulencia.jpg)

Duas variações a partir daí. A primeira tem a chama mais recortada e com fumaça; a segunda tem
um corpo de chama mais opaco e mais claro:

![recortada](media/2026-12-10-corredor/06-variacao-recortada.jpg)
![corpo claro](media/2026-12-10-corredor/07-variacao-corpo-claro.jpg)

A versão final junta as duas (`Corridor.TORCH_U` e `TORCH_LOOK`). No corredor, pela primeira vez,
parece uma tocha:

![primeira tocha convincente](media/2026-12-10-corredor/08-primeira-tocha-convincente.jpg)

## 4. Dez tochas

![dez tochas](media/2026-12-10-corredor/09-dez-tochas.jpg)

As três primeiras ficam juntas, a 0,8 m umas das outras e em paredes alternadas, e a luz delas
se soma. Depois vêm duas a ~6 m e cinco cada vez mais espaçadas até o fundo. Cada chama tem a sua
forma, porque cada uma vem de um bloco diferente da grade.

**Desempenho.** A primeira medição deu 62-78 fps. O custo maior não estava no fogo, e sim nas
dez luzes pontuais com sombra: como cada luz anda com a sua chama, o Godot refaz o mapa de sombra
de todas a cada quadro.

| configuração | fps |
|---|---|
| as 10 luzes andam com a chama | 72-80 |
| só as luzes a menos de 7 m da câmera andam (**padrão**) | 88 |
| nenhuma luz anda | 91 |
| nenhuma anda e sem luz indireta em tela (SSIL) | 96-100 |

As luzes longe da câmera ficam paradas e só piscam: a sombra delas fica guardada e de longe
ninguém vê a diferença.

## 5. Fagulhas, névoa e fuligem

O piche estala e solta brasas. Na primeira versão as fagulhas eram quadradas e caíam:

![fagulhas quadradas](media/2026-12-10-corredor/10-fagulhas-quadradas.jpg)

Elas passaram a ser pontos redondos e aditivos (`spark.gdshader`), que sobem com a pluma e se
apagam no caminho:

![fagulhas redondas](media/2026-12-10-corredor/11-fagulhas-redondas.jpg)

Névoa volumétrica do Godot com densidade 0, 0,03 e 0,08: poeira no ar, iluminada e sombreada
pelas tochas, por cerca de 1 ms. Em 0,08 o chão some; o padrão ficou em 0,025.

![névoa](media/2026-12-10-corredor/12-nevoa-0-0.03-0.08.jpg)

Cada tocha tem um decalque de fuligem na parede, acima dela:

![fuligem](media/2026-12-10-corredor/13-fuligem-na-parede.jpg)

A fumaça em volta da chama, iluminada pelo próprio fogo, formava um halo rosado. Fumaça de piche
é escura, então ela passou a receber menos luz do fogo, e o teto de brilho guarda mais a cor
(à esquerda o valor do dragão, no meio o escolhido):

![halo de fumaça](media/2026-12-10-corredor/14-halo-de-fumaca.jpg)

## 6. O modelo

A tocha foi modelada por script no Blender (`tools/modelos/tocha.py`): suporte de ferro forjado
com dois cravos e um colar, cabo de madeira inclinado 20° e uma ponta de pano enrolado com piche.
A ponta é uma malha fechada de 4 320 vértices, com arestas de 3 mm. Os materiais foram feitos
no TextureCraft (preset "Godot 4 (ORM)") a partir de texturas do Codex. As texturas das pedras
do corredor também vieram do Codex. O `tools/texturas/corredor.py` refaz a emenda delas (a do
Codex espelhava as bordas) e tira altura, normal, oclusão e rugosidade do albedo.

![modelo da tocha](media/2026-12-10-corredor/15-modelo-da-tocha.jpg)

## Resultado

Quatro câmeras (`--cam=corredor`, `tocha`, `fundo`, `perto`):

![quatro câmeras](media/2026-12-10-corredor/16-final-quatro-cameras.jpg)
![corredor](media/2026-12-10-corredor/17-final-corredor.jpg)
![com HUD](media/2026-12-10-corredor/18-final-com-hud.jpg)
![uma tocha](media/2026-12-10-corredor/19-final-uma-tocha.jpg)

**Números (inferno, 10 tochas, 1600 × 900):** 91-101 fps, 60 passos/s. GPU por passo: corpo
0,4 ms, gás 2,0-2,8 ms, velocidade 1,9 ms, raymarch 0,9-1,1 ms. Com 1 tocha: 170-185 fps.

## Depois: cena própria e câmera livre

Na primeira versão o corredor era montado em código dentro do `main.tscn`: a tecla Tab recarregava
a mesma cena com outra bandeira, e as paredes e as tochas só existiam em tempo de execução. A
câmera era a orbital do dragão. Isso mudou:

- **`scenes/corredor.tscn` é uma cena de verdade.** O salão (`Salao`: piso, teto, paredes,
  pilastras e arcos) e as dez tochas (`Tochas/Tocha0..9`) são nós que aparecem no editor. Cada
  tocha é uma instância de `scenes/tocha.tscn` (modelo, `Luz`, `Fagulhas`, `Fuligem`). Mover,
  girar, duplicar ou apagar uma tocha no editor muda a simulação: cada tocha visível ganha um
  bloco da grade, até 16. O código só acrescenta a ponta que queima e guia a luz. O
  `tools/cenas/gerar_corredor.gd` gerou a primeira versão das duas cenas a partir do layout
  antigo; daqui em diante as cenas se editam no editor.
- **`FireApp` é a base das duas cenas** (`scripts/fire_app.gd`): argumentos, preset, GPU,
  simulação, raymarch, HUD, medição e screenshots. O `main.gd` ficou só com o dragão e o
  `corridor.gd` só com o corredor. Tab agora é `change_scene_to_file` de um `.tscn` para o outro.
- **Câmera livre** (`FreeCamera`): WASD anda para onde se olha, Q e E descem e sobem, Shift corre,
  Ctrl anda devagar. Segurar um botão do mouse e mover olha em volta, e o scroll muda a
  velocidade. A câmera fica presa no espaço entre piso, teto e paredes, medido nos próprios nós
  do salão. A câmera cinema (C) continua.

![a cena própria, da posição do nó Camera](media/2026-12-10-corredor/20-cena-propria.jpg)

Para testar a câmera sem ninguém no teclado, o `--passeio` aperta as teclas e mexe o mouse com
eventos simulados (`Corridor.TOUR`). O primeiro roteiro virava demais e terminava de cara para a
parede:

![primeiro passeio: a câmera passa da tocha e encosta na parede](media/2026-12-10-corredor/21-primeiro-passeio.jpg)

No roteiro final a câmera anda até a primeira tocha e para perto dela. Depois dá um passo para o
meio do corredor e corre até o fundo. No fim vira e olha as tochas de volta:

![passeio final](media/2026-12-10-corredor/22-passeio-final.jpg)

Desempenho igual ao de antes: 100-114 fps no `inferno` com dez tochas, 165 fps com uma. As trocas
de cena nos dois sentidos, a troca de preset, o redimensionamento e o reset rodaram sem `ERROR`.

## Como rodar

```
godot --path . scenes/corredor.tscn                          # só o corredor (ou F6 no editor)
godot --path . -- --cena=corredor                            # o mesmo, partindo do projeto
godot --path . scenes/corredor.tscn -- --tochas=1 --cam=tocha  # uma tocha, de perto
godot --path . scenes/corredor.tscn -- --cam=grade           # depuração: a grade sem a transformação
godot --path . scenes/corredor.tscn --write-movie passeio.avi --fixed-fps 60 -- --passeio=2 --hud=0 --quit-after=19
```

Teclas: **WASD** anda, **Q/E** desce e sobe, **Shift** corre, segurar o mouse olha em volta,
**Tab** troca de cena, **R** reacende a tocha, **C** liga a câmera cinema (que anda pelo
corredor), **G** abre os ajustes (seção "Tochas").

## O que ficou para depois

- As dez pontas compartilham o mesmo estado de queima: acendem juntas e se consomem juntas.
  Cada uma tem a sua chama, mas não a sua brasa.
- As chamas não enxergam a parede: o gás sobe livre, sem lamber a pedra nem ser desviado por
  ela. Um plano de parede na distância do corpo resolveria.
- A luz do fogo nos materiais (o volume de luz que o dragão usa) não vale no corredor, porque a
  grade fica longe da cena. Quem ilumina a pedra são as luzes pontuais, mais o SSAO e o SSIL.
- Bem de perto (`--cam=perto`) a chama ainda parece macia: a célula tem 7,5 mm. O preset
  `cataclismo` usa blocos de 80 × 160 × 80.
- As fagulhas são partículas do Godot e não seguem a velocidade da simulação, como as brasas do
  dragão seguem.
