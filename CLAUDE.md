# CLAUDE.md — AnyFire (Godot 4.8, GDScript + compute shaders)

Fogo simulado na GPU, em duas partes que não dependem uma da outra:

- **AnyFire** (`addons/anyfire/`): o addon para a comunidade, com solver próprio, prefabs, perfis e sons. As cenas de
  exemplo estão em `scenes/anyfire/`. Tudo sobre ele está na seção "AnyFire", abaixo.
- **Dracarys** (o resto do código: `scripts/sim`, `scripts/burn`, `shaders/compute`): a simulação grande em que o projeto
  começou e que lhe deu o nome até dezembro de 2026 ("Project Dracarys"). Um dragão cospe fogo num alvo (pedra, tora de
  madeira, escudo de ferro ou um boneco de teste atrás de um escudo de madeira com ferro, tecla T; Q/E giram o boneco)
  até ele derreter, virar cinza ou ficar em brasa. A outra cena dela é `scenes/corredor.tscn`: um corredor de castelo com
  dez tochas de parede, percorrido com câmera livre (WASD + mouse). Fora a seção "AnyFire", este arquivo fala dela.

O projeto abre no menu (`scenes/menu.tscn`), Tab passa para a próxima cena e Esc volta. A pasta local (`GodotFireDemo`) e o
repositório no GitHub (`game.godot-fire-simulation`) continuam com os nomes antigos.
Não é jogo. O que importa é a **simulação de fluido** (gás, fumaça, combustível) e as
**partículas** (brasas) rodando na GPU, vistas de qualquer ângulo.

A Dracarys é o porte para Godot do `D:\Godot Global\FireDemo` (three.js + WebGPU + TSL).
O original continua sendo a referência de comportamento dela: na dúvida sobre uma constante ou
uma etapa do solver, leia o arquivo correspondente em `FireDemo/src` (tabela no fim).

Documentos: `README.md` / `README.pt-BR.md` (o projeto), `addons/anyfire/README.md` (manual do addon, em inglês),
`docs/DRACARYS.md` / `.pt-BR.md` (a simulação grande), `docs/PHYSICS.md` / `docs/FISICA.md` (a física dela, com PDF gerado por
`docs/fisica/gerar_pdf.py`), `docs/devblog/` (interno, em português).

## Alvo

- **Na Dracarys, o preset `inferno` (384×192×192, 14,2 M voxels) é o alvo principal.** Toda mudança no
  solver, no raymarch ou nas brasas é testada primeiro nele; os outros presets são adaptações.
- GPU de referência: RTX 4060 Laptop (8 GB), Forward+ com Vulkan, janela 1600×900.
  Medido em 26/11/2026 no `inferno` (MAC + pós-processamento novo): 60 passos/s de simulação, 65 a 90 fps conforme a câmera
  (60 fps com a câmera dentro da fumaça). GPU por passo: gás 2,5 ms, velocidade 4,7 ms (MAC; 4,0 na grade colocada),
  luz 1,0 a 1,2 ms (com a sombra por ray tracing; 0,8 sem), raymarch 3,5 ms. O original fazia
  29 a 35 fps nesse preset, nesta GPU.

## Comandos

Godot 4.8 stable: `D:\Godot Global\Godot_4.8_Engine\Godot_v4.8-stable_win64_console.exe` (o MCP `godot` usa o mesmo
motor, `Godot_v4.8-stable_win64.exe`). Até 12/12/2026 o projeto rodou na 4.8-beta3; as medidas e sondas citadas abaixo
com data anterior são dela.
Nos exemplos, `godot` é esse executável e os argumentos depois de `--` são do projeto
(lista completa no topo de `scripts/fire_app.gd`).

- Rodar: `godot --path .` (ou `mcp__godot__run_project` + `mcp__godot__get_debug_output`).
- Preset: `-- --q=potato|low|medium|high|ultra|inferno`. Sem `--q`, GPU dedicada usa `inferno`.
- Cena: `--cena=dragao|corredor` ou uma das do AnyFire (`SceneCatalog`), ou o arquivo direto:
  `godot --path . scenes/corredor.tscn -- ...`. Idioma da interface: `--lang=en|pt|es` (só naquela execução).
  No corredor: `--tochas=N` (as N primeiras de `Tochas`), `--cam=corredor|tocha|fundo|perto|cinema`,
  `--cam=grade` (depuração: a grade sem a transformação das instâncias, com a ponta original visível),
  `--luz=<ganho>`, `--luz-segue=<m>` (só as luzes das tochas a menos de m metros da câmera andam com a chama),
  `--nevoa=<densidade>` (névoa volumétrica, padrão 0,025), `--ssil=0`, `--ssao=0`. O `--profile` imprime `TOCHAS` (emissão e centro de cada bloco).
  Escudos de aço (teste de sombra e reflexo): `--cam=escudo` (`--escudo=k`: a chama da tocha em frente no meio do escudo k),
  `--cam=sombra`, `--reflexo=<ganho>` (0 tira a chama refletida), `--reflexo-passos=N`, `--ssr=0`, `--sondas=0`,
  `--sonda-sempre`, `--escudos=0`.
  Os parâmetros de escala da tocha também aceitam `--set=` (`body_scale`, `noise_freq`, `noise_rate`).
  `--passeio[=s]` anda sozinho com WASD e mouse simulados (`Corridor.TOUR`): teste da câmera livre e vídeo
  (`--write-movie <avi> --fixed-fps 60` antes do `--`).
- Screenshot sem mexer em nada:
  `-- --q=inferno --autofire=1 --cam=ref --shot=<png absoluto> --shot-after=8 --quit-after-shot`
  - `--autofire=N` cospe fogo a partir de N segundos; `--fire-for=S` solta depois de S segundos.
  - `--cam=ref|front|side|rock|alvo|top|dragon|head|cinema`, `--studio` (luz de estúdio), `--hud=0`, `--panel`.
  - `--alvo=rocha|tora|escudo|boneco` escolhe o corpo que queima (tecla T troca; `--next-after=S` troca sozinho).
  - Boneco: `--giro=<graus>` (0 de frente, 90 de lado), `--giro-vel=<graus/s>` gira sozinho (Q/E na mão),
    `--cam=boneco` (três quartos, fora do jato). O `--profile` imprime `PARTES` (por segmento: °C, `*` se em chamas,
    °C do gás mais quente na pele (`·` sem fogo), jato direto médio). `--eventos` imprime os eventos do fogo (`EVENTO`).
- Série no tempo numa execução só: `--shot=<base.png> --shot-times=3,6,10,16,24 --quit-after-shot`
  grava `<base>_<t>.png` em cada instante (junte com `--cam=cinema` para variar o ângulo).
- Medir: `-- --q=inferno --autofire=1 --profile=4 --quit-after=14 > log.txt 2>&1` imprime a cada 4 s
  fps, passos/s e o tempo de GPU entre as marcas `fire:*` (gás, velocidade, luz, raymarch), o estado
  do alvo (`ALVO`: consumido, calor, °C, aceso) e cada quadro de mais de 50 ms (`HITCH`). Mande para arquivo e leia o arquivo.
  Com `--diag` imprime também a divergência antes e depois da projeção de pressão e o resíduo do
  Jacobi; `--jacobi=N` troca o número de iterações para comparar. O `--diag` também lê o volume de
  distância do alvo (`DIAG corpo`) e grava duas fatias dele em `user://body_slice.png` (vermelho dentro, azul fora).
  Na cena do dragão imprime ainda `DIAG eixo` (temperatura do gás e velocidade em x numa reta que atravessa o alvo)
  e grava cortes da temperatura em `user://gas_slice.png` (horizontal) e `gas_slice_v.png` (vertical): é como se
  vê se o fogo atravessa o alvo. `--cam=atras` e `--cam=perfil` olham o alvo de trás e de lado.
- Experimentar parâmetro do solver sem editar código: `--set=chave=valor[,chave=valor]` (chaves de `FireSim.u`).
- Comparar com e sem a sombra por ray tracing: `--rt=0`.
- Desligar uma etapa para comparar: `--maccormack=0`, `--steps=N` (raymarch), `--look=chave=valor`
  (`FireVolumeEffect.look`), `--gi=0` (luz do fogo nos materiais). `python docs/fisica/gerar_comparacoes.py`
  refaz os prints com e sem do `docs/FISICA.md`.
- Imagem: `--tonemap=aces|agx`, `--auto-exposure=0..1`, `--lens=0` (desliga o modelo de lente),
  `--agx-exposure=`, `--agx-contrast=`, `--fullscreen`. A imagem do original é
  `--tonemap=aces --lens=0 --auto-exposure=0`: use para comparar antes de mexer em pós-processamento.
- Testes automáticos de ciclo: `--switch-to=<preset> --switch-after=S` (troca de preset em execução),
  `--window=LxA --window-after=S` (redimensiona), `--reset-after=S` (nova rocha), `--cena-after=S` (troca de cena; teste nas duas cenas). Depois de mexer em
  criação ou liberação de recurso de GPU, rode os três e confira que o log não tem `ERROR`.
- Isolar um problema: `--no-dragon --no-embers --no-rock --no-volume --no-sim`.
- Compute shader não roda em `--headless` (não há RenderingDevice). Teste sempre com janela.
- Depois de criar ou renomear script com `class_name`: `godot --headless --path . --import`.
- Referência exata da API desta versão: `godot --headless --doctool <pasta>` gera os XML das classes
  (assinaturas de `RenderingDevice`, `CompositorEffect`, `RenderSceneBuffersRD`...).
- `godot --path . --script tools/rt_probe.gd`: diz se a GPU expõe ray tracing no RenderingDevice e testa
  BLAS, TLAS, ray query em compute e o pipeline de ray tracing com um triângulo.
- `godot --path . --script tools/light_probe.gd -- dir|omni`: mede a energia de uma luz num plano branco.
  `godot --path . --screen N --script tools/hitch_probe.gd -- [--s=20] [--modo=0|3|4] [--carga=N]`: conta quadros longos
  numa cena vazia (0 janela, 3 tela cheia, 4 tela cheia exclusiva), para separar travada da máquina de travada do projeto.
  `godot --path . --script tools/reflection_probe.gd -- <pasta> [escuro] [cena]`: a `ReflectionProbe` reflete no aço?

## AnyFire (addon para a comunidade)

`addons/anyfire/` é autocontido: não usa nada do resto do projeto, não precisa de autoload nem de compositor, e tem de
funcionar copiado sozinho para um projeto vazio. Código e comentários dele em inglês; os das cenas de exemplo, em português.
O menu lista as cenas de `SceneCatalog`; com argumentos depois de `--` ele nem aparece (`--cena=<id>`; sem `--cena` abre o
dragão; `--menu` força o menu).

**Como funciona**

- `AnyFire` (nó) queima como `AnyFireVolume` (3D, um solver por fogo), como `AnyFireCards` (2D: todas as chamas numa textura
  array; as paradas com o mesmo perfil dividem a camada) ou, sem compute shader, como `AnyFireFallback`. `AnyFireServer`
  cria-se sozinho, dá o passo fixo de 1/60 s (até dois por quadro; seis no modo sem compute, que é barato), escolhe quem é
  volume (os `max_volumes` mais próximos) e respeita `max_cells` e `max_shadows`.
- Volume: gás em resolução cheia (`r` fuligem, `g` temperatura, `b` combustível, `a` taxa de queima), velocidade MAC em
  metade, luz em 1/4 e máscara de blocos em 1/16 (`light_blocks.glsl`), que é o que o raymarch pula. O desenho é um shader
  espacial comum numa caixa (`anyfire_volume.gdshader`): funciona no editor, em sonda e em qualquer viewport.
- O raymarch reparte as amostras entre os quatro pixels do quad (derivadas `Fine`). De perto (`soften`), cada pixel lê o gás
  num canto da célula, **sempre o mesmo**: trocar de canto a cada passo pontilha a chama fina. No contorno de um objeto na
  frente do fogo as duas coisas são desligadas (`share`), senão o contorno fica pontilhado. Mexeu nisso, olhe ampliado:
  `bancada.gd --n=1 --dist=0.9 --bars` com uma variante de referência (`step_scale=0.05,max_steps=6000`). Calcular a média de
  duas amostras por passo (trapézio) foi testado e **rejeitado**: custa mais e o erro fica igual ou maior.
- `trail` esfria o gás que chega ainda aceso à parede da caixa (tocha balançada, vento): ele termina em ponta, não num corte.
- Bloco de parâmetros em dois lugares: `vol_common.glslinc` ↔ `AnyFire._pack` (28 `vec4` + 8 colisores × 5; `em_x.w` é o calor
  guardado no miolo, `core_heat`; `time.w` é a célula do passo anterior dividida pela atual; `em_sweep.w` é o ritmo em que a
  bola da explosão cresce) e `card_common.glslinc` ↔ `AnyFire._pack_card`. Mudou um, mude o outro.
- **Explosão** = fluido + partículas calculadas.
  - Fluido: forma `BLAST` (bola com gomos que incha durante `duration`, `AnyFireProfile.swell`) numa **caixa que abre**
    (`start_size`, `growth_*`) sempre com as mesmas células: nasce com detalhe fino e a fumaça tem onde subir. O que o passo
    anterior deixou (gás e velocidade antes da advecção) está na caixa antiga: leia com `PREV_SIZE`/`PREV_CELL`, nunca `SIZE`.
  - `AnyFireBlast` (faíscas, terra, cacos, pedaços em chamas, poeira, clarão): cada camada é uma malha, e o shader de vértice
    acha cada peça só pela idade da explosão (`anyfire_blast.gdshaderinc`). Não há sistema de partículas: segue a câmera lenta
    e é igual nos três renderizadores. As camadas translúcidas são desenhadas duas vezes, atrás e na frente do fogo.
  - `finished` espera os foguinhos do chão. Um fogo que dorme (longe ou fora da tela) nunca veria o gás sumir: acaba após 3 s.
  - Números medidos em vídeos reais: `docs/devblog/2026-12-23-explosao.md`.
- `size` escala por Froude (o tempo vai com a raiz do tamanho): fogo pequeno é rápido, grande é lento. O mesmo perfil tem de
  parecer igual a 20, 60, 145 e 400 fps.
- Vento: `AnyFireServer.wind` somado aos nós `AnyFireWind` (`wind_at`).
- **O que custa caro não é só o fluido, são as luzes.** O Godot redesenha o mapa de sombra quando a luz se mexe, e refaz os
  pares luz-objeto de tudo em volta; quem tem `TIME` e `discard` no material redesenha todo quadro. Por isso a luz de fogo parado
  anda a cada 0,05 s (com sombra) ou 0,12 s (cartão), e cartão longe da câmera é cuidado um quadro em três (`_may_rest`).
- **No Mobile e no Compatibility cada malha recebe só 8 luzes pontuais**: as mais próximas do centro dela, mesmo com energia zero
  (medido). Luz sem uso fica `visible = false`, e perto de uma explosão as pequenas se apagam (`AnyFireServer.outshone`). Mexeu em
  luz, olhe o chão nos três renderizadores.
- No editor `VisibleOnScreenNotifier3D.is_on_screen()` é sempre falso: `_on_screen()` testa o tronco da câmera do editor.
- As rampas de corpo negro ficam num cache estático (`AnyFireProfile._ramps`), limpo quando o servidor sai da árvore.
- **Objetos que queimam** (`AnyFireBurnable`): campo 3D de calor e combustível em volta da malha (`burn_step.glsl`), que alimenta
  um `AnyFire` e carboniza, recorta ou apaga pelo material (`anyfire_burnable.gdshaderinc`). O carvão é preso ao objeto
  (`mesh_to_field`), não ao mundo. Fogo 3D acende pelo gás; fogo 2D ou sem compute, por uma linha do emissor até a ponta (`_touch_card`).
- **Escala de nó**: `Basis.get_scale()` é negativa em nó espelhado e pode ser zero (objeto que surge crescendo). Use sempre `.abs()`
  e trate o zero como "não está aí": `affine_inverse()` de escala zero enche o log, e um NaN na caixa mata o fogo.

**Sem compute shader** (Compatibility, web): `AnyFireFallback` desenha chamas de ruído e `AnyFireBurnSpots` queima o objeto na
CPU com 24 a 40 pontos, com os mesmos sinais, luzes, fagulhas e sons; não há fumaça simulada. Esse renderizador espera sRGB em
`ALBEDO`/`EMISSION` (`OUTPUT_IS_SRGB`): use `to_srgb` de `anyfire_output.gdshaderinc`. O ritmo da queima foi acertado contra o
simulado (`SPREAD`). A bola da explosão são 96 tufos (`AnyFireBlast.ball`). Ali, material translúcido com luz é redesenhado
somando uma vez por luz com sombra (vira branco): os tufos são `unshaded` e recebem sol e fogo por uniform. As luzes com sombra
somam em sRGB, então só uma explosão por vez faz sombra. Chão de um quadrado só com 200 m ou mais não recebe a sombra das luzes
pontuais: subdivida o plano (as cenas usam 8×8). Teste com `--rendering-method gl_compatibility --disable-vsync` (OpenGL não tem mailbox, e com vsync comum
este notebook cai para ~10 fps).

**Ao mexer**

- Mudou um `.glslinc`? Apague `.godot/imported/*.glsl-*` e rode `--import`: o Godot não reimporta os `.glsl` que o incluem.
- Todo `@export` e sinal do addon tem comentário `##` (é a ajuda do editor). Mudou comportamento, mude o
  `addons/anyfire/README.md`; os trechos de código dele foram rodados num projeto vazio, nos dois renderizadores.
- Antes de dizer que ficou mais rápido, meça a mesma cena antes e depois: `--profile=4` imprime fps, tempo de GPU do desenho e da
  simulação, volumes e células. Não leia fps de execução que grava screenshot.

**Ferramentas**

- Ver um perfil: `godot --path . --script tools/anyfire/lab.gd -- --profile=torch --mode=both --times=2,2.1 --sheet=2 --out=<png sem extensão>`
  (`--move=swing|circle|fly`, `--wind=`, `--day`, `--floor`, `--obj=<glb>`, `--prefab=<nome>`, `--set=chave=valor`).
- Comparar versões do shader no mesmo estado do fluido: `tools/anyfire/bancada.gd` (`--variants=`).
- Mexeu no que acende os objetos? `tools/anyfire/contato.gd` mede em quanto tempo uma caixa pega fogo conforme a distância
  (`-- torch 1`, `-- vizinhas`): 3D, 2D e Compatibility têm de concordar.
- Mexeu na API do addon (`AnyFire`, `AnyFireBurnable`, explosão, projétil)? Rode `tools/anyfire/api.gd` nos três renderizadores
  (comandos no topo dele): chama cada função no `_ready()` e antes de o nó entrar na árvore, e diz OK ou FALHOU. Num projeto
  vazio o vsync é o comum, e o teste falha por lentidão: use `--disable-vsync --max-fps 60`.
- Mexeu na explosão? `tools/anyfire/explosao.gd` detona com passo fixo e grava uma folha nos instantes pedidos
  (`--fixed-fps 60 ... --times=0.05,0.2,0.5,1.2,2.6 --sheet=5`, `--noite`, `--y=<altura>`, `--set=`, `--exp=`, `--profile-ms`).
  Olhe também a câmera lenta e os três renderizadores. As imagens das partículas saem de `tools/anyfire/sprites.py`.
- Cenas: `scenes/anyfire/*.tscn`, scripts em `scripts/demos/`. Argumentos no topo de `fire_demo.gd` (`--auto --shot= --profile=
  --lentos= --sem= --sombras= --filtro=`). `cem_tochas` usa o filtro de sombra mais barato.
- Mouse e teclado simulados em qualquer cena: `--input="1:move:0.5,0.5; 1.2:click; 2:sclick:0.4,0.6; 3:shot:<png>; 4:quit"`
  (`EntradaSimulada`; `sclick` e `sdown` são com Shift).
- Janela (`scripts/ui/janela.gd`): interface que cresce com a janela, 3D limitado a 2,1 M de pixels (1,44 M na Dracarys), F11 = tela
  cheia exclusiva, aviso quando a imagem congela.
- `tools/cenas/gerar_anyfire.gd` + `gerar_cenas.gd` geraram prefabs e cenas: não rode com `--forcar` por cima de cena editada. Para
  gravar uma instância dentro de outra cena sem perder a ligação: `instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)`.
- Modelos: `tools/modelos/anyfire/gerar.sh` e `anyfire_cenario/faz.sh` (Blender). Depois de refazer um modelo rode
  `tools/modelos/glb_externo.py` (tira as texturas de dentro do GLB) e `tools/modelos/texturas_import.py` (compressão de vídeo),
  e então `--import`.
- Sons: `python tools/anyfire/sons.py` (síntese pura; o cabeçalho conta o que funcionou). Mudou um som, ouça.
- Imagens: `tools/cenas/miniaturas.sh` (menu e README), `folha_prefabs.sh`, `filme.sh` (animação do README). Os três aceitam nomes
  para refazer só uma parte; explosão e bola variam a cada execução: tire algumas e escolha.
- Textos: `python tools/i18n/conferir.py` acusa texto sem tradução.

## Regras para o Claude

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
   `BodyParams` (`inc/body_common.glslinc` ↔ `Burnable._pack_params`; a física de cada material mora na tabela
   `part`, 4 vec4 por parte, `MAX_PARTS` = 24 nos dois lados). Só `vec4`, para não haver surpresa de
   alinhamento. Campo de bloco não pode ter nome de tipo GLSL (`mat2`, `mat3` quebram a compilação).
8. **`smoothstep` com borda invertida é indefinido em GLSL.** Nos `.comp` use `sstep(a, b, x)` do
   include; em `.gdshader` idem (`inc/surface.gdshaderinc`). O original usa bordas invertidas em vários pontos.
9. **Passo fixo de 1/60 s**, no máximo um passo por frame (dois só em frame rápido). Se a GPU não
   segura, o fogo anda em câmera lenta. Não troque por passo variável nem por vários passos por frame.
10. **Nada de laço por vértice ou por voxel em GDScript a cada frame.** O alvo (calor por vértice), o
    tubo do corpo do dragão e as brasas foram para a GPU por isso. CPU por frame fica restrita a dezenas
    ou centenas de itens (espinha do dragão, 58 espinhos, 220 gotas de lava).
11. **Leitura de volta da GPU só assíncrona** (`buffer_get_data_async`), e só para estatística (quanto
    do alvo derreteu). Leitura síncrona trava o pipeline inteiro. A única síncrona é a do ruído, na partida
    (e as de diagnóstico do `--diag`). Laço por vértice na CPU só uma vez, ao montar o alvo (soldar, vizinhança).
12. **Vsync fica em `mailbox`** (`project.godot`, `window/vsync/vsync_mode=3`) com `Engine.max_fps` na taxa
    do monitor. Com o vsync comum (FIFO) este notebook derruba o clock da GPU e qualquer preset cai para
    ~10 fps (medido: o tempo de GPU de cada etapa dobra ou triplica). Não volte para `vsync_mode=1`. O editor tem
    a sua própria opção (Editor Settings → Interface → Editor → Display → V-Sync Mode): em Enabled, a prévia de uma cena
    com cinco fogos anda a 3 ou 4 fps; em Mailbox, a ~145.
13. **Textura do RD usada em material ou partícula** vai embrulhada em `Texture2DRD` / `Texture3DRD`. Antes de
    liberar a textura, zere o `texture_rd_rid` do embrulho (`dispose()` de `FireSim`, `Burnable`, `Embers`),
    senão o Godot tenta refazer o uniform set do material com uma textura morta.
14. GDScript, tropeços já vistos aqui: não use `:=` com valor Variant (item de Dictionary/Array);
    não chame variável de `_process`, `basis` ou outro nome de membro da classe base; chave de Dictionary
    chamada `get` colide com `Dictionary.get()` se acessada com ponto.
15. GLSL de compute: não indexe componente de vetor com variável (`v[i]`): o Godot avisa
    `OpVectorExtractDynamic is not supported yet`. Use `dot(v, eixo)`.
16. Compute shader usa a extensão **`.comp`** (includes: `.glslinc`), carregado como texto pelo
    `GpuKit`, que resolve `#include` e injeta `#define`. Não use `.glsl`: o importador do Godot tentaria
    importá-lo. Em build exportado, o filtro de exportação precisa incluir `*.comp, *.glslinc`.
17. Constantes do mundo (caixa da simulação, boca, posição do alvo) moram em `FireConfig`. Os shaders de material
    repetem a caixa em `shaders/inc/fire_gi.gdshaderinc`, e `displaced()` do alvo (modos escorre, erode, cede)
    existe em `inc/body_common.glslinc` e em `shaders/inc/burnable_deform.gdshaderinc`: mudou um, mude o outro.
18. **Texto de interface em inglês no código; o próprio texto é a chave da tradução** (`translations/pt_BR.po` e `es.po`,
    com acentuação). O padrão é inglês e o menu escolhe o idioma (`Idioma`, guardado em `user://settings.cfg`). Texto novo:
    escreva em inglês com `tr()`, acrescente nos dois `.po` e rode `tools/i18n/conferir.py`. Número na tela passa por
    `Idioma.num()` (vírgula ou ponto). Mensagem de console e argumentos continuam em português.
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

22. **Alvos que queimam são `Burnable` + `BurnableMaterial` + prefab** (`scenes/burnables/`). Um só fica ativo e
    escreve o volume de distância que a simulação lê (`FireSim.body_tex`, 64³, caixa alinhada aos eixos em
    `FireSim.body`); trocar de alvo guarda o estado do anterior. O volume sai dos vértices (jump flooding) e o
    sinal dentro/fora vem de uma varredura por coluna (`body_resolve.comp`): o sinal pela normal do vértice
    mais próximo errava longe da pele e criava sólido solto no ar, no caminho do jato. Para um alvo novo:
    modelo fechado (2-variedade, normais para fora), arestas de 2 a 4 cm, 10 a 30 mil vértices depois de
    soldar, com o centro na altura do jato (~1,35 m) e do tamanho do jato (~2 m) se for para desviá-lo; um
    `.tres` de material; um prefab; uma entrada em `BURNABLES`. A pedra mantém o centro e o raio nominais do
    original (`RockBody`), porque o fogo foi ajustado em volta deles.
    **Partes:** malhas dentro de um `BurnablePart` usam o material dele (o boneco tem um por segmento, mais a
    madeira e o ferro do escudo). O vértice guarda a parte em `base_jitter.w` (parte · 2 + variação: use
    `part_of` / `jitter_of`, nunca o `.w` direto) e cada kernel lê a física com `g_part`; `displaced()` recebe a
    parte. Partes não se soldam; trocam calor só onde encostam (vértice da outra parte a menos de 3,5 cm, guardado
    na folga da vizinhança, `nb[i * NB_STRIDE + NB_MAX + 1]`, com `contact_conductance` do material). O calor médio
    de cada parte e o fogo que a toca (gás logo fora da pele, jato direto, fração da pele no fogo) saem de
    `body_parts.comp` (textura `parts_tex` para o material, leitura assíncrona para o HUD e os sinais).
    Desenho: uma superfície por material.
    **Escala:** o aquecimento pelo gás compara o calor do vértice com a temperatura do gás. Partes que dividem o
    mesmo fogo e precisam ser comparáveis (boneco, madeira e ferro do escudo) usam `hud_celsius = 1600`
    (`Burnable.GAS_CELSIUS`): calor 1 = gás 1. Pedra, tora, escudo e tocha mantêm as escalas antigas.
    **Eventos:** `Burnable` emite `fire_hit`, `fire_hit_ended`, `part_state_changed`, `part_ignited`,
    `part_extinguished` e `parts_heated` no quadro seguinte à leitura (nunca no callback da GPU, que roda na
    thread de render); cada `BurnablePart` emite os seus. `FireReceiver` é o modelo de quem recebe (o boneco traz
    `BonecoFireReceiver`, com vida por segmento). As faixas (frio → em chamas) moram em `BurnablePart.STATE_*`.
    **Giro:** com `rotatable`, `set_yaw()` gira em volta do eixo vertical da base; `body_pose.comp` leva as
    posições de repouso (`_rest_buf`) para `Static`, e o resto dos kernels não sabe do giro. A malha desenhada fica
    em repouso com a transformação no nó, e o shader volta as normais lidas das texturas com `pose_inv`.
    **Sombra do jato:** `body_step` só aquece direto o que enxerga a boca, andando pelo volume de distância
    (`jet_light` em `inc/body_heat.glslinc`, dividido com `body_parts`); o boneco atrás do escudo esquenta pelo gás
    em volta e pelo contato com o escudo.
23. **Cenas são arquivos `.tscn` com a raiz derivada de `FireApp`** (`scripts/fire_app.gd`): argumentos, preset, GPU,
    simulação, raymarch, HUD, medição e screenshots ficam na base; cada cena preenche os ganchos `_scene_*`
    (`main.gd` = dragão, `scene/corridor.gd` = corredor). A raiz precisa dos nós `Camera`, `WorldEnvironment`,
    `StudioKey` e `HUD`; a lista de cenas do menu e da tecla Tab é `SceneCatalog.SCENES`. Troca de cena é
    `change_scene_to_file` e troca de preset é `reload_current_scene`: tudo de GPU se solta no `_exit_tree`.
    No corredor o salão (`Salao`) e as tochas (filhas de `Tochas`, instâncias de `scenes/tocha.tscn`) são nós da
    cena: mexa no editor. Cada tocha visível (até 16, sem escala) ganha um bloco da grade; o código só acrescenta a
    ponta (cópia da malha do `Burnable`) e guia a `Luz` de cada uma. A câmera é `FreeCamera`, presa no espaço medido
    de `Piso`, `Teto`, `ParedeA`/`ParedeB`, `Entrada`/`Fundo`. `tools/cenas/gerar_corredor.gd` gerou a primeira
    versão das cenas; não o rode com `--forcar` por cima de cena editada.
24. **Corredor: várias tochas numa grade só.** `Corridor.sim_quality` divide a grade em blocos ao longo de x
    (`FireSim.tiles`, `TILE_W` no shader), um por tocha, longe da cena (`Corridor.SIM_ORIGIN`). As bordas de cada
    bloco são abertas (`sponge`), o volume do corpo se repete em todos os blocos (`body_tiled`) e o raymarch desenha
    cada bloco no lugar da sua tocha (`FireVolumeEffect.instances`, transformação mundo → simulação rígida, até 16).
    Espessuras em volta do corpo multiplicam `BODY_SCALE` e o ruído da turbulência usa `NOISE_FREQ` / `NTIME`: o
    dragão usa 1 em tudo, e qualquer número novo de distância em volta do corpo ou de período de ruído tem que passar
    por eles. A luz do fogo nos materiais (`fire_gi`) e o ray tracing ficam desligados no corredor (a grade não está
    no lugar da cena); quem ilumina são as `OmniLight3D` das tochas, guiadas por `tile_light.comp`.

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
| pedra: calor por vértice na CPU | compute (`body_*.comp`): calor, derretimento, queima, normais, volume de distância e estatística, para qualquer malha (pedra, tora, escudo) |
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
| `scripts/sim/rt_scene.gd` + `light_rt.comp`, `body_rt.comp` | cena de ray tracing (BLAS/TLAS) e sombra da luz do fogo | — |
| `shaders/compute/diag_divergence.comp` | diagnóstico da projeção de pressão (`--diag`) | — |
| `scripts/burn/burnable.gd` + `body_*.comp` + `spatial/burnable.gdshader`, `lava_pool.gdshader` | corpo que queima (genérico): calor, derretimento, queima e erosão por vértice, volume de distância para o fluido, poça, gotas | `rock.js` |
| `scripts/burn/burnable_material.gd` + `assets/burnables/*.tres` | física e aparência de cada material (pedra, madeira, ferro) | — |
| `scripts/burn/rock_body.gd` | a pedra procedural (um `Burnable` com a malha gerada) | `rock.js` |
| `scenes/burnables/*.tscn` | prefabs dos alvos (Burnable + modelo + material); a lista da tecla T está em `main.gd` (`BURNABLES`) | — |
| `scripts/burn/burnable_part.gd` + `body_parts.comp`, `body_pose.comp`, `inc/body_heat.glslinc` | parte com material próprio (segmento do boneco), faixas de temperatura e sinais da parte; calor e fogo por parte; giro do corpo; calor do jato e do gás na pele | — |
| `scripts/burn/fire_receiver.gd`, `boneco_fire_receiver.gd` | modelo de quem recebe os eventos do fogo (sobrescreva os `_on_*`); o do boneco dá vida a cada segmento | — |
| `scenes/burnables/boneco.tscn` + `tools/modelos/boneco.gd`, `assets/burnables/boneco*.tres`, `tools/texturas/boneco_escudo.py` | boneco de teste (12 segmentos) com escudo de madeira e ferro: malhas procedurais geradas uma vez; aparência "Boneco" (`look` 3) no `burnable.gdshader` | — |
| `assets/models/tora`, `assets/models/escudo` + `tools/modelos/` | modelos (Codex + Blender + TextureCraft) e os scripts que os refazem | — |
| `scripts/sim/embers.gd` + `particles/embers.gdshader`, `spatial/ember_draw.gdshader` | brasas | `embers.js` |
| `scripts/scene/dragon.gd`, `geo_builder.gd` + `spatial/dragon_*.gdshader` | dragão procedural | `dragon.js` |
| `scripts/scene/world_env.gd` + `sky/night_sky.gdshader`, `spatial/ground.gdshader` | céu, lua, chão, montanhas, pós | `environment.js` |
| `scripts/scene/orbit_camera.gd` | órbita, zoom, câmera cinema | `OrbitControls` |
| `scripts/ui/hud.gd`, `scripts/ui/tunables_panel.gd` | HUD e painel de ajustes | `index.html`, `lil-gui` |
| `scripts/fire_app.gd` | base das cenas: laço principal, entrada comum, argumentos de linha de comando, medição | `main.js` |
| `scripts/main.gd` + `scenes/main.tscn` | a cena do dragão: alvos, jato, brasas, luzes do fogo | `main.js` |
| `scenes/corredor.tscn` + `scripts/scene/corridor.gd`, `tile_light.comp` | corredor do castelo: salão e tochas como nós; no código, grade em blocos, instâncias do raymarch, luzes que seguem a chama, passeio automático | — |
| `scenes/tocha.tscn` + `spatial/spark.gdshader` | uma tocha de parede: modelo, luz, fagulhas, fuligem | — |
| `scenes/escudo_aco.tscn` + `spatial/steel_mirror.gdshader`, `assets/materials/aco_polido.tres`, `tools/modelos/escudo_aco.gd` | escudo de aço polido (nó `Escudos` do corredor): reflete a chama simulada (raymarch ao longo do raio refletido, `Corridor._setup_steel`), o corredor (SSR + `ReflectionProbe` própria) e faz sombra das tochas | — |
| `scripts/scene/free_camera.gd` | câmera livre do corredor (WASD, Q/E, Shift, mouse) | — |
| `tools/cenas/gerar_corredor.gd` + `assets/materials/corredor` | gerou as duas cenas e os materiais de pedra (uma vez) | — |
| `scenes/burnables/tocha_ponta.tscn`, `assets/burnables/tocha.tres`, `assets/models/tocha` | a ponta da tocha (Burnable, nasce acesa: `start_heat`) e o modelo (suporte, cabo, ponta) | — |
| `assets/textures/corredor` + `tools/texturas/corredor.py` | pedra da parede, piso, teto e decalque de fuligem | — |
| `docs/devblog/` | devblog interno: cada etapa com os prints intermediários. Guarde ali os prints de cada trabalho grande | — |

## Simulação em uma página

Grade de gás em resolução cheia (`r` fuligem, `g` temperatura, `b` combustível, `a` taxa de queima);
velocidade e pressão em metade; luz do fogo em 1/4 (perto) e 1/8 (longe, com a máscara de ocupação no
alfa); sombra do luar em metade.

Por passo: gás = advecção MacCormack (RK2 + turbulência sub-grade) → fontes e combustão.
Velocidade (grade escalonada, `vel` = faces e `centered` = centro das células) = advecção nas faces →
centro → fontes (jato, empuxo, vento, alvo) → vorticidade → confinamento + turbulência + viscosidade →
variação de volta para as faces → divergência → Jacobi amortecido → projeção → centro.
(Na grade colocada, `--solver=colocada`: advecção → fontes → vorticidade → confinamento → divergência →
Jacobi → projeção, tudo no centro.) Por frame: TLAS da cena de sombra, sombra do luar,
coleta da luz, visibilidade do fogo por ray tracing (2 passes × 6 raios por célula, acumulados no tempo)
e difusão da luz.
O alvo atualiza a 30 Hz (o volume de distância a 10 Hz); as brasas, uma vez por frame com o tempo simulado no frame.

Unidades: metros e m/s; temperatura normalizada 0..2 (`LUT_TMAX`), 1 ≈ 1900 K.

## Pendências conhecidas

- Corredor (`inferno`, 10 tochas, 1600×900): 91-101 fps, 60 passos/s; GPU por passo: corpo 0,4 ms, gás 2,0-2,8 ms,
  velocidade 1,9 ms, raymarch ~1 ms; o resto é a cena (10 luzes pontuais com sombra, SSAO, SSIL, névoa). As dez pontas
  dividem o mesmo estado de queima (acendem e se consomem juntas); as chamas não enxergam a parede (o gás sobe livre);
  as fagulhas são partículas do Godot, sem ler a velocidade da simulação.
- Escudos de aço do corredor (14/12/2026): o fogo é desenhado depois da cena (`CompositorEffect`), então nem o SSR nem a
  `ReflectionProbe` o enxergam; a chama refletida vem do próprio material (`steel_mirror.gdshader`), que lê
  `FireSim.gas_texture` com as instâncias do raymarch. Ela não é tapada por geometria (pilastra, outra tocha). O realce
  especular das `OmniLight3D` fica fora da face polida (`omni_specular` = 0): no aço ele virava um disco branco em cima da
  chama. A sonda precisa de `blend_distance` pequeno (o escudo encosta na face da caixa) e é capturada de novo aos 2,5 s
  (antes disso a luz das tochas ainda está apagada). Custo: nenhum medível da câmera do fundo; 65-90 fps de frente.

- Congeladas de 0,2 a 0,5 s, umas dez em 15 s, só na **tela do próprio notebook** (tela 2 do Godot) com o jogo em janela ou em
  tela cheia comum, até numa cena vazia (`tools/hitch_probe.gd`): a imagem da RTX passa pela composição do Windows para chegar
  ali. Em monitor externo ou em tela cheia exclusiva (F11) não acontece. Meça desempenho num monitor externo (`--screen 0`).
- O ruído da forma da pedra usa `FastNoiseLite` (Perlin), não o `ImprovedNoise` do three: as pedras
  têm o mesmo caráter, mas não a mesma forma semente a semente.
- Não há botão de fogo para toque nem exportação configurada (`export_presets.cfg`).
- Preset `cataclysm` (512×256×256, 33,6 M voxels): roda sem erro, mas na RTX 4060 fica em ~33 fps com a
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
  do jato e em volta do alvo, não a emissão real do gás inteiro.
- A poça de lava e as brasas não iluminam a cena (só a luz pontual do impacto acompanha o brilho do alvo).
- **Fonte de gás ou de velocidade ao longo do jato tem de respeitar `jet_clear()`** (`sim_common.glslinc`): o sopro é
  pintado até depois do centro do alvo e o fogo do impacto é uma bolha de ~1 m. Sem a sombra do corpo, o escudo (fino)
  tinha fogo e jato dos dois lados (11/12/2026, `docs/devblog/2026-12-11-escudo-vazando.md`). A sombra segue o
  volume de distância: furo ou metal que cedeu reabre o caminho.
- Corpo mais fino que ~2 células de velocidade (17 cm no `inferno`) vaza no fluido: a advecção a 34 m/s
  pula 0,57 m por passo. Chapa fina precisa de `solid_margin` no material (o escudo usa 5 cm de cada lado).
- O alvo não cai nem tomba: a tora consumida afina por erosão e vira cinza no lugar; o ferro derretido
  desce na vertical (modo "cede").
- Boneco (13/12/2026, recalibrado): uma cuspida de 4 s de frente deixa canelas a ~170 °C, coxas e pés a 105-130 °C,
  cabeça a ~140 °C e tronco e braços (na sombra do escudo de 60 cm) a 45-60 °C; nada do boneco acende, a madeira do
  escudo acende e continua queimando, e as mãos esquentam por contato com ela. De lado, o lado exposto passa de
  200 °C em 4 s e pega fogo com 10 s. A madeira só recua 3 cm (o escudo não fura) e o boneco não se mexe nem cai.
  O corpo inteiro custa 0,2 a 0,7 ms por atualização.

## Arte

Texturas em `assets/textures` vieram do `FireDemo/public/textures` (geradas no Codex). A tora e o escudo
(`assets/models/`) foram feitos com Codex (referências e texturas), Blender (`tools/modelos/*.py`) e
TextureCraft (`tools/modelos/texturizar.sh`). Origem e
licença de cada asset em `ASSETS_LICENSES.md`: registre ali qualquer asset novo.
