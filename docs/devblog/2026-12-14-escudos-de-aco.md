# Escudos de aço no corredor

14/12/2026 · teste de sombra e reflexo do fogo (`scenes/corredor.tscn`, nó `Escudos`)

## O pedido

Uma versão nova de escudo, de aço brilhante e polido, com três ou quatro deles espalhados pelo
corredor das tochas. O objetivo é testar como o projeto desenha sombras e reflexos do fogo e da
luz.

![Os quatro escudos, cada um visto de onde a chama da tocha em frente aparece nele](media/2026-12-14-escudos/01-quatro-escudos.jpg)

## Como ficou

**O escudo.** O escudo é do tipo "heater", o de cavaleiro: topo reto, laterais retas e a ponta
de baixo feita de dois arcos. A face é quase plana (1,2 cm de abaulado), com um umbo liso um
pouco abaixo do meio e um aro de tubo escovado. O verso é uma chapa plana. A malha sai de
`tools/modelos/escudo_aco.gd`: 14.786 vértices, normais analíticas da altura da face. O prefab
é `scenes/escudo_aco.tscn`. Os quatro escudos ficam pendurados entre as pilastras, alternando as
paredes, cada um em frente a uma tocha da outra parede:

| | parede | x | tocha em frente |
|---|---|---|---|
| Escudo0 | B | 6 | 7,2 (A) |
| Escudo1 | A | 10 | 8,6 (B) |
| Escudo2 | B | 18 | 18,6 (A) |
| Escudo3 | A | 22 | 22,2 (B) |

**Três fontes de reflexo**, que o material `steel_mirror.gdshader` junta:

1. **A chama.** O fogo é desenhado depois da cena, num `CompositorEffect`, então nem o reflexo em
   espaço de tela (SSR) nem uma sonda de reflexo o enxergam. O material refaz o raymarch ao longo
   do raio refletido: atravessa os blocos da grade das tochas com as mesmas instâncias do
   raymarch, lê o gás da simulação (`FireSim.gas_texture`, nova), usa a mesma conta de emissão e
   absorção e a mesma LUT de corpo negro, e pesa o resultado pelo Fresnel do aço. São 40 passos
   por bloco atravessado, só nos pixels do escudo.
2. **O corredor.** O SSR do `Environment` (ligado no corredor) cobre o que está na tela. Fora
   dela, cada escudo tem uma `ReflectionProbe` em caixa, do piso ao teto e de parede a parede.
3. **As luzes.** A luz direcional entra pelo GGX de sempre. As `OmniLight3D` das tochas ficam de
   fora da face polida (veja abaixo).

![Só a chama refletida · só a sonda e o SSR · tudo junto](media/2026-12-14-escudos/02-tres-reflexos.jpg)

**Sombra.** Cada escudo faz sombra das luzes das tochas, que já tinham sombra. A sombra aparece
na parede ao lado, fraca, pela tocha vizinha da mesma parede:

![De lado: a chama refletida e a parede em volta](media/2026-12-14-escudos/03-de-lado.jpg)

## O que deu errado no caminho

- **O realce da luz pontual cobria a chama.** No primeiro print o reflexo da tocha era um disco
  branco estourado, igual com e sem a chama refletida. Era o especular da `OmniLight3D`, uma
  esfera de 10 cm no lugar da chama: no aço quase espelhado o Godot desenha essa esfera, e a
  exposição automática do corredor escuro estoura o disco. O material agora tem a própria
  função de luz (`light()`, GGX). As luzes pontuais só entram no aro escovado e com
  `omni_specular`, que é 0 por padrão. No lugar do disco aparece a chama de verdade, com a forma
  e o tremor da simulação.
- **A sonda não refletia nada.** Na sala de teste (`tools/reflection_probe.gd`) a sonda
  funcionava com uma esfera e falhava com o escudo. O motivo é a sonda fundir o reflexo perto das
  faces da caixa (`blend_distance`, 1 m por padrão), e o escudo fica a 10 cm da face da parede.
  Com `blend_distance = 0,05` o reflexo aparece.
- **Uma sonda saía escura.** A sonda é capturada uma vez, nos primeiros quadros. Nesse momento a
  luz das tochas, que segue a emissão da chama, ainda está quase apagada. O corredor captura as
  sondas de novo entre 2,5 e 3 s, já com as chamas acesas.
- **Onde a chama aparece.** A chama da tocha fica a ~2 m de altura. Com o escudo a 1,45 m e
  inclinado 10° para a frente, quem está de pé via o teto refletido e a chama na borda de cima.
  O escudo agora fica a 1,75 m, inclinado 2°, e a chama aparece no meio. Uma nervura vertical
  no meio da face mostrava a chama duas vezes (um espelho dobrado) e saiu. O abaulado de 4,5 cm
  encolhia a chama a um ponto e passou para 1,2 cm.

## Medidas

- Corredor no `inferno` (10 tochas), câmera no fundo: ~100 fps com ou sem os escudos
  (`--escudos=0`). Com a câmera em frente a um escudo: 65 a 90 fps.
- Os quadros de ~140 ms nos primeiros segundos acontecem igual sem os escudos: são da máquina
  (pendência conhecida).
- Sondas a 512 px: o atlas passou para 8 sondas de 512 px (`reflection_atlas/reflection_size` e
  `reflection_count` no `project.godot`), metade da memória do padrão do Godot (64 de 256 px).
- Troca de cena com Tab nos dois sentidos e troca de preset: sem `ERROR`.

![O corredor do fundo, com o escudo da direita refletindo uma tocha](media/2026-12-14-escudos/04-corredor.jpg)

## Opções

`--cam=escudo` (`--escudo=k`: a câmera onde a chama da tocha em frente aparece no meio do escudo
k), `--cam=sombra` (de lado), `--reflexo=<ganho>` (0 tira a chama refletida),
`--reflexo-passos=N`, `--ssr=0`, `--sondas=0`, `--sonda-sempre` (sonda refeita a cada quadro:
reflexo vivo e caro), `--escudos=0`, `--ssao=0`.

## O que ficou de fora

- A chama refletida não é tapada pelo que está entre o escudo e a tocha (uma pilastra, outra
  tocha): o raio refletido só procura fogo, não geometria.
- A sonda é uma foto: o corredor refletido não pisca com as tochas (só a chama, que vem da
  simulação). `--sonda-sempre` deixa vivo, mas renderiza a cena seis vezes por escudo, por quadro.
- O reflexo da chama é nítido em qualquer rugosidade. No aro escovado ele só fica mais fraco, não
  borrado.
- A fumaça refletida não recebe luz: só tapa a chama.
