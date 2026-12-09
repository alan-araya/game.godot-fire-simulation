# CLAUDE.md — Project Dracarys (Godot 4.8, GDScript + compute shaders)

Simulador de fogo 3D em tempo real: um dragão cospe fogo numa pedra até ela derreter.
Não é jogo. O que importa é a **simulação de fluido** (gás, fumaça, combustível) e as
**partículas** (brasas) rodando na GPU, vistas de qualquer ângulo.

Este projeto é o porte para Godot do `D:\Godot Global\FireDemo` (three.js + WebGPU + TSL).
O original continua sendo a referência de comportamento: na dúvida sobre uma constante ou
uma etapa do solver, leia o arquivo correspondente em `FireDemo/src` (tabela no fim).

## Alvo

- **Preset `inferno` (384×192×192, 14,2 M voxels) é o alvo principal.** Toda mudança no
  solver, no raymarch ou nas brasas é testada primeiro nele; os outros presets são adaptações.
- GPU de referência: RTX 4060 Laptop (8 GB), Forward+ com Vulkan, janela 1600×900.
  Medido em 26/11/2026 no `inferno` (MAC + pós-processamento novo): 60 passos/s de simulação, 65 a 90 fps conforme a câmera
  (60 fps com a câmera dentro da fumaça). GPU por passo: gás 2,5 ms, velocidade 4,7 ms (MAC; 4,0 na grade colocada),
  luz 1,0 a 1,2 ms (com a sombra por ray tracing; 0,8 sem), raymarch 3,5 ms. O original fazia
  29 a 35 fps nesse preset, nesta GPU.

## Comandos

Godot: `D:\Godot Global\Godot_v4.8-beta3\Godot_v4.8-beta3_win64_console.exe` (o MCP `godot` usa o mesmo).
Nos exemplos, `godot` é esse executável e os argumentos depois de `--` são do projeto
(lista completa no topo de `scripts/main.gd`).

- Rodar: `godot --path .` (ou `mcp__godot__run_project` + `mcp__godot__get_debug_output`).
- Preset: `-- --q=potato|low|medium|high|ultra|inferno`. Sem `--q`, GPU dedicada usa `inferno`.
- Screenshot sem mexer em nada:
  `-- --q=inferno --autofire=1 --cam=ref --shot=<png absoluto> --shot-after=8 --quit-after-shot`
  - `--autofire=N` cospe fogo a partir de N segundos; `--fire-for=S` solta depois de S segundos.
  - `--cam=ref|front|side|rock|top|dragon|head|cinema`, `--studio` (luz de estúdio), `--hud=0`, `--panel`.
- Série no tempo numa execução só: `--shot=<base.png> --shot-times=3,6,10,16,24 --quit-after-shot`
  grava `<base>_<t>.png` em cada instante (junte com `--cam=cinema` para variar o ângulo).
- Medir: `-- --q=inferno --autofire=1 --profile=4 --quit-after=14 > log.txt 2>&1` imprime a cada 4 s
  fps, passos/s e o tempo de GPU entre as marcas `fire:*` (gás, velocidade, luz, raymarch), o estado
  da pedra e cada quadro de mais de 50 ms (`HITCH`). Mande para arquivo e leia o arquivo.
  Com `--diag` imprime também a divergência antes e depois da projeção de pressão e o resíduo do
  Jacobi; `--jacobi=N` troca o número de iterações para comparar.
- Experimentar parâmetro do solver sem editar código: `--set=chave=valor[,chave=valor]` (chaves de `FireSim.u`).
- Comparar com e sem a sombra por ray tracing: `--rt=0`.
  A cena normal quase não tem o que fazer sombra (a diferença é pequena); `--rt-demo` põe duas colunas de
  pedra ao lado do jato só para a sombra aparecer: `-- --q=inferno --rt-demo --cam=rtdemo --autofire=1`, com e sem `--rt=0`.
- Desligar uma etapa para comparar: `--maccormack=0`, `--steps=N` (raymarch), `--look=chave=valor`
  (`FireVolumeEffect.look`), `--gi=0` (luz do fogo nos materiais). `python docs/fisica/gerar_comparacoes.py`
  refaz os prints com e sem do `docs/FISICA.md`.
- Imagem: `--tonemap=aces|agx`, `--auto-exposure=0..1`, `--lens=0` (desliga o modelo de lente),
  `--agx-exposure=`, `--agx-contrast=`, `--fullscreen`. A imagem do original é
  `--tonemap=aces --lens=0 --auto-exposure=0`: use para comparar antes de mexer em pós-processamento.
- Testes automáticos de ciclo: `--switch-to=<preset> --switch-after=S` (troca de preset em execução),
  `--window=LxA --window-after=S` (redimensiona), `--reset-after=S` (nova rocha). Depois de mexer em
  criação ou liberação de recurso de GPU, rode os três e confira que o log não tem `ERROR`.
- Isolar um problema: `--no-dragon --no-embers --no-rock --no-volume --no-sim`.
- Compute shader não roda em `--headless` (não há RenderingDevice). Teste sempre com janela.
- Depois de criar ou renomear script com `class_name`: `godot --headless --path . --import`.
- Referência exata da API desta versão: `godot --headless --doctool <pasta>` gera os XML das classes
  (assinaturas de `RenderingDevice`, `CompositorEffect`, `RenderSceneBuffersRD`...).
- `godot --path . --script tools/rt_probe.gd`: diz se a GPU expõe ray tracing no RenderingDevice e testa
  BLAS, TLAS, ray query em compute e o pipeline de ray tracing com um triângulo.
- `godot --path . --script tools/light_probe.gd -- dir|omni`: mede a energia de uma luz num plano branco.
  `godot --path . --script tools/hitch_probe.gd`: conta quadros longos numa cena vazia.

## Regras para o Claude (Fable)

1. **Não confie na memória para API de GPU.** `RenderingDevice`, formatos, bits de uso, ordem dos
   argumentos e nomes de builtin de shader mudam entre versões do Godot. Antes de usar algo que ainda
   não aparece neste repositório, confira no XML do `--doctool` ou na documentação. Vale em dobro para
   otimização de kernel: meça antes (`--profile`) e depois, e não troque um passe "porque deve ser mais rápido".
2. **Olhe o resultado.** Mudou solver, raymarch, material ou partícula: tire screenshot no `inferno` e
   abra a imagem. Compare com `docs/media/*.png` daqui e com `FireDemo/docs/media/*` (o vídeo de lá rende
   quadros com `ffmpeg -i fire-simulation.mp4 -vf fps=1/2 f_%02d.jpg`). Compilar sem erro não prova nada aqui.
3. **Leia o log inteiro depois de rodar.** Erro de shader de compute aparece só no log
   (`GpuKit` grava o fonte já expandido em `user://shader_debug/` quando a compilação falha).
4. **Um passe nunca lê e grava a mesma textura.** Cada par (`gas`, `vel`, `prs`, `light`, `far`) é
   ping-pong e toda cadeia começa e termina no índice 0, que é o que o resto do projeto lê.
5. **Um compute list por passe** (`GpuKit.run`). Juntar dispatches que leem o que o anterior gravou no
   mesmo list quebra o rastreio de uso de textura do Godot.
6. **Bindings em ordem.** `GpuKit.make_pass(shader, [..])` numera os bindings pela posição da lista;
   o `.comp` tem que declarar os mesmos números, na mesma ordem, e a lista tem que cobrir todos os
   bindings declarados (mesmo os que uma variante `#if` não usa). Mudou um, mude o outro.
7. **Blocos de uniform são std140 e existem em dois lugares.** `SimParams` (`inc/sim_common.glslinc`
   ↔ `FireSim._pack_params`), `VolumeParams` (`inc/volume_common.glslinc` ↔ `FireVolumeEffect._pack_params`),
   `RockParams` (`inc/rock_common.glslinc` ↔ `Rock._pack_params`). Só `vec4`, para não haver surpresa de alinhamento.
8. **`smoothstep` com borda invertida é indefinido em GLSL.** Nos `.comp` use `sstep(a, b, x)` do
   include; em `.gdshader` idem (`inc/surface.gdshaderinc`). O original usa bordas invertidas em vários pontos.
9. **Passo fixo de 1/60 s**, no máximo um passo por frame (dois só em frame rápido). Se a GPU não
   segura, o fogo anda em câmera lenta. Não troque por passo variável nem por vários passos por frame.
10. **Nada de laço por vértice ou por voxel em GDScript a cada frame.** A pedra (calor por vértice), o
    tubo do corpo do dragão e as brasas foram para a GPU por isso. CPU por frame fica restrita a dezenas
    ou centenas de itens (espinha do dragão, 58 espinhos, 220 gotas de lava).
11. **Leitura de volta da GPU só assíncrona** (`buffer_get_data_async`), e só para estatística (quanto
    da pedra derreteu). Leitura síncrona trava o pipeline inteiro. A única síncrona é a do ruído, na partida.
12. **Vsync fica em `mailbox`** (`project.godot`, `window/vsync/vsync_mode=3`) com `Engine.max_fps` na taxa
    do monitor. Com o vsync comum (FIFO) este notebook derruba o clock da GPU e qualquer preset cai para
    ~10 fps (medido: o tempo de GPU de cada etapa dobra ou triplica). Não volte para `vsync_mode=1`.
13. **Textura do RD usada em material ou partícula** vai embrulhada em `Texture2DRD` / `Texture3DRD`. Antes de
    liberar a textura, zere o `texture_rd_rid` do embrulho (`dispose()` de `FireSim`, `Rock`, `Embers`),
    senão o Godot tenta refazer o uniform set do material com uma textura morta.
14. GDScript, tropeços já vistos aqui: não use `:=` com valor Variant (item de Dictionary/Array);
    não chame variável de `_process`, `basis` ou outro nome de membro da classe base; chave de Dictionary
    chamada `get` colide com `Dictionary.get()` se acessada com ponto.
15. GLSL de compute: não indexe componente de vetor com variável (`v[i]`): o Godot avisa
    `OpVectorExtractDynamic is not supported yet`. Use `dot(v, eixo)`.
16. Compute shader usa a extensão **`.comp`** (includes: `.glslinc`), carregado como texto pelo
    `GpuKit`, que resolve `#include` e injeta `#define`. Não use `.glsl`: o importador do Godot tentaria
    importá-lo. Em build exportado, o filtro de exportação precisa incluir `*.comp, *.glslinc`.
17. Constantes do mundo (caixa da simulação, boca, pedra) moram em `FireConfig`. Os shaders de material
    repetem a caixa em `shaders/inc/fire_gi.gdshaderinc`, e `displaced()` da pedra existe em
    `inc/rock_common.glslinc` e em `spatial/rock.gdshader`: mudou um, mude o outro.
18. Texto de interface em português do Brasil, com acentuação.
19. **Ray tracing é opcional e a API é experimental.** Tudo que usa a TLAS passa por `RtScene` e respeita
    `rt.supported`; sem suporte (ou com `--rt=0`) `sim.rt_strength` é 0 e materiais e raymarch seguem
    iguais ao original. O que a sonda `tools/rt_probe.gd` confirmou no 4.8-beta3:
    - `tlas_build` falha se a instância não tiver `hit_sbt_range` vindo de `hit_sbt_range_alloc`, e a
      tabela só existe a partir de um pipeline de ray tracing (por isso o pipeline mínimo em `RtScene`);
    - `rayQueryEXT` funciona em compute (`GL_EXT_ray_query`, GLSL 460) com a TLAS num uniform do tipo
      `UNIFORM_TYPE_ACCELERATION_STRUCTURE`;
    - chamar `blas_build` de novo depois de mudar o buffer de vértices refaz o BLAS; depois disso a TLAS
      tem de ser refeita.
    A linha `OpTypeRayQueryKHR is not supported yet.` no log vem da reflexão do shader e não é erro.
    Antes de mexer nisso, rode a sonda: a API pode mudar entre betas.
20. **Ordem do pós-processamento.** O nosso passe (`volume_composite.comp`) escreve no buffer HDR e só
    depois vêm, por conta do Godot: exposição automática → glow → tone mapping e ajustes → SMAA → debanding.
    Tudo que é de lente e precisa de HDR (aberração cromática, risco anamórfico, cor da fuligem, vinheta,
    grão) mora no nosso passe; não ponha efeito de lente em `CanvasLayer` depois do tone mapping.
    Mudou tone mapping ou exposição: confira a cena **sem fogo** também, porque é ela que escurece primeiro.
21. **Nova fonte de gás precisa aparecer na máscara de ocupação.** Fora da máscara (`far.a`) o gás é zerado:
    quem cria gás em `gas_sources.comp` tem de somar presença em `light_gather.comp` (foi assim com a
    fumaça da boca). E fumaça fria só aparece à noite se algo a iluminar.

## Como o original virou Godot

| three.js / TSL | Godot 4.8 |
|---|---|
| `computeKernel` + `Storage3DTexture` | `.comp` (GLSL 450) + textura 3D do `RenderingDevice` principal, via `GpuKit` |
| `renderer.compute(passes)` | `RenderingServer.call_on_render_thread` → um compute list por passe |
| raymarch em compute + `RenderPipeline` | `FireVolumeEffect` (`CompositorEffect`, pós-transparente): raymarch, filtro temporal e composição direto no buffer de cor HDR, lendo a profundidade do frame atual (Z invertido) |
| bloom / ACES do three | `Environment`: glow aditivo (5 níveis × 0,6 × intensidade 0,32). Tone mapping **AgX** por padrão (exposição 0,5, contraste 1,45, saturação 1,1) com exposição automática; o ACES do original (exposição 0,9 / 0,6 / 1,8) fica em `--tonemap=aces` e no painel |
| (não existe no original) | modelo de lente em `volume_composite.comp` + `lens_bright.comp` / `lens_blur.comp`: aberração cromática, risco anamórfico, fundo tingido pela fuligem; luar com espalhamento Henyey-Greenstein no raymarch; SMAA, debanding e anisotrópico 16× |
| luzes do three (intensidade ÷ π no difuso) | energia do Godot = intensidade / π (conferido com `tools/light_probe.gd`) |
| `HemisphereLight` + luz de estúdio | `scene_ambient()` somado à emissão dos materiais (`fire_gi.gdshaderinc`) |
| `FogExp2` | névoa exp² escrita em `FOG` só no shader do chão (o Godot não tem exp² no Environment) |
| `texture3D(sim.light)` nos materiais | `Texture3DRD` + uniforms globais de shader (`fire_light_near`, `fire_light_far`, `fire_noise`, `fire_lut`, `fire_time`, `fire_breath`, `fire_studio`, `fire_gi_gain`) |
| `bumpMap(altura, escala)` | `bump_normal()` reavaliando a altura em `p + dFdx(p)` e `p + dFdy(p)` (no three o bump de altura que não vem de textura não tem efeito: os anéis dos chifres ficaram sem relevo de propósito) |
| `instancedArray` + compute (brasas) | `GPUParticles3D` com shader de partícula que amostra o campo de velocidade da simulação |
| pedra: calor por vértice na CPU | compute (`rock_*.comp`): calor, derretimento, normais, mapa de forma e estatística |
| corpo do dragão: tubo refeito na CPU | shader de vértice que monta o tubo sobre a espinha (uniform com 200 amostras) |
| ruído 3D somado em JS | `noise_gen.comp` (mesmas ondas, mesmo gerador mulberry32) |
| pressão em RGBA32F (pressão, divergência, sólido) | `prs` R32F + `rhs` RG32F (divergência e máscara de sólido em bits): mesma conta, velocidade de 10,7 para 4,0 ms no `inferno` |
| (não existe no original) | sombra da luz do fogo por ray tracing de hardware: `RtScene` (BLAS/TLAS do dragão e da pedra) + `light_rt.comp` (`rayQueryEXT`) gravam a fração do fogo visível por célula; materiais e raymarch multiplicam a luz por ela |
| (não existe no original) | fumaça leve na boca ao parar o sopro (`mouth_puff` em `sim_common.glslinc`, envelope `throat_heat` em `main.gd`) |
| `lil-gui` | painel próprio (`ui/tunables_panel.gd`), tecla G |
| botão GPU e tutorial do navegador | não se aplica: o HUD mostra a GPU em uso |

## Mapa dos arquivos

| arquivo | o que faz | original |
|---|---|---|
| `scripts/core/fire_config.gd` | presets de qualidade, layout do mundo | `config.js` |
| `scripts/core/gpu_kit.gd` | compilar `.comp`, texturas, passes, liberar RIDs | — |
| `scripts/core/blackbody.gd` | LUT de corpo negro (Planck) | `lut.js` |
| `scripts/core/noise_field.gd` + `noise_gen.comp` | ruído 3D sem divergência (Kolmogorov) | `lut.js` |
| `scripts/sim/fire_sim.gd` + `gas_*.comp`, `vel_*.comp`, `light_*.comp` | solver de fluido | `fireSim.js` |
| `shaders/compute/mac_*.comp` | velocidade em grade escalonada: advecção nas faces, centro ↔ faces, divergência e projeção | — |
| `scripts/sim/fire_volume_effect.gd` + `volume_*.comp`, `lens_*.comp` | raymarch, filtro temporal, lente e composição | `fireVolume.js`, pós de `main.js` |
| `scripts/sim/rt_scene.gd` + `light_rt.comp`, `rock_rt.comp` | cena de ray tracing (BLAS/TLAS) e sombra da luz do fogo | — |
| `shaders/compute/diag_divergence.comp` | diagnóstico da projeção de pressão (`--diag`) | — |
| `scripts/sim/rock.gd` + `rock_*.comp` + `spatial/rock.gdshader`, `lava_pool.gdshader` | pedra que derrete, lava, gotas | `rock.js` |
| `scripts/sim/embers.gd` + `particles/embers.gdshader`, `spatial/ember_draw.gdshader` | brasas | `embers.js` |
| `scripts/scene/dragon.gd`, `geo_builder.gd` + `spatial/dragon_*.gdshader` | dragão procedural | `dragon.js` |
| `scripts/scene/world_env.gd` + `sky/night_sky.gdshader`, `spatial/ground.gdshader` | céu, lua, chão, montanhas, pós | `environment.js` |
| `scripts/scene/orbit_camera.gd` | órbita, zoom, câmera cinema | `OrbitControls` |
| `scripts/ui/hud.gd`, `scripts/ui/tunables_panel.gd` | HUD e painel de ajustes | `index.html`, `lil-gui` |
| `scripts/main.gd` + `scenes/main.tscn` | cena, laço principal, entrada, argumentos de linha de comando | `main.js` |

## Simulação em uma página

Grade de gás em resolução cheia (`r` fuligem, `g` temperatura, `b` combustível, `a` taxa de queima);
velocidade e pressão em metade; luz do fogo em 1/4 (perto) e 1/8 (longe, com a máscara de ocupação no
alfa); sombra do luar em metade.

Por passo: gás = advecção MacCormack (RK2 + turbulência sub-grade) → fontes e combustão.
Velocidade (grade escalonada, `vel` = faces e `centered` = centro das células) = advecção nas faces →
centro → fontes (jato, empuxo, vento, pedra) → vorticidade → confinamento + turbulência + viscosidade →
variação de volta para as faces → divergência → Jacobi amortecido → projeção → centro.
(Na grade colocada, `--solver=colocada`: advecção → fontes → vorticidade → confinamento → divergência →
Jacobi → projeção, tudo no centro.) Por frame: TLAS da cena de sombra, sombra do luar,
coleta da luz, visibilidade do fogo por ray tracing (2 passes × 6 raios por célula, acumulados no tempo)
e difusão da luz.
A pedra atualiza a 30 Hz; as brasas, uma vez por frame com o tempo simulado no frame.

Unidades: metros e m/s; temperatura normalizada 0..2 (`LUT_TMAX`), 1 ≈ 1900 K.

## Pendências conhecidas

- Nos primeiros ~6 s de execução aparecem alguns quadros de ~140 ms. Acontece igual numa cena vazia
  (`tools/hitch_probe.gd`), então vem do Godot beta ou do driver nesta máquina, não do projeto.
- O ruído da forma da pedra usa `FastNoiseLite` (Perlin), não o `ImprovedNoise` do three: as pedras
  têm o mesmo caráter, mas não a mesma forma semente a semente.
- Não há botão de fogo para toque nem exportação configurada (`export_presets.cfg`).
- Preset `cataclismo` (512×256×256, 33,6 M voxels): roda sem erro, mas na RTX 4060 fica em ~33 fps com a
  simulação a ~33 passos/s (fogo em câmera lenta, ~55% da velocidade). GPU por passo: gás 5,1 ms,
  velocidade 15,2 ms, luz 2,6 ms, raymarch 4,3 ms. Serve para captura ou GPU mais forte.
- Sem profundidade de campo nem desfoque de movimento: o fogo não grava profundidade, então o DOF do
  Godot borraria a chama junto com o fundo que está atrás dela.
- O volume de fogo não entra no SMAA como geometria (ele é filtrado no tempo); nos presets abaixo do
  `inferno` o raymarch roda em resolução reduzida e é ampliado por bilinear simples, sem levar a
  profundidade em conta (pode vazar um halo na borda do dragão).
- **Solver de velocidade: grade escalonada (MAC) é o padrão** (`--solver=colocada` volta ao
  original para comparar). Medido com `--diag`: na grade colocada a projeção deixa ~50% da divergência com
  qualquer número de iterações (o laplaciano compacto do Jacobi não é a "divergência do gradiente" das
  diferenças centrais); na escalonada sobra 2% a 6% em todos os presets, que é o resíduo do próprio Jacobi.
  Custo no `inferno`: velocidade 4,0 → 4,7 ms por passo. O que não mexer sem medir de novo:
  - o Jacobi do MAC é **amortecido (peso 6/7)**. Com Jacobi puro todos os presets abaixo do `inferno`
    explodiam, até com o ar parado: o erro em xadrez da pressão volta para a velocidade pelo gradiente;
  - a última camada de células em +x, +y, +z é **fantasma** (pressão zero), para toda célula ter as 6 faces;
  - `expansion`, `turbulence` e `confine` têm valores menores no MAC (0,8 / 38 / 18 contra 1,6 / 55 / 26):
    com a projeção exata a expansão age por inteiro e a chama engolia a pedra;
  - as forças continuam no centro das células (`vel_sources`, `vel_curl`, `vel_confine`); só a variação
    delas vai para as faces (`mac_to_faces.comp`);
  - o laplaciano "largo" (vizinhos a 2 células) na grade colocada foi testado e desestabiliza: não tente de novo.
- Sombra por ray tracing: a grade de visibilidade tem 1/4 da resolução (células de ~17 cm no `inferno`),
  então a sombra é sempre suave; o corpo do dragão entra como tubo de baixa resolução refeito a cada 3
  frames (sem crista nem quilha) e os espinhos do dorso não entram; os alvos dos raios são pontos ao longo
  do jato e em volta da pedra, não a emissão real do gás inteiro.
- A poça de lava e as brasas não iluminam a cena (só a luz pontual do impacto acompanha o brilho da pedra).

## Arte

Texturas em `assets/textures` vieram do `FireDemo/public/textures` (geradas no Codex). Origem e
licença de cada asset em `ASSETS_LICENSES.md`: registre ali qualquer asset novo.
