# Devblog interno

Registro do desenvolvimento do AnyFire (até dezembro de 2026, Project Dracarys), com os prints
intermediários de cada etapa (o que deu errado, as comparações e a escolha final).

| data | entrada |
|---|---|
| 10/12/2026 | [O corredor das tochas](2026-12-10-corredor-das-tochas.md): segunda cena (tecla Tab), dez tochas numa grade só, a ponta de cada uma como `Burnable`; depois, cena própria (`corredor.tscn`) e câmera livre |
| 11/12/2026 | [O fogo que atravessava o escudo](2026-12-11-escudo-vazando.md): o jato e o fogo do impacto eram pintados atrás do alvo; `jet_clear()` e a medida `DIAG eixo` |
| 13/12/2026 | [O boneco com escudo](2026-12-13-boneco-com-escudo.md): alvo com partes (cada segmento esquenta e muda de cor sozinho), escudo de madeira e ferro, sombra do jato e giro com Q/E |
| 14/12/2026 | [Escudos de aço no corredor](2026-12-14-escudos-de-aco.md): quatro escudos polidos que refletem a chama simulada (raymarch no raio refletido), o corredor (SSR e sonda) e fazem sombra das tochas |
| 22/12/2026 | [AnyFire: o fogo vira addon](2026-12-22-anyfire.md): addon com prefabs, menu e nove cenas; lança-chamas, fogareiro, explosão e sons refeitos; desempenho, as congeladas da tela do notebook e o modo sem compute shader |
| 23/12/2026 | [A explosão, refeita a partir de vídeos](2026-12-23-explosao.md): bola que incha numa caixa que abre, mais de 1600 partículas calculadas no shader de vértice, foguinhos e marca no chão; comparação com explosões reais |
