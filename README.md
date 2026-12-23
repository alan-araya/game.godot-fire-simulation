# 🔥 AnyFire

**Real-time simulated fire for Godot 4.8: drop it in a scene and it moves, lights, spreads and burns things down**

[![Godot 4.8](https://img.shields.io/badge/Godot-4.8-478cbf?style=for-the-badge&logo=godotengine&logoColor=white)](https://godotengine.org/)
[![Compute shaders](https://img.shields.io/badge/fluid-compute%20shaders-ac162c?style=for-the-badge&logo=vulkan&logoColor=white)](docs/PHYSICS.md)
[![MIT](https://img.shields.io/badge/license-MIT-ff7a1a?style=for-the-badge)](LICENSE)
[![Built with Claude Code](https://img.shields.io/badge/built%20with-Claude%20Code-d97757?style=for-the-badge&logo=anthropic&logoColor=white)](https://claude.ai/code)

*English · [Português](README.pt-BR.md)*

![A swung torch, a fireball, an explosion, a flamethrower, a burning house and a dragon](docs/media/anyfire.webp)

No flipbooks and no sprites: every flame is a small fluid simulation that runs on the GPU. It trails behind the torch
you swing, wraps around a column, lights the wall next to it and sets fire to the crate it touches.

In this repository:

- **the addon** ([`addons/anyfire`](addons/anyfire/README.md)): self-contained, MIT, 14 prefabs ready to copy into your project;
- **nine scenes** that show it at work, with a menu in English, Portuguese and Spanish;
- **[Dracarys](docs/DRACARYS.md)**, where it all began: a dragon in a 14-million-cell simulation, and a castle corridor
  lit by ten simulated torches.

**Author:** Alan Araya. Code produced with Claude, in Claude Code sessions.

## Use it in your project

1. Copy the `addons/anyfire` folder into your project.
2. Drag a prefab from `addons/anyfire/prefabs` into a 3D scene. It already burns there, in the editor.

There is no autoload, no compositor and nothing to add to the camera. From code:

```gdscript
# a fire
var fire: Node3D = preload("res://addons/anyfire/prefabs/campfire.tscn").instantiate()
add_child(fire)

# burn an object of yours: put an AnyFireBurnable node inside it, then
$Crate/AnyFireBurnable.ignite(hit.position)

# an explosion
var boom: Node3D = preload("res://addons/anyfire/prefabs/explosion.tscn").instantiate()
add_child(boom)
boom.global_position = where

# does it hurt here?
health -= 10.0 * AnyFireServer.heat_at(global_position) * delta
```

[The addon's README](addons/anyfire/README.md) has the nodes, the settings, the costs and the tips.

![The fourteen prefabs](docs/media/anyfire-prefabs.jpg)

## What it does

- **3D up close, 2D far away.** The nearest fires are 3D fluids drawn by ray marching, seen from any side. The others are
  2D fluids on a quad that faces the camera, and still fires with the same profile share them. One turns into the other
  without a jump. That is how a hundred torches fit in a frame.
- **Objects burn.** `AnyFireBurnable` works on any mesh, with no preparation: the fire starts where you point, spreads
  over the surface, climbs, chars the wood, eats the leaves and the straw, and goes out where you throw water. Other
  fires light it too.
- **Explosions, fireballs and barrels** come ready. The fireball is simulated, from the flash to the column of black smoke,
  with hundreds of sparks, burning pieces, dirt and dust around it. A blast pushes the rigid bodies, sets off the next
  barrel, and leaves small fires and a burn mark on the ground.
- **Fire is a light.** Each one carries a light that follows the flame it simulates, with a budget for the shadows.
- **Wind and solids.** Flames lean with the wind and flow around the solids you mark.
- **Your own fire.** A profile is a resource with the fuel, the motion and the colours. Duplicate one, change it in the
  inspector and see the flame change in the editor.
- **Every renderer.** Forward+ and Mobile run the simulation. Compatibility has no compute shaders: there the flames are
  drawn from noise and the objects burn with a simpler model, with the same nodes, signals, lights and sounds.

## The scenes

Open the project and press F5, or run `godot --path .` in its folder.

| | | |
|---|---|---|
| ![](assets/ui/menu/galeria.jpg)<br>**Gallery**<br>every ready-made fire, from candle to rocket | ![](assets/ui/menu/tocha.jpg)<br>**Hand torch**<br>swing it with the mouse: the 3D flame next to the 2D one | ![](assets/ui/menu/fogueira.jpg)<br>**Campfire**<br>a clearing at night, with embers and smoke |
| ![](assets/ui/menu/bola.jpg)<br>**Fireball**<br>throw it: it explodes, pushes and sets fire | ![](assets/ui/menu/explosao.jpg)<br>**Explosion**<br>chain reaction, also in slow motion | ![](assets/ui/menu/objetos.jpg)<br>**Burning objects**<br>click a tree, the hay, the cart or a crate to light it; `Shift` + click throws water |
| ![](assets/ui/menu/casa.jpg)<br>**The house**<br>from the door to the roof, until only the frame stands | ![](assets/ui/menu/lanca.jpg)<br>**Flamethrower**<br>the stream hits, wraps around and ignites | ![](assets/ui/menu/cem.jpg)<br>**Hundred torches**<br>performance test, up to 400 |
| ![](assets/ui/menu/dragao.jpg)<br>**[Dracarys](docs/DRACARYS.md)**<br>the dragon and the big simulation | ![](assets/ui/menu/corredor.jpg)<br>**[Torch corridor](docs/DRACARYS.md#the-castle-corridor)**<br>ten volumetric torches and steel shields | |

Each scene shows its own keys. In all of them: `Tab` next scene, `H` hide the interface, `F11` full screen, `Esc` menu.
The language and the quality of the fire are chosen in the menu.

## What it costs

Measured on an RTX 4060 Laptop at 1600×900, high quality. Every scene below holds 60 frames per second, the limit of the
monitor used, and its slowest frame takes 17 to 18 ms.

| scene | fires burning | 3D cells | simulation (GPU) | drawing the scene (GPU) |
|---|---|---|---|---|
| campfire | 1 | 1.3 M | 1.1 ms | 5.2 ms |
| the house on fire | 1 | 1.7 M | 1.8 ms | 4.5 ms |
| flamethrower and what it lit | 6 | 5.4 M | 4.6 ms | 6.1 ms |
| nine objects burning | 9 | 8.6 M | 6.3 ms | 7.4 ms |
| a hundred torches | 100 | 8 to 12 M | 1.1 to 1.9 ms | 5.4 to 6.3 ms |

With 200 torches it still holds 60 fps; with 400, 52 to 56. In an empty project, five prefabs side by side run at 401 fps
with no frame limit.

The quality level changes the number of cells. The nine objects again:

| quality | 3D cells | GPU memory | simulation (GPU) |
|---|---|---|---|
| low | 1.2 M | 33 MB | 2.5 ms |
| medium | 3.8 M | 107 MB | 3.9 ms |
| high (default) | 8.6 M | 242 MB | 6.2 ms |
| ultra | 10.3 M | 290 MB | 7.2 ms |

> **Freezes of 0.2 to 0.5 s on a laptop with two GPUs?** On our test machine they happen on the laptop's own panel with
> any windowed Godot scene, even an empty one, and never on an external monitor or in full screen (`F11`).

## How it works

Each 3D fire is a box of air split into cells that hold soot, temperature and fuel. Sixty times per second the GPU
carries the gas along (MacCormack advection), burns the fuel, lets the heat rise, adds turbulence and solves the pressure
that keeps the air from being compressed (staggered grid). The picture comes from a ray march through the box, with the
colour of a heated black body (Planck's law). Empty blocks are skipped, and each pixel works together with its three
neighbours to take four times the samples for the price of one.

[The Physics Behind AnyFire](docs/PHYSICS.md) ([PDF](docs/PHYSICS.pdf)) explains the equations, one by one and in plain
words, with pictures with and without each step.

## What is where

| folder | contents |
|---|---|
| `addons/anyfire` | the addon: nodes (`src`), shaders, prefabs, profiles, sounds and models |
| `scenes/anyfire`, `scripts/demos` | the nine AnyFire scenes |
| `scenes/menu.tscn`, `scripts/ui`, `translations` | menu, interface and languages |
| `scenes/main.tscn`, `scenes/corredor.tscn`, `scripts`, `shaders` | [Dracarys](docs/DRACARYS.md) and the torch corridor, with a solver of their own |
| `tools` | what builds the models, the textures, the sounds, the scenes and the pictures, and the test benches |
| `docs` | the physics, Dracarys and the [devblog](docs/devblog/README.md) (in Portuguese) |

[`CLAUDE.md`](CLAUDE.md) has the working rules, the test commands and a file-by-file map (in Portuguese). Scenes also take
arguments: `godot --path . -- --cena=objetos --q=ultra --lang=es` opens one directly, and `--cena=list` prints the names.

## Credits

- [AnyWater](https://github.com/apekshik/anywater), by apekshik: the idea of giving the community a natural element as
  a ready-made Godot addon, with a scene for each use. No code or assets from it are used.
- [rAnMA (@r4nM4_64)](https://x.com/r4nM4_64): the demo of a 2D fluid on a billboard that inspired the 2D mode. No code or
  assets from it are used.
- Eric Penner, "Shader Amortization using Pixel Quad Message Passing" (GPU Pro 2): how the pixels of a quad share samples.
- The papers and projects behind the solver are listed [with Dracarys](docs/DRACARYS.md#references).

[`ASSETS_LICENSES.md`](ASSETS_LICENSES.md) records where every model, texture and sound comes from. All of them were made
for this project.

## License

MIT, see [`LICENSE`](LICENSE). Use, change and redistribute freely, keeping the copyright notice.
