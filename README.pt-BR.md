# 🔥 Project Dracarys

**Simulação de fogo 3D em tempo real no Godot 4.8, com compute shaders**

[![Godot 4.8](https://img.shields.io/badge/Godot-4.8-478cbf?style=for-the-badge&logo=godotengine&logoColor=white)](https://godotengine.org/)
[![Vulkan compute](https://img.shields.io/badge/Vulkan-compute%20shaders-ac162c?style=for-the-badge&logo=vulkan&logoColor=white)](docs/PHYSICS.md)
[![Hardware ray tracing](https://img.shields.io/badge/ray%20tracing-hardware-76b900?style=for-the-badge&logo=nvidia&logoColor=white)](#além-do-original)
[![Feito com Claude Fable 5.2](https://img.shields.io/badge/feito%20com-Claude%20Fable%205.2-d97757?style=for-the-badge&logo=anthropic&logoColor=white)](https://claude.ai/code)
[![Demo ao vivo do original](https://img.shields.io/badge/versão%20web-demo%20ao%20vivo-ff7a1a?style=for-the-badge&logo=vercel&logoColor=white)](https://ai-fable5-2-fire-simulation.vercel.app/)


*[English](README.md) · Português*

> **Origem:** o Project Dracarys nasceu do meu projeto Web
> **[Dracarys em three.js + WebGPU](https://github.com/alan-araya/ai.fable5_2.fire-simulation)**.
> Este repositório é o porte dele para o Godot: mesmo solver, mesmas constantes e mesma cena,
> com grade escalonada, sombra por ray tracing e pós-processamento de cinema a mais.

Um dragão cospe fogo num alvo (uma pedra, uma tora de madeira ou um escudo de ferro) até ele derreter, virar cinza ou ficar em brasa. O fogo não é sprite nem sistema de partículas: é uma **simulação de fluido 3D** (gás
quente, fumaça e combustível) rodando inteira na GPU, renderizada por **raymarching volumétrico** com a
cor de um corpo negro aquecido. As brasas são partículas de GPU arrastadas pelo próprio campo de
velocidade do fluido.

**Autor:** Alan Araya. Código e porte produzidos pelo Claude Fable 5.2 em sessões do Claude Code.

**[A Física por trás de Project Dracarys](docs/FISICA.md)** ([PDF](docs/FISICA.pdf)): como simular fogo
em GPU no Godot com altíssimo nível de fidelidade e realismo. As equações, os gráficos, o algoritmo
central e prints de cada etapa com e sem, explicados de forma simples.

| | |
|---|---|
| ![Dragão cuspindo fogo, de perfil](docs/media/inferno-perfil.png) | ![De frente, com a fumaça iluminada pelo fogo](docs/media/inferno-frontal.png) |
| De perfil, preset `inferno` (14,2 M voxels) | De frente: fumaça iluminada pelo próprio fogo |
| ![Pedra incandescente derretendo](docs/media/inferno-rocha.png) | |
| A pedra racha, brilha e escorre em lava | |

## O algoritmo em um minuto

O fogo é ar simulado numa caixa de 16 × 8 × 8 m dividida em cubinhos (14,2 milhões no `inferno`).
A simulação dá passos fixos de 1/60 s, e cada quadro transforma o estado em imagem:

1. **Gás** (resolução cheia): fuligem, calor e combustível são carregados pelo vento (advecção
   MacCormack); o sopro injeta combustível, que queima acima da ignição, aquece o gás e, ao
   esfriar, vira fumaça.
2. **Velocidade** (metade da resolução, grade escalonada): o vento carrega o próprio movimento;
   entram o jato, o empuxo do ar quente, o vento, a pedra, a vorticidade e a turbulência; 40
   iterações de Jacobi calculam a pressão que tira a compressão do ar (Navier-Stokes).
3. **Luz** (1/4 e 1/8 da resolução): a emissão de corpo negro (Planck) se espalha pelo volume, com
   a sombra do dragão e da pedra por ray tracing de hardware.
4. **Raymarch**: um raio por pixel atravessa o volume em até 176 passos somando emissão, luz
   espalhada e absorção (Beer-Lambert), e o Godot termina com exposição, glow, AgX e SMAA.
5. **Em paralelo**: 80 mil brasas arrastadas pelo vento da simulação e uma pedra que esquenta e
   derrete, as duas na GPU.

![Sem e com cada etapa: vorticidade e turbulência](docs/media/etapas/vel-vorticidade.jpg)

*Sem (esquerda) e com (direita) a vorticidade e a turbulência. O documento da física traz o par
de cada etapa: advecção, fuligem, pressão, luz do fogo e raymarch.*

## O que queimar

A tecla **T** troca o alvo. Cada um reage ao fogo com a sua própria física, definida num arquivo de material:

![Pedra, tora de madeira e escudo de ferro no fogo](docs/media/alvos.jpg)

| alvo | o que o fogo faz | física (do `BurnableMaterial`) |
|---|---|---|
| **pedra** | esquenta do lado onde o jato bate, racha, brilha e escorre em lava | o calor conduz pela malha; acima do ponto de fusão ela escorre para uma poça de lava |
| **tora de madeira** | pega fogo em segundos, continua queimando sozinha depois do sopro, vira carvão e depois cinza | conduz pouco (a superfície esquenta sozinha); acima da ignição a madeira queima, se aquece, é consumida e solta gás combustível na simulação, e as chamas sobem pela tora |
| **escudo de ferro** | reflete a maior parte do calor, desvia o jato para os lados, as brasas quicam forte nele; depois de um sopro longo fica em brasa, cede e derrete | absorve pouco e conduz muito; o fluxo que entra ricocheteia na pele; a tinta queima e o óxido mostra cores de revenido que ficam depois de esfriar |
| **boneco com escudo** | um boneco de teste se protege atrás de um escudo de madeira com aro, umbo e cintas de ferro. Cada segmento do corpo (cabeça, tronco, braços, antebraços, coxas, panturrilhas, pés) fica inteiro da cor da sua temperatura média: verde-claro frio, depois amarelo, laranja, vermelho e em brasa ("pelando"). Uma cuspida só esquenta o que sobra para fora do escudo; **Q** / **E** giram o boneco para o jato pegar de lado ou de costas | cada segmento e a madeira e o ferro do escudo são `BurnablePart` separados, com material próprio, na mesma escala de temperatura do gás; o jato só aquece o que ele enxerga (o escudo faz sombra no boneco), o gás quente esquenta tudo que toca, e as partes trocam calor onde encostam (as mãos no escudo). O boneco emite sinais quando o fogo atinge uma parte, quando ela muda de faixa e quando pega fogo (`FireReceiver`) |

O fluido enxerga o que está queimando por um volume 3D de distância com sinal, montado na GPU a partir
dos vértices da própria malha (jump flooding): o fogo contorna uma tora ou um escudo como contorna a
pedra. As brasas batem nesse volume.

![O boneco depois de uma cuspida, atrás do escudo](docs/devblog/media/2026-12-13-boneco/05-cuspida-recalibrada.jpg)

**Reaproveitar um alvo:** cada um é um prefab em `scenes/burnables/` (um nó `Burnable`, o modelo importado
e um `BurnableMaterial` `.tres` em `assets/burnables/`). Para criar outro, modele uma malha fechada (10 a
30 mil vértices, arestas de 2 a 4 cm), duplique um prefab e um material, ajuste os números e acrescente-o a
`BURNABLES` em `scripts/main.gd`. A tora e o escudo foram feitos com Codex (referências e texturas),
Blender (`tools/modelos/*.py`) e ArtCraft TextureCraft (`tools/modelos/texturizar.sh`).

## O corredor do castelo

A tecla **Tab** troca de cena. A segunda é um corredor de castelo (32 m de fundo, teto baixo)
iluminado por dez tochas de parede:

![Corredor de castelo iluminado por dez tochas simuladas](docs/media/corredor.jpg)

Cada chama é gás simulado, como o fogo do dragão. A ponta de cada tocha (pano embebido em piche)
é um `Burnable`, que se aquece, queima e continua alimentando a própria chama. As dez tochas rodam
numa grade **só**, dividida em blocos, um por tocha: dez fogos pelo custo de despacho de um. O
raymarch desenha cada bloco na sua parede. A luz pontual de cada tocha segue a emissão do seu
bloco, lida de volta da GPU sem esperar: ela pisca com a chama simulada e a sombra do suporte se
mexe junto. No `inferno` as dez tochas rodam a 91-101 fps (1600×900, RTX 4060 Laptop). A história
passo a passo, com os prints intermediários, está no devblog interno ([`docs/devblog`](docs/devblog/README.md)).

![A tocha de parede](docs/media/corredor-tocha.jpg)

O corredor é uma cena do Godot (`scenes/corredor.tscn`): abra no editor para mover, girar, apagar ou
duplicar tochas (cada uma é uma instância de `scenes/tocha.tscn`) e mexer nas paredes. Cada tocha
que estiver na cena ganha a sua chama simulada, até 16. Para rodar só ela, aperte F6 com a cena
aberta, ou rode `godot --path . scenes/corredor.tscn`. Lá dentro a câmera é livre:

| Tecla | Ação |
|---|---|
| `W` `A` `S` `D` (ou setas) | andar para onde olha |
| `Q` / `E` | descer / subir |
| `Shift` / `Ctrl` | correr / andar devagar |
| segurar um botão do mouse | olhar em volta |
| scroll | velocidade |

Entre as tochas há quatro escudos de aço polido (`scenes/escudo_aco.tscn`), um teste de sombra e
reflexo. Cada um reflete a chama simulada da tocha em frente (o material refaz o raymarch do fogo
ao longo do raio refletido), reflete o corredor (SSR e uma sonda de reflexo) e faz sombra das tochas
na parede.

![Escudo de aço refletindo a chama da tocha em frente](docs/media/corredor-escudo.jpg)

## Rodar

Precisa do Godot 4.8 (testado no 4.8 stable), renderizador Forward+ e uma GPU com Vulkan.
Abra a pasta no editor e aperte F5, ou rode pela linha de comando a partir da pasta do projeto:

```powershell
godot --path .
```

| Tecla | Ação |
|---|---|
| `ESPAÇO` (segurar) | cuspir fogo |
| arrastar / scroll | orbitar / zoom (botão direito desloca o alvo) |
| `C` | câmera cinema (órbita automática) |
| `T` | trocar o alvo (pedra, tora, escudo, boneco com escudo) |
| `Q` / `E` (segurar) | girar o alvo (o boneco) |
| `Tab` | trocar de cena (`main.tscn`, o dragão / `corredor.tscn`, o corredor do castelo) |
| `R` | recomeçar o alvo (uma pedra nova) |
| `L` | luz de estúdio (para ver o dragão e a pedra fora da noite) |
| `G` | painel de ajustes (fluido, aparência do gás, cena) |
| `H` | ocultar HUD |
| `F11` | tela cheia |
| `Esc` | sair |

### Qualidade

Clique no nome do preset no canto superior direito, ou passe `-- --q=<preset>` na linha de comando.
Sem escolha, GPU dedicada começa no `inferno`, GPU integrada no `low`.

| preset | grade de gás | voxels | passos do raymarch | advecção do gás | fps (RTX 4060 Laptop, 1600×900) |
|---|---|---|---|---|---|
| potato | 96×48×48 | 0,2 M | 40 | semi-Lagrangiana | 240 (limite do monitor) |
| low | 128×64×64 | 0,5 M | 56 | semi-Lagrangiana | 240 |
| medium | 192×96×96 | 1,8 M | 72 | MacCormack | 240 |
| high | 256×128×128 | 4,2 M | 96 | MacCormack | 240 |
| ultra | 320×160×160 | 8,2 M | 128 | MacCormack | ~145 |
| **inferno** | 384×192×192 | 14,2 M | 176, resolução cheia | MacCormack | 65 a 90 (45 com a câmera dentro da fumaça) |
| cataclismo | 512×256×256 | 33,6 M | 224, resolução cheia | MacCormack | ~33, com a simulação a ~33 passos/s (câmera lenta) |

Até o `inferno` a simulação fica em 60 passos por segundo. O original em three.js fazia 29 a 35 fps no
`inferno` nesta mesma GPU.

### Linha de comando

Os argumentos do projeto vêm depois de `--` (lista completa no topo de `scripts/main.gd`):

```powershell
godot --path . -- --q=inferno --autofire=1 --cam=ref --profile=4
```

`--profile=N` imprime a cada N segundos o fps, os passos por segundo e o tempo de GPU de cada etapa;
com `--diag` também a divergência que sobra depois da projeção de pressão.

Escolha o alvo com `--alvo=rocha|tora|escudo` e olhe para ele com `--cam=alvo`.

Corredor: `--cena=corredor` (ou `scenes/corredor.tscn` antes do `--`), `--tochas=N`, `--cam=corredor|tocha|fundo|perto|cinema`,
`--luz=<ganho>` (luzes das tochas), `--nevoa=<densidade>` (poeira no ar, névoa volumétrica).

Para comparar etapas: `--maccormack=0` (advecção simples), `--jacobi=N` (iterações da pressão),
`--set=chave=valor` (parâmetros do solver), `--look=chave=valor` (aparência do volume),
`--gi=0` (sem a luz do fogo nos materiais), `--steps=N` (passos do raymarch) e `--no-volume`.

## Além do original

O que o projeto em three.js não tem:

- **Sombra da luz do fogo por ray tracing de hardware.** A luz que a simulação difunde atravessava o
  dragão e a pedra. Com a API de ray tracing do `RenderingDevice` (BLAS/TLAS e `rayQueryEXT` em
  compute), cada célula da grade de luz dispara raios até o fogo e guarda que fração dele enxerga;
  materiais e fumaça multiplicam a luz por isso. Custa cerca de 0,3 ms por frame no `inferno`. Em GPU
  sem ray tracing o efeito se desliga sozinho (`--rt=0` desliga à mão; a força fica no painel, em Cena).
- **Fumaça na boca ao parar o sopro.** Um fio curto de fuligem morna sai da boca, iluminado pelo resto
  de brasa na garganta, e some em cerca de dois segundos.
- **Emissores de brasas 5% mais volumosos** (ajustável no painel, em Brasas).
- **Imagem de cinema.** Tone mapping AgX (o fogo estoura para o creme em vez de virar uma mancha
  laranja), exposição automática (o olho se acostuma com o escuro e fecha quando o fogo toma a tela),
  SMAA, debanding e um modelo de lente no nosso passe HDR: aberração cromática, risco anamórfico do
  miolo do fogo, fundo tingido pela fuligem e luar espalhado pela fumaça (Henyey-Greenstein). Tudo
  ajustável no painel, em "Lente e cor"; `--tonemap=aces --lens=0 --auto-exposure=0` devolve a imagem
  do original.
- **Preset `cataclismo`** (512×256×256, 33,6 M voxels), acima do `inferno`, para captura.

![Imagem do original (esquerda) e com o pós-processamento novo (direita)](docs/media/pos-processamento-comparacao.png)

- **Velocidade em grade escalonada (MAC).** O original guarda a velocidade
  no centro das células, e medimos que a projeção de pressão só tirava metade da divergência. Com a
  velocidade nas faces a projeção fica exata: sobra 2% a 6% (o resíduo do Jacobi), o fogo contorna a
  pedra como um escoamento de verdade e as línguas de chama ficam mais nítidas. Custa 0,7 ms por passo
  no `inferno`. `--solver=colocada` volta ao solver original para comparar.

![Grade colocada (esquerda) e escalonada (direita)](docs/media/mac-comparacao.png)

| | |
|---|---|
| ![Sem e com a sombra por ray tracing](docs/media/ray-tracing-comparacao.png) | ![Fumaça saindo da boca depois do sopro](docs/media/fumaca-na-boca.png) |
| Esquerda sem, direita com ray tracing: a pedra faz sombra dentro da chama e o dragão deixa de receber luz por trás | A boca 0,6 s, 1,3 s e 2,2 s depois do sopro |

## O que mudou em relação ao original

| original (three.js + WebGPU) | Godot |
|---|---|
| kernels em TSL | compute shaders GLSL (`shaders/compute/*.comp`) no `RenderingDevice` |
| raymarch lia a profundidade do frame anterior | `CompositorEffect` lê a profundidade do frame atual e compõe no buffer HDR antes do glow |
| calor da pedra por vértice na CPU | compute shaders para qualquer malha (calor, derretimento, queima, normais, volume de distância para o fluido) |
| corpo do dragão refeito na CPU a cada frame | tubo montado no shader de vértice sobre a espinha animada |
| brasas em `instancedArray` + compute | `GPUParticles3D` com shader de partícula que lê a velocidade do fluido |
| pressão, divergência e sólido numa textura RGBA32F | pressão em R32F e o resto em RG32F: etapa de velocidade 2,7× mais rápida no `inferno` (10,7 → 4,0 ms), mesma conta |
| botão e tutorial de GPU do navegador | não se aplica: o HUD mostra a GPU em uso |

Os conceitos (fluido incompressível, duas grades, MacCormack, vorticidade, combustão com expansão,
luz pré-difundida, salto de vazio, cor de corpo negro) são os mesmos do README do original.

## Arquivos

| pasta | conteúdo |
|---|---|
| `scripts/core` | presets e layout (`fire_config.gd`), camada de compute (`gpu_kit.gd`), LUT e ruído |
| `scripts/sim` | solver de fluido, raymarch, brasas |
| `scripts/burn` | o que queima: `Burnable` (qualquer malha), `BurnableMaterial`, a pedra procedural |
| `scripts/fire_app.gd`, `scripts/main.gd` | a base das cenas (laço, argumentos, medição) e a cena do dragão |
| `scenes` | as cenas: `main.tscn` (dragão), `corredor.tscn` e `tocha.tscn` (corredor), prefabs dos alvos |
| `scripts/scene` | dragão procedural, céu e chão, câmera orbital, câmera livre (`free_camera.gd`), o corredor do castelo (`corridor.gd`) |
| `scripts/ui` | HUD e painel de ajustes |
| `shaders/compute` | kernels `.comp` (gás, velocidade, luz, volume, alvo que queima, ruído) |
| `scenes/burnables`, `assets/burnables` | prefabs dos alvos e os materiais deles (`.tres`) |
| `assets/models`, `tools/modelos` | a tora, o escudo e a tocha de parede (GLB, texturas, referências) e os scripts de Blender e TextureCraft que os refazem |
| `assets/textures/corredor`, `tools/texturas` | texturas de pedra do corredor e o script que tira os mapas PBR das imagens do Codex |
| `docs/devblog` | devblog interno, com os prints intermediários de cada etapa |
| `shaders/spatial`, `particles`, `sky`, `inc` | materiais, partículas, céu e includes |
| `tools` | sondas de teste (ray tracing, energia de luz, quadros longos) |
| `docs` | [`FISICA.md`](docs/FISICA.md) e [`FISICA.pdf`](docs/FISICA.pdf) (a física do projeto; em inglês, [`PHYSICS.md`](docs/PHYSICS.md) e [`PHYSICS.pdf`](docs/PHYSICS.pdf)), imagens em `docs/media` |
| `docs/fisica` | geradores do documento: `gerar_graficos.py` (gráficos), `gerar_comparacoes.py` (prints com e sem cada etapa), `gerar_pdf.py` (os dois PDFs), `algoritmo.d2` e `algoritmo.en.d2` (diagrama) e `divergencia-medida.txt` (medições) |

`CLAUDE.md` tem as regras de trabalho, os comandos de teste e o mapa arquivo a arquivo.
`ASSETS_LICENSES.md` registra a origem das texturas.

## Referências

Projetos que serviram de base:

- [Dracarys em three.js + WebGPU](https://github.com/alan-araya/ai.fable5_2.fire-simulation): o meu projeto Web que deu origem a este porte
- [lejrimostfa/force-field-vfx-threejs](https://github.com/lejrimostfa/force-field-vfx-threejs) (MIT): estrutura do solver do original
- [three.js `webgpu_volume_fire`](https://github.com/mrdoob/three.js/blob/dev/examples/webgpu_volume_fire.html): exemplo oficial de fogo volumétrico em TSL
- [NVIDIA FlameWorks](https://developer.nvidia.com/gtc-fire-demo) (GTC e SIGGRAPH 2014): fogo em grade na GPU com combustão e raymarch
- Ignis Divinus (CS184, Berkeley, 2025): tabela de cores de corpo negro

Documentação do Godot e especificações:

- [Compute shaders](https://docs.godotengine.org/en/latest/tutorials/shaders/compute_shaders.html), [`RenderingDevice`](https://docs.godotengine.org/en/latest/classes/class_renderingdevice.html), [Compositor](https://docs.godotengine.org/en/latest/tutorials/rendering/compositor.html), [`Texture3DRD`](https://docs.godotengine.org/en/latest/classes/class_texture3drd.html), [shaders de partícula](https://docs.godotengine.org/en/latest/tutorials/shaders/shader_reference/particle_shader.html), [ambiente e pós-processamento](https://docs.godotengine.org/en/latest/tutorials/3d/environment_and_post_processing.html)
- [GLSL_EXT_ray_query](https://github.com/KhronosGroup/GLSL/blob/main/extensions/ext/GLSL_EXT_ray_query.txt) (Khronos): ray query em compute

Artigos e estudos:

- Stam, [Stable Fluids](https://doi.org/10.1145/311535.311548), SIGGRAPH 1999
- Fedkiw, Stam e Jensen, [Visual Simulation of Smoke](https://doi.org/10.1145/383259.383260), SIGGRAPH 2001 (confinamento de vorticidade)
- Feldman, O'Brien e Arikan, [Animating Suspended Particle Explosions](https://doi.org/10.1145/1201775.882336), SIGGRAPH 2003 (expansão do gás)
- Selle et al., [An Unconditionally Stable MacCormack Method](https://doi.org/10.1007/s10915-007-9166-4), 2008
- Harlow e Welch, [grade escalonada (MAC)](https://doi.org/10.1063/1.1761178), Physics of Fluids 1965
- Bridson e Müller-Fischer, [Fluid Simulation](https://www.cs.ubc.ca/~rbridson/fluidsimulation/fluids_notes.pdf), curso da SIGGRAPH 2007
- Crane, Llamas e Tariq, [Real-Time Simulation and Rendering of 3D Fluids](https://developer.nvidia.com/gpugems/gpugems3/part-v-physics-simulation/chapter-30-real-time-simulation-and-rendering-3d-fluids), GPU Gems 3
- Henyey e Greenstein, [Diffuse Radiation in the Galaxy](https://doi.org/10.1086/144246), 1941 (espalhamento na fumaça)
- Wyman, Sloan e Shirley, [aproximações das curvas CIE 1931](https://jcgt.org/published/0002/02/01/), JCGT 2013 (cor de corpo negro)

## Licença

MIT, veja o [`LICENSE`](LICENSE). Pode usar, alterar e redistribuir à vontade, mantendo o aviso de copyright.
