# 🔥 AnyFire

**Fogo simulado em tempo real para o Godot 4.8: é só pôr na cena que ele se mexe, ilumina, se espalha e queima as coisas**

[![Godot 4.8](https://img.shields.io/badge/Godot-4.8-478cbf?style=for-the-badge&logo=godotengine&logoColor=white)](https://godotengine.org/)
[![Compute shaders](https://img.shields.io/badge/fluido-compute%20shaders-ac162c?style=for-the-badge&logo=vulkan&logoColor=white)](docs/FISICA.md)
[![MIT](https://img.shields.io/badge/licença-MIT-ff7a1a?style=for-the-badge)](LICENSE)
[![Feito com Claude Code](https://img.shields.io/badge/feito%20com-Claude%20Code-d97757?style=for-the-badge&logo=anthropic&logoColor=white)](https://claude.ai/code)

*[English](README.md) · Português*

![Uma tocha em movimento, uma bola de fogo, uma explosão, um lança-chamas, uma casa em chamas e um dragão](docs/media/anyfire.webp)

Nada aqui é sprite nem animação pronta: cada chama é uma pequena simulação de fluido rodando na GPU. Ela fica para trás
quando você balança a tocha, contorna a coluna, ilumina a parede ao lado e põe fogo no caixote em que encosta.

Neste repositório:

- **o addon** ([`addons/anyfire`](addons/anyfire/README.md), em inglês): não depende de mais nada, licença MIT, 14 prefabs
  prontos para copiar para o seu projeto;
- **nove cenas** que mostram o addon em uso, com menu em inglês, português e espanhol;
- **[Dracarys](docs/DRACARYS.pt-BR.md)**, onde tudo começou: um dragão numa simulação de 14 milhões de células e um
  corredor de castelo com dez tochas simuladas.

**Autor:** Alan Araya. Código produzido com o Claude, em sessões do Claude Code.

## Usar no seu projeto

1. Copie a pasta `addons/anyfire` para o seu projeto.
2. Arraste um prefab de `addons/anyfire/prefabs` para uma cena 3D. Ele já queima ali mesmo, no editor.

Não tem autoload nem compositor, e não precisa mexer na câmera. Por código:

```gdscript
# um fogo
var fogo: Node3D = preload("res://addons/anyfire/prefabs/campfire.tscn").instantiate()
add_child(fogo)

# queimar um objeto seu: ponha um nó AnyFireBurnable dentro dele e chame
$Caixote/AnyFireBurnable.ignite(hit.position)

# uma explosão
var bum: Node3D = preload("res://addons/anyfire/prefabs/explosion.tscn").instantiate()
add_child(bum)
bum.global_position = onde

# aqui queima?
vida -= 10.0 * AnyFireServer.heat_at(global_position) * delta
```

O [README do addon](addons/anyfire/README.md) traz os nós, as configurações, os custos e as dicas (em inglês).

![Os catorze prefabs](docs/media/anyfire-prefabs.jpg)

## O que ele faz

- **3D de perto, 2D de longe.** Os fogos mais próximos são fluidos 3D desenhados por raymarch, vistos de qualquer lado.
  Os outros são fluidos 2D num quadro virado para a câmera, e fogos parados com o mesmo perfil dividem esses quadros. Um
  vira o outro sem salto. É assim que cem tochas cabem num quadro.
- **Os objetos queimam.** O `AnyFireBurnable` funciona em qualquer malha, sem preparo: o fogo começa onde você aponta,
  anda pela superfície, sobe, vira carvão na madeira, come as folhas e a palha, e apaga onde você joga água. Outros fogos
  também o acendem.
- **Explosão, bola de fogo e barril** vêm prontos. A bola é simulada, do clarão à coluna de fumaça preta, com centenas de
  faíscas, pedaços em chamas, terra e poeira em volta. A explosão empurra os corpos rígidos, detona o próximo barril e
  deixa foguinhos e uma marca de queimado no chão.
- **Fogo é luz.** Cada um leva uma luz que acompanha a chama simulada, com um limite de quantas fazem sombra.
- **Vento e sólidos.** A chama se inclina com o vento e contorna os sólidos que você marcar.
- **O seu próprio fogo.** Um perfil é um recurso com o combustível, o movimento e as cores. Duplique um, mude no inspetor
  e veja a chama mudar no editor.
- **Todos os renderizadores.** Forward+ e Mobile rodam a simulação. O Compatibility não tem compute shaders: ali as chamas
  são desenhadas com ruído e os objetos queimam com um modelo mais simples, com os mesmos nós, sinais, luzes e sons.

## As cenas

Abra o projeto e aperte F5, ou rode `godot --path .` na pasta dele. O menu começa em inglês; troque o idioma no painel da direita.

| | | |
|---|---|---|
| ![](assets/ui/menu/galeria.jpg)<br>**Galeria**<br>todos os fogos prontos, da vela ao foguete | ![](assets/ui/menu/tocha.jpg)<br>**Tocha na mão**<br>balance com o mouse: a chama 3D ao lado da 2D | ![](assets/ui/menu/fogueira.jpg)<br>**Fogueira**<br>uma clareira à noite, com brasas e fumaça |
| ![](assets/ui/menu/bola.jpg)<br>**Bola de fogo**<br>jogue: ela explode, empurra e põe fogo | ![](assets/ui/menu/explosao.jpg)<br>**Explosão**<br>reação em cadeia, também em câmera lenta | ![](assets/ui/menu/objetos.jpg)<br>**Objetos em chamas**<br>clique na árvore, no feno, na carroça ou no caixote para acender; `Shift` + clique joga água |
| ![](assets/ui/menu/casa.jpg)<br>**A casa**<br>da porta ao telhado, até sobrar só a estrutura | ![](assets/ui/menu/lanca.jpg)<br>**Lança-chamas**<br>o jato bate, contorna e põe fogo | ![](assets/ui/menu/cem.jpg)<br>**Cem tochas**<br>teste de desempenho, até 400 |
| ![](assets/ui/menu/dragao.jpg)<br>**[Dracarys](docs/DRACARYS.pt-BR.md)**<br>o dragão e a simulação grande | ![](assets/ui/menu/corredor.jpg)<br>**[Corredor das tochas](docs/DRACARYS.pt-BR.md#o-corredor-do-castelo)**<br>dez tochas volumétricas e escudos de aço | |

Cada cena mostra as suas teclas. Em todas: `Tab` próxima cena, `H` esconde a interface, `F11` tela cheia, `Esc` menu.
O idioma e a qualidade do fogo se escolhem no menu.

## Quanto custa

Medido numa RTX 4060 Laptop a 1600×900, qualidade alta. Todas as cenas abaixo ficam em 60 quadros por segundo, que é o
limite do monitor usado, e o quadro mais lento leva de 17 a 18 ms.

| cena | fogos acesos | células 3D | simulação (GPU) | desenho da cena (GPU) |
|---|---|---|---|---|
| fogueira | 1 | 1,3 M | 1,1 ms | 5,2 ms |
| a casa em chamas | 1 | 1,7 M | 1,8 ms | 4,5 ms |
| lança-chamas e o que ele acendeu | 6 | 5,4 M | 4,6 ms | 6,1 ms |
| nove objetos queimando | 9 | 8,6 M | 6,3 ms | 7,4 ms |
| cem tochas | 100 | 8 a 12 M | 1,1 a 1,9 ms | 5,4 a 6,3 ms |

Com 200 tochas ainda são 60 fps; com 400, de 52 a 56. Num projeto vazio, cinco prefabs lado a lado rodam a 401 fps sem
limite de quadros.

O nível de qualidade muda o número de células. Os mesmos nove objetos:

| qualidade | células 3D | memória da GPU | simulação (GPU) |
|---|---|---|---|
| baixa | 1,2 M | 33 MB | 2,5 ms |
| média | 3,8 M | 107 MB | 3,9 ms |
| alta (padrão) | 8,6 M | 242 MB | 6,2 ms |
| ultra | 10,3 M | 290 MB | 7,2 ms |

> **Travadas de 0,2 a 0,5 s num notebook com duas GPUs?** Na máquina de teste elas acontecem na tela do próprio notebook,
> com qualquer cena do Godot em janela, até uma vazia, e nunca num monitor externo ou em tela cheia (`F11`).

## Como funciona

Cada fogo 3D é uma caixa de ar dividida em células que guardam fuligem, temperatura e combustível. Sessenta vezes por
segundo a GPU carrega o gás (advecção MacCormack), queima o combustível, faz o calor subir, soma a turbulência e calcula
a pressão que impede o ar de ser comprimido (grade escalonada). A imagem sai de um raymarch pela caixa, com a cor de um
corpo negro aquecido (lei de Planck). Os blocos vazios são pulados, e cada pixel trabalha junto com os três vizinhos para
ter quatro vezes mais amostras pelo preço de uma.

[A Física por trás do AnyFire](docs/FISICA.md) ([PDF](docs/FISICA.pdf)) explica as equações, uma a uma e em palavras
simples, com imagens com e sem cada etapa.

## O que tem em cada pasta

| pasta | conteúdo |
|---|---|
| `addons/anyfire` | o addon: nós (`src`), shaders, prefabs, perfis, sons e modelos |
| `scenes/anyfire`, `scripts/demos` | as nove cenas do AnyFire |
| `scenes/menu.tscn`, `scripts/ui`, `translations` | menu, interface e idiomas |
| `scenes/main.tscn`, `scenes/corredor.tscn`, `scripts`, `shaders` | [Dracarys](docs/DRACARYS.pt-BR.md) e o corredor das tochas, com um solver próprio |
| `tools` | o que gera os modelos, as texturas, os sons, as cenas e as imagens, e as bancadas de teste |
| `docs` | a física, o Dracarys e o [devblog](docs/devblog/README.md) |

O [`CLAUDE.md`](CLAUDE.md) tem as regras de trabalho, os comandos de teste e o mapa arquivo a arquivo. As cenas também
aceitam argumentos: `godot --path . -- --cena=objetos --q=ultra --lang=pt` abre uma direto, e `--cena=list` mostra os nomes.

## Créditos

- [AnyWater](https://github.com/apekshik/anywater), de apekshik: a ideia de dar à comunidade um elemento da natureza como
  addon pronto do Godot, com uma cena para cada uso. Nenhum código nem asset dele é usado aqui.
- [rAnMA (@r4nM4_64)](https://x.com/r4nM4_64): a demonstração de um fluido 2D num quadro virado para a câmera, que inspirou
  o modo 2D. Nenhum código nem asset dela é usado aqui.
- Eric Penner, "Shader Amortization using Pixel Quad Message Passing" (GPU Pro 2): como os quatro pixels vizinhos dividem
  as amostras.
- Os artigos e projetos por trás do solver estão [junto do Dracarys](docs/DRACARYS.pt-BR.md#referências).

O [`ASSETS_LICENSES.md`](ASSETS_LICENSES.md) registra a origem de cada modelo, textura e som. Todos foram feitos para este
projeto.

## Licença

MIT, veja o [`LICENSE`](LICENSE). Pode usar, alterar e redistribuir à vontade, mantendo o aviso de copyright.
