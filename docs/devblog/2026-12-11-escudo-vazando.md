# O fogo que atravessava o escudo

*11/12/2026*

Num vídeo gravado de trás do escudo, com o sopro constante, aparecia uma bola de fogo do lado de cá
da chapa, com o escudo inteiro e frio:

![o fogo do lado de trás do escudo, no vídeo](media/2026-12-11-escudo/01-video-fogo-atras.jpg)

## A medida

O `--diag` ganhou uma reta de medição na altura do jato, atravessando o alvo em x (`DIAG eixo`:
temperatura do gás e velocidade em x a cada 10 cm). Antes da correção, 20 cm atrás do escudo o gás
estava a 1,8, a mesma temperatura do jato na frente dele. A velocidade subia de 0 a 14 m/s no
primeiro metro atrás. Com a pedra a mesma reta passa por dentro dela e dá zero.

## A causa

Não era a advecção. As fontes eram pintadas sem olhar para o corpo:

- o sopro (`beam_at`) é desenhado da boca até depois do centro do alvo, com combustível, calor e
  velocidade (o raio do jato vai até o centro e a frente do sopro anda 1,5 m além);
- o fogo do impacto é uma bolha gaussiana de ~1 m em volta do ponto de contato.

Na pedra, que tem ~1 m de raio, tudo isso cai dentro dela e a simulação zera. O escudo tem poucos
centímetros: a parte de trás da bolha e do jato ficava do outro lado da chapa, ao ar livre.

## A correção

`jet_clear()` (`sim_common.glslinc`) anda de cada célula para trás, paralelo ao jato, até a altura
da boca, em passos de sphere tracing no volume de distância do alvo. Se o caminho passa por sólido,
o jato e o fogo do impacto não existem ali. Só as células onde o jato ou o impacto aparecem fazem
o teste, e o custo ficou dentro do ruído da medição (gás 2,5-3,5 ms, velocidade 5,6-6,8 ms, antes
e depois).

Corte horizontal da temperatura na altura do jato, de cima (a linha azul é o plano do escudo):

![corte antes e depois](media/2026-12-11-escudo/02-corte-antes-depois.jpg)

Atrás do escudo a temperatura caiu de 1,8 para 0 no primeiro metro, e o ar ficou quase parado
(de -2 a 1 m/s, em vez de 14). O fogo agora bate, se espalha pela face e escapa pelas bordas. Esse
fogo que contorna, levado pelo vento, ainda aparece de trás um pouco mais longe da chapa, e isso é
o comportamento físico. Deixar o escudo mais refletor (ricochete 0,9 e sem puxar a chama para a
superfície) quase não mudou os cortes, então o material ficou como estava.

## Quando o escudo cede

A sombra segue o volume de distância do alvo, que é refeito a 10 Hz. Quando o corpo some, o caminho
reabre: com a pedra derretida (consumida = 1) o jato volta a passar pelo eixo inteiro. O ferro
derrete devagar: em 80 s o escudo perdeu 10% e continuou de pé. Num teste com o ponto de fusão
baixado só para a execução, ele chegou a 38%, afundando a partir do topo, e o eixo do jato
continuou coberto:

![escudo derretendo depressa (teste) e o corte](media/2026-12-11-escudo/03-derretendo.jpg)

## Como rodar

```
godot --path . -- --q=inferno --alvo=escudo --autofire=1 --cam=atras
godot --path . -- --q=inferno --alvo=escudo --autofire=1 --profile=4 --diag --quit-after=13 > log.txt 2>&1
```

O segundo grava `user://gas_slice.png` e `user://gas_slice_v.png` (cortes horizontal e vertical da
temperatura em volta do alvo) a cada medição.
