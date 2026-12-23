# A Física por trás do AnyFire

**Como simular fogo em GPU no Godot com altíssimo nível de fidelidade e realismo**

*[English version](PHYSICS.md) · [PDF](FISICA.pdf)*

> O AnyFire nasceu de um projeto Web do mesmo autor:
> **[Dracarys em three.js + WebGPU](https://github.com/alan-araya/ai.fable5_2.fire-simulation)**.
> A [cena Dracarys](DRACARYS.pt-BR.md), o porte dele para o Godot, segue o solver, as constantes e a
> cena de lá, etapa por etapa, e acrescenta a grade escalonada, a sombra por ray tracing e o
> pós-processamento de cinema. Os números e os prints abaixo são dessa cena; os fogos do
> [addon](../addons/anyfire/README.md) rodam a mesma física em caixas pequenas.

![O dragão cuspindo fogo no preset inferno](media/inferno-perfil.png)

O fogo do AnyFire não é um vídeo nem uma animação pronta. É **ar quente simulado**
com equações usadas para estudar escoamentos. A tela mostra o resultado dessas contas.

Cada quadro resolve, ao mesmo tempo:

- **um fluido quase incompressível**, que é o ar empurrado pelo sopro;
- **uma reação de combustão**: o combustível queima, libera calor e solta fumaça;
- **a luz que um corpo quente emite** (lei de Planck), que dá a cor da chama;
- **o caminho da luz dentro da fumaça** (transporte radiativo), que dá o volume;
- **80 mil brasas** carregadas pelo vento da própria simulação;
- **uma pedra que esquenta, racha e derrete**.

## Em números

| | preset `inferno` |
|---|---|
| células de gás simuladas | **14,2 milhões** (384 × 192 × 192) |
| passos de simulação por segundo | **60**, com passo fixo de 1/60 s |
| atualizações de pressão por segundo | **4,2 bilhões** (1,77 M células × 40 iterações × 60) |
| até **253 milhões** de passos de raio por quadro | 1600 × 900 pixels × 176 passos |
| quadros por segundo (RTX 4060 Laptop) | **65 a 90**; o original em three.js fazia 29 a 35 |

O Godot 4.8 chama 35 programas de cálculo em GLSL, executados na GPU.

---

## 1. O mundo: uma caixa de ar dividida em cubinhos

A cena cabe numa caixa de **16 × 8 × 8 metros**, dividida em células. Cada uma guarda
fuligem, temperatura e combustível. Outra grade guarda a velocidade do ar.

Nem tudo precisa da mesma resolução. O gás ocupa a grade mais densa. A velocidade
usa metade dessa resolução; a luz próxima, um quarto. Uma grade ainda menor marca
as regiões ocupadas para o desenho pular o ar vazio.

![As quatro grades e quantas células cada uma tem](fisica/grades.png)

| grade | resolução no `inferno` | o que guarda |
|---|---|---|
| gás | 384 × 192 × 192 | fuligem, temperatura, combustível, taxa de queima |
| velocidade e pressão | 192 × 96 × 96 | velocidade do ar (nas faces das células) e pressão |
| luz perto | 96 × 48 × 48 | luz do fogo já espalhada pelo volume |
| luz longe e máscara | 48 × 24 × 24 | luz de longo alcance e "aqui tem gás ou não" |

A temperatura é normalizada de 0 a 2. O valor 1 representa cerca de 1900 K;
o valor 2, 3000 K.

---

## 2. O ar: as equações de Navier-Stokes

O ar carrega seu próprio movimento. O sopro, o vento e o calor também o empurram.
A simulação impede que ele se comprima, mas permite expansão onde há queima.

As equações de Navier-Stokes resumem esse comportamento. Aqui, a expansão $e$
entra como uma exceção à condição de incompressibilidade:

$$
\frac{\partial \mathbf{u}}{\partial t} + (\mathbf{u}\cdot\nabla)\,\mathbf{u} = -\nabla p + \nu\,\nabla^2 \mathbf{u} + \mathbf{f}
\qquad\qquad
\nabla\cdot\mathbf{u} = e
$$

| termo | nome | o que significa no fogo |
|---|---|---|
| $(\mathbf{u}\cdot\nabla)\mathbf{u}$ | advecção | o ar carrega o próprio movimento: o sopro continua andando |
| $-\nabla p$ | pressão | o ar foge de onde está apertado; é isso que o torna incompressível |
| $\nu\nabla^2\mathbf{u}$ | viscosidade | suaviza a velocidade; o efeito aumenta com a temperatura |
| $\mathbf{f}$ | forças | o jato, o empuxo do ar quente, o vento, a pedra |
| $e$ | expansão | o gás que queima ocupa mais espaço e empurra o ar em volta |

### As forças

**Empuxo.** O ar quente sobe e a fumaça pesada desce:

$$
f_y = \beta\,T - w\,s
\qquad (\beta = 3{,}4,\; w = 0{,}05)
$$

em que $T$ é a temperatura e $s$ é a fuligem.

**Confinamento de vorticidade** (Fedkiw, Stam e Jensen, 2001). A grade enfraquece
redemoinhos pequenos. Esta força mede o giro do ar
($\boldsymbol{\omega} = \nabla\times\mathbf{u}$) e o reforça:

$$
\mathbf{f}_{\text{conf}} = \varepsilon\,h\,(\mathbf{N}\times\boldsymbol{\omega}),
\qquad
\mathbf{N} = \frac{\nabla\lvert\boldsymbol{\omega}\rvert}{\lVert\nabla\lvert\boldsymbol{\omega}\rvert\rVert}
$$

Assim, as línguas de fogo se enrolam em vez de formar um tubo liso.

**Turbulência fina.** Um campo de ruído **sem divergência** cria giros sem comprimir
o ar. Sua força cresce com a temperatura, a fuligem e a velocidade.

**A pedra.** O programa remove a velocidade que aponta para dentro da pedra.
O ar precisa contorná-la.

---

## 3. Carregar as coisas com o vento: advecção

Para saber o que chegará a um ponto, a simulação segue o vento para trás e lê o gás
na posição de origem.

Esse é o método **semi-Lagrangiano** (Stam, 1999). A advecção continua estável mesmo
com o jato a 34 m/s.

$$
q^{\,n+1}(\mathbf{x}) = q^{\,n}\big(\mathbf{x} - \mathbf{u}\,\Delta t\big)
$$

O gás usa dois meios passos (Runge-Kutta de 2ª ordem) para acompanhar a curva do vento.

O método simples borra a fumaça. Do preset `medium` para cima, o **MacCormack** (Selle et
al., 2008) reduz essa perda: avança, volta e corrige metade do erro medido.

$$
\hat\phi = A(\phi),\qquad
\bar\phi = A^{-1}(\hat\phi),\qquad
\phi^{\,n+1} = \hat\phi + \tfrac{1}{2}\big(\phi - \bar\phi\big)
$$

A correção fica entre os valores das 8 células de origem. Isso evita criar gás onde
não havia nenhum.

---

## 4. Não deixar o ar ser comprimido: pressão e projeção

Após os empurrões, algumas regiões acumulam ar. A pressão redistribui esse fluxo,
respeitando a expansão da chama. O programa calcula a pressão e corrige a velocidade:

$$
\nabla^2 p = \nabla\cdot\mathbf{u}^{*} - e
\qquad\Longrightarrow\qquad
\mathbf{u} = \mathbf{u}^{*} - \nabla p
$$

O método de **Jacobi** repete uma média dos 6 vizinhos 40 vezes por passo no `inferno`.
A GPU calcula todas as células em paralelo. Aqui, $b_i$ é a divergência corrigida
pela expansão e $h$ é a largura de uma célula:

$$
p_i \leftarrow (1-\omega)\,p_i + \omega\,\frac{\sum_{\text{6 vizinhos}} p_j - h^2\,b_i}{6},
\qquad \omega = \tfrac{6}{7}
$$

### A grade escalonada

O projeto original guarda a velocidade no **centro** das células. Nas medições, esse
arranjo removeu só **metade** da compressão, mesmo com mais iterações. O cálculo da
pressão e o da velocidade tratam de modo diferente um padrão alternado, como um xadrez.

A **grade escalonada (MAC)**, de Harlow e Welch (1965), guarda cada componente da
velocidade numa **face** da célula, onde o ar passa. Assim, pressão e fluxo usam a
mesma diferença entre células. A compressão restante acompanha o erro do Jacobi,
que cai pela metade quando se dobram as iterações.

![Divergência que sobra depois da projeção, medida nos dois arranjos](fisica/divergencia.png)

*Medido no `inferno` com `--diag`: média de três leituras com o fogo aceso.*

Na prática, o fogo passou a contornar a pedra como um escoamento de verdade, e as línguas
de chama ficaram mais nítidas.

![Grade colocada (esquerda) e escalonada (direita)](media/mac-comparacao.png)

O peso $\omega = 6/7$ amortece o erro em xadrez. Sem ele, esse erro voltava à
velocidade e todos os presets menores se tornavam instáveis, até com o ar parado.

---

## 5. O fogo: combustão

O dragão injeta combustível quente. Acima da temperatura de ignição, ele queima e
aquece o gás. Ao esfriar, o gás lento produz fuligem, que forma a fumaça.

Na reação de cada célula, a cada passo:

$$
\begin{aligned}
q &= \min\!\big(F,\; k\,\Delta t\;S_{\mathrm{ign}}(T)\big) && \text{quantidade que queima}\\
F &\leftarrow F - q && \text{o combustível acaba}\\
T &\leftarrow T + H\,q && \text{a queima libera calor}\\
T &\leftarrow \max\!\big(0,\;T\,e^{-c\,(1+1{,}2\,\ell)\,\Delta t} - 0{,}4\,T^4\,\Delta t\big) && \text{esfria por contato e por radiação}\\
s &\leftarrow \big[s + Y\,\Delta T_{\text{perdido}}\;\ell\;\big(1 - S_{\mathrm{quente}}(T)\big)\big]e^{-d\,\Delta t} && \text{surge fuligem, que também se dissipa}
\end{aligned}
$$

- $S_{\mathrm{ign}}$ sobe de 0 a 1 entre $T=0{,}1$ e $T=0{,}28$; $S_{\mathrm{quente}}$
  faz o mesmo entre $T=0{,}35$ e $T=0{,}95$.
- $\ell$ se aproxima de 1 no gás **lento** e de 0 no rápido. $\Delta T_{\text{perdido}}$
  é a queda de temperatura nesse passo. Assim, o miolo do jato tende a ficar limpo.
- O termo $T^4$ aproxima a perda radiativa: corpos mais quentes perdem mais calor.
- A queima também alimenta a expansão $e$ da seção 2 (Feldman, O'Brien e Arikan, 2003):
  o gás que queima empurra o ar em volta, e a chama "infla".

O gráfico mostra uma célula isolada, sem vento, sob essas regras:

![Combustível, temperatura e fuligem de uma célula queimando](fisica/combustao.png)

No jato rápido, o combustível acaba em 0,3 s e quase não resta fumaça. Fora dele,
a queima deixa fuligem que demora segundos para sumir.

---

## 6. A cor do fogo: radiação de corpo negro

Um corpo muito quente emite luz. Em um corpo negro ideal, a temperatura determina
a cor: vermelho nas regiões frias, laranja e amarelo nas mais quentes. A lei de
Planck descreve a luz emitida em cada comprimento de onda:

$$
B(\lambda, T_{\mathrm K}) = \frac{2hc^2}{\lambda^5}\;\frac{1}{e^{hc/(\lambda k_B T_{\mathrm K})} - 1}
$$

Aqui, $T_{\mathrm K}$ é a temperatura em kelvin. O código soma amostras de 380 a 780 nm
e pondera pela sensibilidade do olho humano (CIE 1931). Depois converte para RGB,
ajusta a saturação e grava 256 cores numa tabela. Cada amostra de gás consulta essa tabela.

![A cor e o brilho do fogo para cada temperatura](fisica/lut-corpo-negro.png)

O brilho físico total cresce com $T_{\mathrm K}^4$, e ainda mais rápido na faixa
visível. Para caber numa imagem em tempo real, o código comprime a intensidade.
Na fórmula abaixo, $T$ volta a ser a temperatura normalizada:

$$
I(T) = \operatorname{smoothstep}(0{,}1,0{,}4;T)\;T^{2{,}2}\,\big(1 + 0{,}9\,T^2\big)
$$

A curva começa a acender acima de $T=0{,}1$, cerca de 910 K. Abaixo disso, o gás
permanece escuro; o ponto de Draper fica perto de 800 K.

### A luz que o fogo joga na cena

O fogo ilumina a fumaça, o dragão, a pedra e o chão. Para espalhar essa luz pelo
volume, cada célula recebe parte da luz das vizinhas. A fuligem reduz essa parcela:

$$
L_i \leftarrow E_i + \tau_i\;\overline{L}_{\text{vizinhos}},
\qquad \tau_i = 0{,}992\,e^{-0{,}1\,(1{,}9s_i+0{,}4T_i)h}
$$

Quando há suporte a **ray tracing por hardware**, cada célula lança raios até o fogo
e estima quanto dele enxerga. Assim, dragão e pedra projetam sombras nessa luz.

---

## 7. Desenhar o volume: transporte radiativo

Para desenhar o fogo, um raio sai da câmera por pixel e atravessa a caixa em até
176 passos no `inferno`. Em cada passo ele soma a emissão e a luz espalhada pelo gás.
A absorção reduz a luz que vem de trás, conforme Beer-Lambert:

$$
C = \sum_{i} \big(L_i + E_i\big)\,\big(1 - e^{-\sigma_i\,\Delta l}\big)\,\mathcal{T}_i,
\qquad
\mathcal{T}_{i+1} = \mathcal{T}_i\,e^{-\sigma_i\,\Delta l}
$$

- $E_i$ vem da tabela de corpo negro; $L_i$ reúne luz do fogo e da lua espalhada
  pela fumaça. Emissão e absorção se acumulam juntas, dando corpo à chama espessa.
- A extinção é $\sigma=0{,}9\dfrac{\rho^2}{\rho+0{,}35}+4{,}5T\operatorname{smoothstep}(0{,}12,0{,}34;T)$,
  com $\rho=1{,}9s$. Fumaça rala quase some; fumaça densa ganha contorno.
- O raio para na profundidade da cena, de modo que o fogo passa por trás do dragão.
- Quando a máscara diz que a região está vazia, o raio pula sem ler a grade de gás.

### O luar na fumaça: espalhamento de Henyey-Greenstein

A fumaça espalha mais luz para a frente do que para os lados. Olhando na direção da lua,
a borda da fumaça acende; de costas para ela, escurece.

$$
p_{\mathrm{rel}}(\theta) = \frac{1 - g^2}{\big(1 + g^2 - 2g\cos\theta\big)^{3/2}},
\qquad g = 0{,}35
$$

![Para onde a fumaça espalha o luar](fisica/fase-hg.png)

O fator $p_{\mathrm{rel}}$ tem média 1 entre as direções, como no shader.

Cada pixel começa o raio num ponto aleatório que muda a cada quadro (uma sequência de
razão áurea). Isso troca faixas visíveis por um ruído fino, que um **filtro temporal**
média entre quadros.

---

## 8. Brasas: partículas no vento

Cada brasa acompanha o vento da simulação, cai, tremula e quica no chão. A GPU
atualiza sua velocidade assim:

$$
\mathbf{v} \leftarrow \mathbf{v} + \big(\mathbf{u}_{\text{fluido}} - \mathbf{v}\big)\,\min(1,\;3{,}2\,\Delta t) + \big(\mathbf{r} + \mathbf{g}\big)\,\Delta t,
\qquad g = -2{,}6\ \text{m/s}^2
$$

São 80 mil partículas na GPU. Elas nascem no impacto, dentro do jato e na pedra
incandescente, e cada uma lê a velocidade do fluido na própria posição. No chão, a brasa
perde metade da velocidade horizontal e quica com 30% da vertical.

---

## 9. A pedra que derrete

Cada um dos cerca de 20 mil vértices da pedra guarda calor e grau de derretimento.
O calor passa aos vizinhos, aumenta no impacto do jato e diminui com o tempo:

$$
h \leftarrow h + \underbrace{(\bar h_{\text{vizinhos}}-h)\min(1,\;2{,}2\,\Delta t)}_{\text{condução}}
+ \underbrace{Q_{\text{jato}}\,\Delta t}_{\text{impacto}}
- \underbrace{h\,(0{,}035+0{,}11\,h)\,\Delta t}_{\text{perda para o ar}}
$$

$$
\text{se } h > 0{,}72:\qquad m \leftarrow m + 0{,}16\,(h-0{,}72)\,\Delta t
$$

$Q_{\text{jato}}$ é maior nas faces viradas para o sopro, e a perda para o ar diminui
enquanto o jato bate. Acima de $h = 0{,}72$ a pedra derrete ($m \to 1$) e escorre. A
forma nova também muda o obstáculo que o ar contorna.

### Madeira e ferro: a mesma conta, outro material

A pedra é um dos corpos que queimam (a tecla T troca o alvo). As regras acima valem para qualquer
malha; o material (um arquivo `.tres`) muda os números e liga dois comportamentos.

**Madeira (a tora).** Conduz pouco, então a superfície esquenta sozinha, e também esquenta pelo gás
quente em volta: as chamas que sobem acendem a madeira de cima. Acima da ignição ($h > 0{,}32$,
cerca de 300 °C) o vértice acende ($b \to 1$) e a queima se sustenta e consome a madeira:

$$
h \leftarrow h + 0{,}2\,b\,\Delta t
\qquad\qquad
m \leftarrow m + 0{,}018\,b\,\Delta t
$$

A superfície acesa solta gás combustível na simulação (pirólise). Ele queima em volta da tora pelas
mesmas regras da seção 5, então a tora segue em chamas depois do sopro. Consumida, a superfície recua
até 22 cm e vira cinza.

**Ferro (o escudo).** Absorve cerca de um nono do calor do jato que a pedra absorve e conduz seis
vezes mais rápido: esquenta devagar e por inteiro. Na pele, a parte do fluxo que entra volta com um
ricochete $e$, e o jato se abre para os lados:

$$
\mathbf{u} \leftarrow \mathbf{u} - (1+e)\,\min(\mathbf{u}\cdot\mathbf{n},\,0)\,\mathbf{n},
\qquad e = 0{,}6
$$

As brasas quicam nele com 75% da velocidade. A tinta queima e o óxido muda de cor, e as duas coisas
ficam depois de esfriar. Acima de cerca de 1540 °C o ferro derrete e cede na vertical.

O fluido enxerga qualquer corpo por um volume 3D de distância com sinal (64³ voxels), montado na GPU
a partir dos vértices da malha (jump flooding).

---

## 10. O algoritmo central

Tudo se encaixa num ciclo. A simulação usa passos fixos de 1/60 s. Se a GPU atrasar,
o fogo avança mais devagar para manter esse passo. Cada quadro transforma o estado
calculado em imagem.

![O algoritmo: passo da simulação e desenho de cada quadro](fisica/algoritmo.svg)

```text
a cada quadro:
    se já passou 1/60 s desde o último passo:
        ── GÁS (14,2 M células) ────────────────────────────────
        advectar fuligem, calor e combustível      (MacCormack + RK2)
        injetar o jato; queimar; esfriar; criar fuligem
        ── VELOCIDADE (1,8 M células, grade MAC) ───────────────
        advectar a velocidade nas faces
        somar forças: jato, empuxo, vento, pedra
        somar vorticidade, turbulência e viscosidade
        calcular a divergência (menos a expansão da queima)
        repetir 40×: Jacobi amortecido da pressão
        projetar: velocidade ← velocidade − ∇pressão
    ── LUZ ─────────────────────────────────────────────────────
    sombra do luar; coletar a emissão; ray tracing da visibilidade
    difundir a luz do fogo pelo volume
    ── IMAGEM ──────────────────────────────────────────────────
    raymarch de 176 passos por pixel (emissão + espalhamento + Beer-Lambert)
    filtro temporal; lente (aberração, risco anamórfico, cor da fuligem)
    Godot: exposição automática → glow → tone mapping AgX → SMAA
    em paralelo: mover 80 mil brasas; aquecer e derreter a pedra
```

Duas regras sustentam o projeto inteiro:

1. **Nenhum passe lê e escreve a mesma textura.** Os campos atualizados alternam
   cópias (ping-pong). Assim, as threads da GPU leem valores completos.
2. **A GPU faz as contas pesadas.** Ela simula o ar, a luz, as brasas e o calor da
   pedra. A CPU coordena os passes e lê estatísticas de forma assíncrona.

---

## 11. Cada etapa, com e sem

O jeito mais fácil de entender o algoritmo é desligar uma etapa e ver o que se perde.
Cada par abaixo é a mesma cena, no mesmo instante (9 s depois do primeiro sopro; 12 s
no par da fuligem), no `inferno`, com a exposição travada. À esquerda falta uma etapa;
à direita está tudo ligado.

### Gás: a advecção MacCormack

Sem a correção, cada passo da advecção borra um pouco o gás, e 60 passos por segundo
apagam os detalhes. Com o MacCormack, as dobras e as línguas de fogo continuam nítidas
na mesma grade.

![Advecção semi-Lagrangiana simples (esquerda) e com MacCormack (direita)](media/etapas/gas-maccormack.jpg)

### Gás: a combustão que cria fuligem

Com a luz de estúdio ligada para a fumaça aparecer, fica claro de onde ela vem: do calor
que o gás lento perde (seção 5). Sem essa regra, a chama queima limpa e nada sobe.

![Sem fuligem (esquerda) e com fuligem (direita)](media/etapas/gas-fuligem.jpg)

### Velocidade: vorticidade e turbulência

Sem o confinamento de vorticidade e o ruído sem divergência, o jato vira um tubo liso
e a bola de fogo parece um borrão. São essas forças que enrolam a chama.

![Sem vorticidade e turbulência (esquerda) e com (direita)](media/etapas/vel-vorticidade.jpg)

### Velocidade: a projeção de pressão

Com só 2 iterações do Jacobi, quase nada da compressão sai do campo. O ar se acumula
contra a pedra em vez de contorná-la, e o fogo fica preso no impacto. Com 40 iterações,
ele se abre em volta da pedra.

![Pressão com 2 iterações (esquerda) e com 40 (direita)](media/etapas/vel-pressao.jpg)

### Luz: a luz do fogo espalhada pelo volume

Desligando a luz difundida (na fumaça e nos materiais), a borda da chama fica vermelha
e escura, e o chão perto da pedra perde o brilho. É essa etapa que faz o fogo iluminar
a própria fumaça.

![Sem a luz do fogo (esquerda) e com (direita)](media/etapas/luz-fogo.jpg)

### Raymarch: o desenho do volume

Sem o raymarch, a simulação continua rodando, mas fica invisível: sobram as brasas, a
pedra incandescente e a luz que o fogo joga na cena.

![Sem o raymarch (esquerda) e com (direita)](media/etapas/raymarch.jpg)

Com poucos passos por pixel, o raio pula pedaços do gás. O início aleatório de cada raio
troca as faixas por um ruído em grade, visível no miolo do impacto. Com 176 passos, o
volume fica liso.

![24 passos por pixel (esquerda) e 176 (direita), ampliado](media/etapas/raymarch-passos.jpg)

Os prints são refeitos com [`fisica/gerar_comparacoes.py`](fisica/gerar_comparacoes.py),
que roda o projeto com os argumentos `--maccormack=0`, `--set=soot_yield=0`,
`--set=confine=0,turbulence=0,subgrid=0`, `--jacobi=2`, `--look=fire_on_smoke=0,far_on_smoke=0 --gi=0`,
`--no-volume` e `--steps=24`.

---

## 12. Quanto custa

![Tempo de GPU por passo no inferno e quadros por segundo em cada preset](fisica/desempenho.png)

No `inferno`, um passo completo, com gás, velocidade, luz e desenho do volume, custa
**cerca de 11,6 ms** de GPU. Um quadro a 60 Hz dispõe de 16,7 ms. A velocidade
é a etapa mais cara: 40 iterações de pressão em 1,8 milhão de células por passo.

---

## Referências

### Projetos que serviram de base

- [**Dracarys em three.js + WebGPU**](https://github.com/alan-araya/ai.fable5_2.fire-simulation):
  o projeto Web original, do mesmo autor, de onde vêm o solver, as constantes e a cena. Este porte segue o
  comportamento dele etapa por etapa.
- [**lejrimostfa/force-field-vfx-threejs**](https://github.com/lejrimostfa/force-field-vfx-threejs) (MIT):
  a estrutura do solver do original (duas grades, MacCormack só no gás, pressão de 32 bits
  com a marca de sólido embutida, fuligem a partir do calor perdido, raymarch em compute
  com filtro temporal).
- [**three.js `webgpu_volume_fire`**](https://github.com/mrdoob/three.js/blob/dev/examples/webgpu_volume_fire.html):
  o exemplo oficial de fogo volumétrico em TSL, consultado no original.
- [**NVIDIA FlameWorks**](https://developer.nvidia.com/gtc-fire-demo) (Green e Chentanez, GTC
  e SIGGRAPH 2014): referência de fogo em grade na GPU com combustão e raymarch.
- **Ignis Divinus** (projeto da disciplina CS184 de Berkeley, 2025): a tabela de cores de
  corpo negro usada no raymarch.

### Documentação do Godot e especificações

- [Usar compute shaders](https://docs.godotengine.org/en/latest/tutorials/shaders/compute_shaders.html)
  e a classe [`RenderingDevice`](https://docs.godotengine.org/en/latest/classes/class_renderingdevice.html):
  base do `GpuKit`, que compila os `.comp`, cria as texturas 3D e despacha os passes.
- [Compositor](https://docs.godotengine.org/en/latest/tutorials/rendering/compositor.html) e
  [`CompositorEffect`](https://docs.godotengine.org/en/latest/classes/class_compositoreffect.html):
  como o raymarch escreve no buffer HDR lendo a profundidade do quadro atual.
- [`Texture3DRD`](https://docs.godotengine.org/en/latest/classes/class_texture3drd.html):
  as grades da simulação lidas pelos materiais e pelas partículas.
- [Shaders de partícula](https://docs.godotengine.org/en/latest/tutorials/shaders/shader_reference/particle_shader.html):
  as brasas em `GPUParticles3D` que leem a velocidade do fluido.
- [Ambiente e pós-processamento](https://docs.godotengine.org/en/latest/tutorials/3d/environment_and_post_processing.html):
  glow, tone mapping AgX e exposição automática.
- [GLSL_EXT_ray_query](https://github.com/KhronosGroup/GLSL/blob/main/extensions/ext/GLSL_EXT_ray_query.txt)
  (Khronos): a extensão de `rayQueryEXT` usada na sombra da luz do fogo.

### Artigos e estudos

- Stam, J. [**Stable Fluids**](https://doi.org/10.1145/311535.311548). SIGGRAPH, 1999.
- Fedkiw, R.; Stam, J.; Jensen, H. W. [**Visual Simulation of Smoke**](https://doi.org/10.1145/383259.383260). SIGGRAPH, 2001.
- Feldman, B. E.; O'Brien, J. F.; Arikan, O. [**Animating Suspended Particle Explosions**](https://doi.org/10.1145/1201775.882336). SIGGRAPH, 2003.
- Selle, A. et al. [**An Unconditionally Stable MacCormack Method**](https://doi.org/10.1007/s10915-007-9166-4). Journal of Scientific Computing, 2008.
- Harlow, F. H.; Welch, J. E. [**Numerical Calculation of Time-Dependent Viscous Incompressible Flow of Fluid with Free Surface**](https://doi.org/10.1063/1.1761178). Physics of Fluids, 1965.
- Bridson, R.; Müller-Fischer, M. [**Fluid Simulation**](https://www.cs.ubc.ca/~rbridson/fluidsimulation/fluids_notes.pdf). Notas do curso da SIGGRAPH, 2007: grade escalonada e projeção de pressão.
- Crane, K.; Llamas, I.; Tariq, S. [**Real-Time Simulation and Rendering of 3D Fluids**](https://developer.nvidia.com/gpugems/gpugems3/part-v-physics-simulation/chapter-30-real-time-simulation-and-rendering-3d-fluids). GPU Gems 3, 2007.
- Green, S.; Chentanez, N. [**NVIDIA FlameWorks: Real-Time Fire Simulation**](https://doi.org/10.1145/2633956.2658828). SIGGRAPH, 2014.
- Henyey, L. G.; Greenstein, J. L. [**Diffuse Radiation in the Galaxy**](https://doi.org/10.1086/144246). Astrophysical Journal, 1941.
- Wyman, C.; Sloan, P.-P.; Shirley, P. [**Simple Analytic Approximations to the CIE XYZ Color Matching Functions**](https://jcgt.org/published/0002/02/01/). JCGT, 2013.

Os gráficos são gerados por [`fisica/gerar_graficos.py`](fisica/gerar_graficos.py) com as
mesmas equações e constantes dos shaders. O diagrama vem de [`fisica/algoritmo.d2`](fisica/algoritmo.d2).
