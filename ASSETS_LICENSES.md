# Origem e licença dos assets

| asset | origem | licença / observação |
|---|---|---|
| `assets/textures/rock.png` | copiado de `FireDemo/public/textures`; gerado no Codex (GPT image) para o projeto original | do autor (Alan Araya) |
| `assets/textures/ground.png` | idem | do autor |
| `assets/textures/scales.png` | idem | do autor |
| `assets/textures/belly.png` | idem (escudos da barriga, sem emenda) | do autor |
| `assets/textures/wing.png` | idem (membrana da asa, sem emenda) | do autor |
| `icon.svg` | desenhado à mão neste projeto (SVG) | do autor |
| dragão, pedra, montanhas | geometria procedural gerada em código (`scripts/scene/dragon.gd`, `scripts/sim/rock.gd`, `scripts/scene/world_env.gd`) | do autor |
| ruído 3D e LUT de corpo negro | gerados na partida (`noise_gen.comp`, `scripts/core/blackbody.gd`) | do autor |
| `docs/media/*.png` | capturas deste projeto | do autor |
| fontes do HUD | fontes do sistema (Georgia / Times New Roman, Cascadia Mono / Consolas) via `SystemFont`, mais a fonte padrão do Godot | nada é redistribuído no projeto |

Nenhum asset de terceiros é distribuído com o projeto.

## Código de referência

- A estrutura do solver (duas grades, MacCormack só no gás, fuligem a partir do calor perdido, raymarch
  em compute com filtro temporal) segue o estudo do projeto
  [lejrimostfa/force-field-vfx-threejs](https://github.com/lejrimostfa/force-field-vfx-threejs) (MIT),
  como no original em three.js.
- Engine: Godot 4.8 (MIT).
