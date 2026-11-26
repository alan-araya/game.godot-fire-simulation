# 🔥 Dracarys (Godot)

**Simulação de fogo 3D em tempo real no Godot 4.8, com compute shaders**

Porte para Godot do [Dracarys em three.js + WebGPU](https://github.com/alan-araya/ai.fable5_2.fire-simulation). Um dragão cospe fogo numa pedra até
ela derreter. O fogo não é sprite nem sistema de partículas: é uma **simulação de fluido 3D** (gás
quente, fumaça e combustível) rodando inteira na GPU, renderizada por **raymarching volumétrico** com a
cor de um corpo negro aquecido. As brasas são partículas de GPU arrastadas pelo próprio campo de
velocidade do fluido.

**Autor:** Alan Araya. Código e porte produzidos pelo Claude Fable 5.2 em sessões do Claude Code.

| | |
|---|---|
| ![Dragão cuspindo fogo, de perfil](docs/media/inferno-perfil.png) | ![De frente, com a fumaça iluminada pelo fogo](docs/media/inferno-frontal.png) |
| De perfil, preset `inferno` (14,2 M voxels) | De frente: fumaça iluminada pelo próprio fogo |
| ![Pedra incandescente derretendo](docs/media/inferno-rocha.png) | |
| A pedra racha, brilha e escorre em lava | |

## Rodar

Precisa do Godot 4.8 (testado no 4.8-beta3), renderizador Forward+ e uma GPU com Vulkan.
Abra a pasta no editor e aperte F5, ou rode pela linha de comando a partir da pasta do projeto:

```powershell
godot --path .
```

| Tecla | Ação |
|---|---|
| `ESPAÇO` (segurar) | cuspir fogo |
| arrastar / scroll | orbitar / zoom (botão direito desloca o alvo) |
| `C` | câmera cinema (órbita automática) |
| `R` | nova rocha |
| `L` | luz de estúdio (para ver o dragão e a pedra fora da noite) |
| `G` | painel de ajustes (fluido, aparência do gás, cena) |
| `H` | ocultar HUD |
| `Esc` | sair |

### Qualidade

Clique no nome do preset no canto superior direito, ou passe `-- --q=<preset>` na linha de comando.
Sem escolha, GPU dedicada começa no `inferno`, GPU integrada no `low`.

| preset | grade de gás | voxels | passos do raymarch | advecção do gás | fps (RTX 4060 Laptop, 1600×900) |
|---|---|---|---|---|---|
| potato | 96×48×48 | 0,2 M | 40 | semi-Lagrangiana | 240 (limite do monitor) |
| low | 128×64×64 | 0,5 M | 56 | semi-Lagrangiana | 240 |
| medium | 192×96×96 | 1,8 M | 72 | MacCormack | 240 |
| high | 256×128×128 | 4,2 M | 96 | MacCormack | ~190 |
| ultra | 320×160×160 | 8,2 M | 128 | MacCormack | ~220 |
| **inferno** | 384×192×192 | 14,2 M | 176, resolução cheia | MacCormack | 75 a 105 (60 dentro da fumaça) |

Em todos a simulação fica em 60 passos por segundo. O original em three.js fazia 29 a 35 fps no
`inferno` nesta mesma GPU.

### Linha de comando

Os argumentos do projeto vêm depois de `--` (lista completa no topo de `scripts/main.gd`):

```powershell
godot --path . -- --q=inferno --autofire=1 --cam=ref --profile=4
```

`--profile=N` imprime a cada N segundos o fps, os passos por segundo e o tempo de GPU de cada etapa.

## O que mudou em relação ao original

| original (three.js + WebGPU) | Godot |
|---|---|
| kernels em TSL | compute shaders GLSL (`shaders/compute/*.comp`) no `RenderingDevice` |
| raymarch lia a profundidade do frame anterior | `CompositorEffect` lê a profundidade do frame atual e compõe no buffer HDR antes do glow |
| calor da pedra por vértice na CPU | compute shaders (calor, derretimento, normais, mapa de forma) |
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
| `scripts/sim` | solver de fluido, raymarch, pedra, brasas |
| `scripts/scene` | dragão procedural, céu e chão, câmera orbital |
| `scripts/ui` | HUD e painel de ajustes |
| `shaders/compute` | kernels `.comp` (gás, velocidade, luz, volume, pedra, ruído) |
| `shaders/spatial`, `particles`, `sky`, `inc` | materiais, partículas, céu e includes |
| `tools` | sondas de teste (energia de luz, quadros longos) |

`CLAUDE.md` tem as regras de trabalho, os comandos de teste e o mapa arquivo a arquivo.
`ASSETS_LICENSES.md` registra a origem das texturas.

## Referências

- [lejrimostfa/force-field-vfx-threejs](https://github.com/lejrimostfa/force-field-vfx-threejs) (MIT): estrutura do solver
- Stam, "Stable Fluids", SIGGRAPH 1999
- Crane et al., "Real-Time Simulation and Rendering of 3D Fluids", GPU Gems 3
- Fedkiw et al. 2001 (confinamento de vorticidade); Selle et al. 2008 (MacCormack); Feldman & O'Brien 2003 (expansão do gás)
