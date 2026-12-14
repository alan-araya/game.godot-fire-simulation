# 🔥 Project Dracarys

**Real-time 3D fire simulation in Godot 4.8, with compute shaders**

[![Godot 4.8](https://img.shields.io/badge/Godot-4.8-478cbf?style=for-the-badge&logo=godotengine&logoColor=white)](https://godotengine.org/)
[![Vulkan compute](https://img.shields.io/badge/Vulkan-compute%20shaders-ac162c?style=for-the-badge&logo=vulkan&logoColor=white)](docs/PHYSICS.md)
[![Hardware ray tracing](https://img.shields.io/badge/ray%20tracing-hardware-76b900?style=for-the-badge&logo=nvidia&logoColor=white)](#beyond-the-original)
[![Built with Claude Fable 5.2](https://img.shields.io/badge/built%20with-Claude%20Fable%205.2-d97757?style=for-the-badge&logo=anthropic&logoColor=white)](https://claude.ai/code)
[![Live demo of the original](https://img.shields.io/badge/browser%20version-live%20demo-ff7a1a?style=for-the-badge&logo=vercel&logoColor=white)](https://ai-fable5-2-fire-simulation.vercel.app/)


*English · [Português](README.pt-BR.md)*

> **Origin:** Project Dracarys grew out of my web project
> **[Dracarys in three.js + WebGPU](https://github.com/alan-araya/ai.fable5_2.fire-simulation)**.
> This repository is its port to Godot: same solver, same constants and same scene, plus a
> staggered grid, ray-traced shadows and cinematic post-processing.

A dragon breathes fire on a target (a rock, a wooden post or an iron shield) until it melts, burns to ash or glows red-hot. The fire is not a sprite or a particle system:
it is a **3D fluid simulation** (hot gas, smoke and fuel) running entirely on the GPU, rendered by
**volumetric raymarching** with the color of a heated blackbody. The embers are GPU particles carried
by the fluid's own velocity field.

**Author:** Alan Araya. Code and port produced by Claude Fable 5.2 in Claude Code sessions.

**[The Physics Behind Project Dracarys](docs/PHYSICS.md)** ([PDF](docs/PHYSICS.pdf)): how to simulate
fire on the GPU in Godot with very high fidelity and realism. The equations, the charts, the core
algorithm and with/without shots of each step, explained simply. Also in Portuguese:
[FISICA.md](docs/FISICA.md) ([PDF](docs/FISICA.pdf)).

| | |
|---|---|
| ![Dragon breathing fire, side view](docs/media/inferno-perfil.png) | ![Front view, with the smoke lit by the fire](docs/media/inferno-frontal.png) |
| Side view, `inferno` preset (14.2 M voxels) | Front view: smoke lit by the fire itself |
| ![Glowing rock melting](docs/media/inferno-rocha.png) | |
| The rock cracks, glows and runs as lava | |

## The algorithm in one minute

The fire is air simulated in a 16 × 8 × 8 m box divided into small cubes (14.2 million in `inferno`).
The simulation takes fixed 1/60 s steps, and every frame turns the state into an image:

1. **Gas** (full resolution): soot, heat and fuel are carried by the wind (MacCormack advection);
   the breath injects fuel, which burns above ignition, heats the gas and turns into smoke as it cools.
2. **Velocity** (half resolution, staggered grid): the wind carries its own motion; the jet, the
   buoyancy of hot air, the wind, the rock, vorticity and turbulence are added; 40 Jacobi iterations
   compute the pressure that removes compression from the air (Navier-Stokes).
3. **Light** (1/4 and 1/8 resolution): blackbody emission (Planck) spreads through the volume, with
   the dragon and the rock casting shadows via hardware ray tracing.
4. **Raymarch**: one ray per pixel crosses the volume in up to 176 steps, adding emission, scattered
   light and absorption (Beer-Lambert), and Godot finishes with exposure, glow, AgX and SMAA.
5. **In parallel**: 80,000 embers carried by the simulation's wind and a rock that heats up and
   melts, both on the GPU.

![Each step with and without: vorticity and turbulence](docs/media/etapas/vel-vorticidade.en.jpg)

*Without (left) and with (right) vorticity and turbulence. The physics document has a pair for
every step: advection, soot, pressure, fire light and raymarch.*

## Things to burn

Press **T** to switch the target. Each one reacts to the fire with its own physics, set in a material file:

![Rock, wooden post and iron shield in the fire](docs/media/alvos.en.jpg)

| target | what the fire does | physics (from the `BurnableMaterial`) |
|---|---|---|
| **rock** | heats on the side the jet hits, cracks, glows and runs as lava | heat conducts through the mesh; above the melting point it flows down to a lava pool |
| **wooden post** | catches fire in seconds, keeps burning on its own after the breath stops, turns to char and then ash | low conductivity (the surface heats alone); above ignition the wood burns, heats itself, is consumed and releases fuel gas into the simulation, so real flames climb the post |
| **iron shield** | reflects most of the heat, deflects the jet to the sides, embers bounce hard off it; after a long breath it turns red-hot and the metal sags and melts | low absorption, high conductivity; the inflow bounces off its skin; the paint burns off and the oxide shows temper colours that stay after it cools |
| **dummy with shield** | a test dummy hides behind a wooden shield with iron rim, boss and straps. Each body segment (head, torso, arms, forearms, thighs, calves, feet) is painted as a whole by its own average temperature: light green when cold, then yellow, orange, red and glowing ("scorching"). One breath only warms what sticks out of the shield; **Q** / **E** turn the dummy so the jet hits its side or back | every segment and the shield's wood and iron are separate `BurnablePart`s with their own material, on the same temperature scale as the gas; the jet only heats what it can see (the shield shades the dummy), hot gas heats whatever it touches, and parts exchange heat where they touch (the hands on the shield). The dummy emits signals when fire hits a part, when a part changes heat band and when it ignites (`FireReceiver`) |

The fluid sees whatever is burning through a 3D signed-distance volume built on the GPU from the mesh's
own vertices (jump flooding), so the fire flows around a post or a shield as well as around the rock.
The embers collide with that volume.

![The dummy after one breath, behind its shield](docs/devblog/media/2026-12-13-boneco/05-cuspida-recalibrada.jpg)

**Reusing a target:** each one is a prefab in `scenes/burnables/` (a `Burnable` node, the imported model
and a `BurnableMaterial` `.tres` in `assets/burnables/`). To add a new one, model a closed mesh
(10–30k vertices, 2–4 cm edges), duplicate a prefab and a material, tune the numbers and add it to
`BURNABLES` in `scripts/main.gd`. The post and the shield were made with Codex (references and textures),
Blender (`tools/modelos/*.py`) and ArtCraft TextureCraft (`tools/modelos/texturizar.sh`).

## The castle corridor

Press **Tab** to switch scenes. The second one is a castle corridor (32 m deep, low ceiling) lit by
ten wall torches:

![Castle corridor lit by ten simulated torches](docs/media/corredor.jpg)

Each flame is simulated gas, as the dragon's fire is, and the tip of each torch (a rag soaked in pitch)
is a `Burnable` that heats up, burns and keeps feeding its own flame. All ten torches run in **one**
grid split into blocks, one per torch, so ten fires cost the dispatches of one. The raymarch draws each
block on its own wall. Each torch's point light follows the emission of its block, read back from the GPU
without stalling, so the light flickers with the simulated flame and the bracket's shadow moves with it.
On `inferno` the ten torches run at 91–101 fps (1600×900, RTX 4060 Laptop). The step-by-step story, with
the intermediate screenshots, is in the internal devblog ([`docs/devblog`](docs/devblog/README.md), in Portuguese).

![The wall torch](docs/media/corredor-tocha.jpg)

The corridor is a Godot scene (`scenes/corredor.tscn`): open it in the editor to move, rotate, delete or
duplicate torches (each one is an instance of `scenes/tocha.tscn`) and to change the walls. Every torch in
the scene gets its own simulated flame, up to 16. To run only this scene, press F6 with it open, or run
`godot --path . scenes/corredor.tscn`. Inside, the camera is free:

| Key | Action |
|---|---|
| `W` `A` `S` `D` (or arrows) | move where you look |
| `Q` / `E` | down / up |
| `Shift` / `Ctrl` | run / walk slowly |
| hold a mouse button | look around |
| scroll | speed |

Between the torches hang four polished steel shields (`scenes/escudo_aco.tscn`), a shadow and
reflection test. Each one reflects the simulated flame of the torch across the corridor (the material
re-runs the fire raymarch along the reflected ray), reflects the corridor (SSR and a reflection probe)
and casts torch shadows on the wall.

![Steel shield reflecting the flame of the torch across the corridor](docs/media/corredor-escudo.jpg)

## Running

Requires Godot 4.8 (tested on 4.8 stable), the Forward+ renderer and a GPU with Vulkan.
Open the folder in the editor and press F5, or run from the command line in the project folder:

```powershell
godot --path .
```

| Key | Action |
|---|---|
| `SPACE` (hold) | breathe fire |
| drag / scroll | orbit / zoom (right button pans the target) |
| `C` | cinema camera (automatic orbit) |
| `T` | switch the target (rock, wooden post, iron shield, dummy with shield) |
| `Q` / `E` (hold) | turn the target (the dummy) |
| `Tab` | switch scene (`main.tscn`, the dragon / `corredor.tscn`, the castle corridor) |
| `R` | restart the target (a new rock) |
| `L` | studio light (to see the dragon and the rock outside the night) |
| `G` | tuning panel (fluid, gas look, scene) |
| `H` | hide HUD |
| `F11` | fullscreen |
| `Esc` | quit |

The in-game interface is in Brazilian Portuguese.

### Quality

Click the preset name in the top-right corner, or pass `-- --q=<preset>` on the command line.
Without a choice, a dedicated GPU starts at `inferno` and an integrated GPU at `low`.

| preset | gas grid | voxels | raymarch steps | gas advection | fps (RTX 4060 Laptop, 1600×900) |
|---|---|---|---|---|---|
| potato | 96×48×48 | 0.2 M | 40 | semi-Lagrangian | 240 (monitor limit) |
| low | 128×64×64 | 0.5 M | 56 | semi-Lagrangian | 240 |
| medium | 192×96×96 | 1.8 M | 72 | MacCormack | 240 |
| high | 256×128×128 | 4.2 M | 96 | MacCormack | 240 |
| ultra | 320×160×160 | 8.2 M | 128 | MacCormack | ~145 |
| **inferno** | 384×192×192 | 14.2 M | 176, full resolution | MacCormack | 65 to 90 (45 with the camera inside the smoke) |
| cataclismo | 512×256×256 | 33.6 M | 224, full resolution | MacCormack | ~33, with the simulation at ~33 steps/s (slow motion) |

Up to `inferno` the simulation holds 60 steps per second. The three.js original ran at 29 to 35 fps
in `inferno` on the same GPU.

### Command line

Project arguments come after `--` (full list at the top of `scripts/main.gd`):

```powershell
godot --path . -- --q=inferno --autofire=1 --cam=ref --profile=4
```

`--profile=N` prints the fps, steps per second and GPU time of each stage every N seconds; with
`--diag` it also prints the divergence left after the pressure projection.

Pick the target with `--alvo=rocha|tora|escudo` and look at it with `--cam=alvo`.

Corridor: `--cena=corredor` (or `scenes/corredor.tscn` before the `--`), `--tochas=N`, `--cam=corredor|tocha|fundo|perto|cinema`,
`--luz=<gain>` (torch lights), `--nevoa=<density>` (dust in the air, volumetric fog).

To compare steps: `--maccormack=0` (plain advection), `--jacobi=N` (pressure iterations),
`--set=key=value` (solver parameters), `--look=key=value` (volume look), `--gi=0` (no fire light
on materials), `--steps=N` (raymarch steps) and `--no-volume`.

## Beyond the original

What the three.js project does not have:

- **Hardware ray-traced shadows for the fire light.** The light the simulation diffuses used to pass
  through the dragon and the rock. With the `RenderingDevice` ray tracing API (BLAS/TLAS and
  `rayQueryEXT` in compute), each cell of the light grid casts rays toward the fire and stores how much
  of it it can see; materials and smoke multiply the light by that. It costs about 0.3 ms per frame in
  `inferno`. On GPUs without ray tracing the effect turns itself off (`--rt=0` turns it off by hand; the
  strength is in the panel, under "Cena").
- **Smoke from the mouth when the breath stops.** A short wisp of warm soot leaves the mouth, lit by the
  embers left in the throat, and fades in about two seconds.
- **Ember emitters 5% larger** (adjustable in the panel, under "Brasas").
- **Cinematic image.** AgX tone mapping (the fire blows out to cream instead of an orange blob), auto
  exposure (the eye adapts to the dark and closes down when fire fills the screen), SMAA, debanding and
  a lens model in our HDR pass: chromatic aberration, an anamorphic streak from the fire's core, background
  tinted by the soot, and moonlight scattered by the smoke (Henyey-Greenstein). All adjustable in the
  panel, under "Lente e cor"; `--tonemap=aces --lens=0 --auto-exposure=0` restores the original's image.
- **`cataclismo` preset** (512×256×256, 33.6 M voxels), above `inferno`, for captures.

![The original's image (left) and with the new post-processing (right)](docs/media/pos-processamento-comparacao.png)

- **Velocity on a staggered (MAC) grid.** The original stores velocity at cell centers, and we measured
  that the pressure projection removed only half of the divergence. With velocity on the faces the
  projection is exact: 2% to 6% is left (the Jacobi residual), the fire flows around the rock like a
  real flow and the tongues of flame get sharper. It costs 0.7 ms per step in `inferno`.
  `--solver=colocada` switches back to the original solver for comparison.

![Collocated grid (left) and staggered grid (right)](docs/media/mac-comparacao.png)

| | |
|---|---|
| ![Without and with ray-traced shadows](docs/media/ray-tracing-comparacao.png) | ![Smoke leaving the mouth after the breath](docs/media/fumaca-na-boca.png) |
| Left without, right with ray tracing: the rock casts a shadow inside the flame and the dragon is no longer lit from behind | The mouth 0.6 s, 1.3 s and 2.2 s after the breath |

## What changed from the original

| original (three.js + WebGPU) | Godot |
|---|---|
| TSL kernels | GLSL compute shaders (`shaders/compute/*.comp`) on the `RenderingDevice` |
| raymarch read the previous frame's depth | a `CompositorEffect` reads the current frame's depth and composites into the HDR buffer before glow |
| per-vertex rock heat on the CPU | compute shaders for any mesh (heat, melting, burning, normals, a distance volume for the fluid) |
| dragon body rebuilt on the CPU every frame | tube built in the vertex shader over the animated spine |
| embers in an `instancedArray` + compute | `GPUParticles3D` with a particle shader that reads the fluid velocity |
| pressure, divergence and solid in one RGBA32F texture | pressure in R32F and the rest in RG32F: velocity stage 2.7× faster in `inferno` (10.7 → 4.0 ms), same math |
| browser GPU button and tutorial | not applicable: the HUD shows the GPU in use |

The concepts (incompressible fluid, two grids, MacCormack, vorticity, combustion with expansion,
pre-diffused light, empty-space skipping, blackbody color) are the same as in the original's README.

## Files

| folder | contents |
|---|---|
| `scripts/core` | presets and layout (`fire_config.gd`), compute layer (`gpu_kit.gd`), LUT and noise |
| `scripts/sim` | fluid solver, raymarch, embers |
| `scripts/burn` | things that burn: `Burnable` (any mesh), `BurnableMaterial`, the procedural rock |
| `scripts/fire_app.gd`, `scripts/main.gd` | the scene base (loop, arguments, measurement) and the dragon scene |
| `scenes` | the scenes: `main.tscn` (dragon), `corredor.tscn` and `tocha.tscn` (corridor), target prefabs |
| `scripts/scene` | procedural dragon, sky and ground, orbit camera, free camera (`free_camera.gd`), the castle corridor (`corridor.gd`) |
| `scripts/ui` | HUD and tuning panel |
| `shaders/compute` | `.comp` kernels (gas, velocity, light, volume, burning target, noise) |
| `scenes/burnables`, `assets/burnables` | target prefabs and their materials (`.tres`) |
| `assets/models`, `tools/modelos` | the post, the shield and the wall torch (GLB, textures, references) and the Blender/TextureCraft scripts that rebuild them |
| `assets/textures/corredor`, `tools/texturas` | corridor stone textures and the script that derives the PBR maps from the Codex images |
| `docs/devblog` | internal devblog with the intermediate screenshots of each step (in Portuguese) |
| `shaders/spatial`, `particles`, `sky`, `inc` | materials, particles, sky and includes |
| `tools` | test probes (ray tracing, light energy, long frames) |
| `docs` | [`PHYSICS.md`](docs/PHYSICS.md) and [`PHYSICS.pdf`](docs/PHYSICS.pdf) (the project's physics; in Portuguese, [`FISICA.md`](docs/FISICA.md) and [`FISICA.pdf`](docs/FISICA.pdf)), images in `docs/media` |
| `docs/fisica` | document generators: `gerar_graficos.py` (charts), `gerar_comparacoes.py` (with/without shots of each step), `gerar_pdf.py` (both PDFs), `algoritmo.d2` and `algoritmo.en.d2` (diagram) and `divergencia-medida.txt` (measurements) |

`CLAUDE.md` has the working rules, test commands and a file-by-file map (in Portuguese).
`ASSETS_LICENSES.md` records where the textures come from.

## References

Projects this work builds on:

- [Dracarys in three.js + WebGPU](https://github.com/alan-araya/ai.fable5_2.fire-simulation): my web project that this port grew out of
- [lejrimostfa/force-field-vfx-threejs](https://github.com/lejrimostfa/force-field-vfx-threejs) (MIT): structure of the original's solver
- [three.js `webgpu_volume_fire`](https://github.com/mrdoob/three.js/blob/dev/examples/webgpu_volume_fire.html): official TSL volumetric fire example
- [NVIDIA FlameWorks](https://developer.nvidia.com/gtc-fire-demo) (GTC and SIGGRAPH 2014): grid-based GPU fire with combustion and raymarching
- Ignis Divinus (CS184, UC Berkeley, 2025): blackbody color table

Godot documentation and specifications:

- [Compute shaders](https://docs.godotengine.org/en/latest/tutorials/shaders/compute_shaders.html), [`RenderingDevice`](https://docs.godotengine.org/en/latest/classes/class_renderingdevice.html), [Compositor](https://docs.godotengine.org/en/latest/tutorials/rendering/compositor.html), [`Texture3DRD`](https://docs.godotengine.org/en/latest/classes/class_texture3drd.html), [particle shaders](https://docs.godotengine.org/en/latest/tutorials/shaders/shader_reference/particle_shader.html), [environment and post-processing](https://docs.godotengine.org/en/latest/tutorials/3d/environment_and_post_processing.html)
- [GLSL_EXT_ray_query](https://github.com/KhronosGroup/GLSL/blob/main/extensions/ext/GLSL_EXT_ray_query.txt) (Khronos): ray queries in compute

Papers and studies:

- Stam, [Stable Fluids](https://doi.org/10.1145/311535.311548), SIGGRAPH 1999
- Fedkiw, Stam and Jensen, [Visual Simulation of Smoke](https://doi.org/10.1145/383259.383260), SIGGRAPH 2001 (vorticity confinement)
- Feldman, O'Brien and Arikan, [Animating Suspended Particle Explosions](https://doi.org/10.1145/1201775.882336), SIGGRAPH 2003 (gas expansion)
- Selle et al., [An Unconditionally Stable MacCormack Method](https://doi.org/10.1007/s10915-007-9166-4), 2008
- Harlow and Welch, [staggered (MAC) grid](https://doi.org/10.1063/1.1761178), Physics of Fluids 1965
- Bridson and Müller-Fischer, [Fluid Simulation](https://www.cs.ubc.ca/~rbridson/fluidsimulation/fluids_notes.pdf), SIGGRAPH course 2007
- Crane, Llamas and Tariq, [Real-Time Simulation and Rendering of 3D Fluids](https://developer.nvidia.com/gpugems/gpugems3/part-v-physics-simulation/chapter-30-real-time-simulation-and-rendering-3d-fluids), GPU Gems 3
- Henyey and Greenstein, [Diffuse Radiation in the Galaxy](https://doi.org/10.1086/144246), 1941 (scattering in smoke)
- Wyman, Sloan and Shirley, [approximations of the CIE 1931 curves](https://jcgt.org/published/0002/02/01/), JCGT 2013 (blackbody color)

## License

MIT, see [`LICENSE`](LICENSE). Use, change and redistribute freely, keeping the copyright notice.
