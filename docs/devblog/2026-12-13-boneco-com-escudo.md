# O boneco com escudo

13/12/2026 · alvo novo na cena do dragão (tecla T, `--alvo=boneco`)

## O pedido

Um boneco de teste segurando um escudo de madeira com ferro, se protegendo do fogo. O boneco e o
escudo queimam. O boneco não pega fogo de uma vez: cada parte do corpo (pé, panturrilha, coxa,
braços, tronco, cabeça) começa verde-claro e muda de cor conforme a temperatura dela sobe, por
fogo direto ou indireto. Ele resiste a uma cuspida, mas girando o boneco (de frente, de lado, de
costas) e insistindo, as partes chegam a "pelando".

![O boneco antes do fogo](media/2026-12-13-boneco/01-antes.jpg)

## Como ficou

**Um corpo só, com partes.** O fluido lê um volume de distância por vez, escrito pelo único
`Burnable` ativo. Em vez de pôr dois corpos na simulação, o `Burnable` agora aceita partes:
cada `BurnablePart` (um nó com um `BurnableMaterial` e um nome) agrupa as malhas que queimam com
aquele material. O boneco tem 14 partes: 12 segmentos, a madeira e o ferro do escudo.

- A física de cada parte vai numa tabela dentro do bloco `BodyParams` (4 `vec4` por parte, até 24).
  O vértice guarda a parte junto com a variação (`base_jitter.w` = parte · 2 + variação), e cada
  kernel lê a física da parte do vértice.
- Partes não se soldam: cada segmento conduz calor dentro dele, como as peças de um boneco
  articulado (na segunda rodada, abaixo, as partes passaram a trocar calor onde encostam).
- `body_parts.comp` soma o calor de cada parte na GPU. O material lê a média numa textura (o
  segmento inteiro muda de cor); o HUD lê a mesma conta de volta, de forma assíncrona, e mostra a
  tabela "calor por parte".
- A malha desenhada tem uma superfície por material: a madeira usa a aparência de madeira (carvão e
  brasa nas rachaduras), o ferro a de ferro (cores de revenido) e o boneco a nova aparência "Boneco".

**O jato só aquece o que enxerga.** Antes, todo vértice virado para a boca esquentava pelo jato,
mesmo atrás de outro sólido. Agora `body_step` anda de volta na direção do jato pelo volume de
distância (`jet_light`) e corta o calor direto do que está na sombra. O boneco atrás do escudo
só esquenta pelo gás quente em volta. Na pedra, na tora e no escudo de ferro nada muda: a face
que toma o jato já enxergava a boca.

**Giro.** Com `rotatable`, `set_yaw()` gira o corpo em volta do eixo vertical da base.
`body_pose.comp` leva as posições de repouso para o buffer que os outros kernels leem, as normais
e o volume de distância são refeitos, e o calor de cada vértice vai junto. A caixa do volume cobre
o círculo do giro inteiro, para não ter de mudar de lugar. A frente do corpo (de onde sai o
clarão do impacto) é medida de novo quando o giro para. Q e E giram a 90°/s.

**Modelo.** `tools/modelos/boneco.gd` gera as malhas uma vez: cada peça é uma caixa subdividida
e deformada (sem polo, 3 a 6 vizinhos por vértice, arestas de ~2,5 cm), o aro é um toro e as
tábuas são um disco levemente abaulado. São 8.264 vértices ao todo (10.314 com o escudo maior da segunda rodada). A cena
`scenes/burnables/boneco.tscn` tem um nó por parte e pode ser editada no editor. As texturas
das tábuas e do ferro saem das referências da tocha (`tools/texturas/boneco_escudo.py`).

## Ajuste da resistência

Na primeira versão o boneco ficava "em chamas" em 7 s e a madeira pegava fogo em 1 s. Ajustes:

| | absorção do jato | aquecimento pelo gás | ignição |
|---|---|---|---|
| boneco | 0,12 → 0,07 | 0,5 → 0,3 | 0,62 → 0,7 (~300 °C) |
| madeira do escudo | 0,55 → 0,16 | 0,5 → 0,35 | 0,4 → 0,55 |

Com isso, uma cuspida de 4 s de frente deixa pernas e cabeça a ~60 °C (mornas) e o resto frio:

![Depois de uma cuspida de 4 s, de frente](media/2026-12-13-boneco/02-uma-cuspida.jpg)

De lado (`--giro=90`), 10 s de fogo deixam o lado exposto "pelando" e o outro morno. O braço que
fica na sombra do corpo esquenta bem menos (56 °C contra 203 °C):

![De lado, depois de 10 s de fogo](media/2026-12-13-boneco/03-de-lado-10s.jpg)

Girando sozinho a 20°/s durante 20 s (`--giro-vel=20`), o calor se espalha por todos os lados; a
cabeça e o tronco, que ficam acima do escudo, são os mais quentes:

![Girando, depois de 20 s de fogo](media/2026-12-13-boneco/04-girando-20s.jpg)

## Medidas

- Corpo inteiro (passo, normais, partes, volume): 0,5 ms por atualização no `inferno`.
- Troca de alvo, recomeçar, troca de preset e o corredor (a ponta da tocha usa o mesmo `Burnable`):
  sem `ERROR` no log; a pedra e a tocha ficaram iguais.

## Segunda rodada: calor proporcional, escudo maior e eventos

Na primeira versão o escudo chegava a 400-800 °C enquanto as mãos, os pés e as canelas, dentro do
mesmo fogo, ficavam em 50-90 °C. Três causas:

- **Escalas diferentes.** Cada material tinha a sua (`hud_celsius`: 400 no boneco, 900 na madeira,
  1100 no ferro), e o aquecimento pelo gás compara o calor do vértice com a temperatura do gás da
  simulação. No boneco, gás a 800 °C levava a pele a ~190 °C, com constante de tempo de 48 s.
- **Gás fraco.** Com aquecimento pelo gás 0,3 × absorção 0,07, um pé dentro do fogo subia
  ~3 °C por segundo.
- **Mãos longe do escudo** (8 cm de folga) e segmentos sem troca de calor entre si.

O que mudou:

- **Uma escala só.** Boneco, madeira e ferro usam `hud_celsius = 1600` (`Burnable.GAS_CELSIUS`):
  calor 1 do material é a temperatura 1 do gás. A pele dentro do gás tende a 85% da temperatura
  dele, com constante de tempo de ~18 s no boneco (aquecimento pelo gás 1,8 × absorção 0,03).
- **Contato entre partes.** Cada vértice guarda o vértice mais próximo de outra parte, se estiver a
  menos de 3,5 cm (na folga que sobrava no buffer de vizinhança), e troca calor com ele
  (`contact_conductance` do material). Coxa e tronco, panturrilha e coxa, e as mãos e o escudo
  trocam calor. São 4.727 dos 10.314 vértices.
- **Escudo maior.** O raio passou de 45 para 60 cm e o centro de 1,36 para 1,30 m. A sombra do escudo
  (o jato desce ~14°) cobre da cabeça às coxas; canelas e pés ficam de fora. As mãos agora seguram o
  verso do escudo.

| | absorção | gás | contato | ignição | calor máximo |
|---|---|---|---|---|---|
| boneco | 0,03 | 1,8 | 0,8 | 0,24 (~400 °C) | 0,4 (~660 °C) |
| madeira do escudo | 0,045 | 1,2 | 0,3 | 0,19 (~320 °C) | 0,6 (~980 °C) |
| ferro do escudo | 0,03 | 1,0 | 1,5 | não queima | 1,0 |

Uma cuspida de 4 s, de frente, agora deixa as canelas a 140-170 °C ("muito quente"), coxas e pés
a 105-130 °C, cabeça a ~140 °C, braços a 45-60 °C e o tronco a ~57 °C. As mãos sobem de 55 para
100 °C nos segundos seguintes, pelo escudo, que pegou fogo e continua queimando:

![Uma cuspida de 4 s, de frente, depois da recalibração](media/2026-12-13-boneco/05-cuspida-recalibrada.jpg)

De lado (`--giro=90`), sem o escudo na frente, o lado exposto passa de 200 °C em 4 s e pega fogo
com 10 s; o pé do lado de trás fica "quente":

![De lado, depois de 10 s de fogo](media/2026-12-13-boneco/06-de-lado-recalibrado.jpg)

Com 8 s seguidos de frente, tudo que fica fora da sombra do escudo pega fogo (cabeça, coxas,
canelas) e o tronco fica em ~90 °C:

![De frente, 8 s de fogo](media/2026-12-13-boneco/07-frente-8s.jpg)

**Eventos.** O boneco serve de modelo para outros projetos, então ele avisa quando o fogo o
atinge. `body_parts.comp` passou a medir, por parte, o gás logo fora da pele (médio e máximo), o
jato direto (com a sombra) e a fração da pele dentro do fogo. A leitura volta de forma assíncrona e
o `Burnable` emite sinais na thread principal: `fire_hit` / `fire_hit_ended`, `part_state_changed`
(frio, morno, quente, muito quente, pelando, em chamas), `part_ignited` / `part_extinguished` e
`parts_heated` (toda leitura, para dano contínuo). Cada `BurnablePart` emite os seus também.

- "Atingido" exige gás acima de ~260 °C na pele **e** jato de frente ou 8% da pele no fogo. A
  primeira tentativa usava só o jato analítico, que inclui o abraço das chamas: todas as partes
  eram "atingidas" antes de o fogo chegar.
- O fogo só "sai" de uma parte depois de 0,4 s abaixo dos limites. Mesmo assim, chamas do escudo
  aceso lambem os braços em episódios de ~1 s, e cada um vira um par de eventos.
- `FireReceiver` liga os sinais e tem um método vazio para cada um. O prefab traz o
  `ReceptorFogo` (`BonecoFireReceiver`), um exemplo com vida por segmento, dano acima de 60 °C,
  `part_lost` e `knocked_down` (cabeça ou tronco a zero). `--eventos` imprime cada evento no log.

## O que ficou de fora

- A madeira só recua 3 cm: o escudo carboniza e queima, mas não fura.
- O boneco não se mexe, não cai e não se encolhe atrás do escudo (o `knocked_down` só avisa).
- O jato direto ainda é a conta analítica do original (feixe gaussiano em volta do eixo), com a
  sombra pelo volume de distância; a velocidade do gás não entra no aquecimento.
