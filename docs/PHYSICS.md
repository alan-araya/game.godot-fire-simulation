# The Physics Behind AnyFire

**How to simulate fire on the GPU in Godot with very high fidelity and realism**

*[Versão em português](FISICA.md) · [PDF](PHYSICS.pdf)*

> AnyFire grew out of a web project by the same author:
> **[Dracarys in three.js + WebGPU](https://github.com/alan-araya/ai.fable5_2.fire-simulation)**.
> The [Dracarys scene](DRACARYS.md), its port to Godot, follows that solver, its constants and its
> scene step by step, and adds the staggered grid, ray-traced shadows and cinematic
> post-processing. The numbers and pictures below come from that scene; the fires of the
> [addon](../addons/anyfire/README.md) run the same physics in small boxes.

![The dragon breathing fire in the inferno preset](media/inferno-perfil.png)

The fire in AnyFire is not a video or a canned animation. It is **simulated hot air**,
driven by the same equations used to study real flows. The screen shows the result of that math.

Every frame solves, at the same time:

- **a nearly incompressible fluid**: the air pushed by the breath;
- **a combustion reaction**: fuel burns, releases heat and gives off smoke;
- **the light a hot body emits** (Planck's law), which gives the flame its color;
- **the path of light through the smoke** (radiative transfer), which gives it volume;
- **80,000 embers** carried by the simulation's own wind;
- **a rock that heats up, cracks and melts**.

## By the numbers

| | `inferno` preset |
|---|---|
| simulated gas cells | **14.2 million** (384 × 192 × 192) |
| simulation steps per second | **60**, with a fixed 1/60 s step |
| pressure updates per second | **4.2 billion** (1.77 M cells × 40 iterations × 60) |
| up to **253 million** ray steps per frame | 1600 × 900 pixels × 176 steps |
| frames per second (RTX 4060 Laptop) | **65 to 90**; the three.js original ran at 29 to 35 |

Godot 4.8 runs 35 GLSL compute programs on the GPU.

---

## 1. The world: a box of air cut into little cubes

The scene fits in a **16 × 8 × 8 meter** box divided into cells. Each cell stores soot,
temperature and fuel. Another grid stores the air velocity.

Not everything needs the same resolution. The gas uses the densest grid. Velocity uses
half that resolution; nearby light, a quarter. An even smaller grid marks the occupied
regions so rendering can skip empty air.

![The four grids and how many cells each one has](fisica/grades.en.png)

| grid | resolution in `inferno` | what it stores |
|---|---|---|
| gas | 384 × 192 × 192 | soot, temperature, fuel, burn rate |
| velocity and pressure | 192 × 96 × 96 | air velocity (on cell faces) and pressure |
| near light | 96 × 48 × 48 | fire light already spread through the volume |
| far light and mask | 48 × 24 × 24 | long-range light and "is there gas here or not" |

Temperature is normalized from 0 to 2. A value of 1 is about 1900 K; 2 is 3000 K.

---

## 2. The air: the Navier-Stokes equations

Air carries its own motion. The breath, the wind and the heat also push it. The simulation
keeps it from being compressed, but lets it expand where something is burning.

The Navier-Stokes equations sum up this behavior. Here the expansion $e$ is an exception
to the incompressibility condition:

$$
\frac{\partial \mathbf{u}}{\partial t} + (\mathbf{u}\cdot\nabla)\,\mathbf{u} = -\nabla p + \nu\,\nabla^2 \mathbf{u} + \mathbf{f}
\qquad\qquad
\nabla\cdot\mathbf{u} = e
$$

| term | name | what it means for the fire |
|---|---|---|
| $(\mathbf{u}\cdot\nabla)\mathbf{u}$ | advection | air carries its own motion: the breath keeps moving |
| $-\nabla p$ | pressure | air flees from where it is squeezed; this is what makes it incompressible |
| $\nu\nabla^2\mathbf{u}$ | viscosity | smooths the velocity; the effect grows with temperature |
| $\mathbf{f}$ | forces | the jet, the buoyancy of hot air, the wind, the rock |
| $e$ | expansion | burning gas takes up more space and pushes the surrounding air |

### The forces

**Buoyancy.** Hot air rises and heavy smoke sinks:

$$
f_y = \beta\,T - w\,s
\qquad (\beta = 3.4,\; w = 0.05)
$$

where $T$ is temperature and $s$ is soot.

**Vorticity confinement** (Fedkiw, Stam and Jensen, 2001). The grid weakens small eddies.
This force measures how the air spins ($\boldsymbol{\omega} = \nabla\times\mathbf{u}$) and
reinforces it:

$$
\mathbf{f}_{\text{conf}} = \varepsilon\,h\,(\mathbf{N}\times\boldsymbol{\omega}),
\qquad
\mathbf{N} = \frac{\nabla\lvert\boldsymbol{\omega}\rvert}{\lVert\nabla\lvert\boldsymbol{\omega}\rvert\rVert}
$$

That is why the tongues of fire curl instead of forming a smooth tube.

**Fine turbulence.** A **divergence-free** noise field adds swirls without compressing
the air. Its strength grows with temperature, soot and speed.

**The rock.** The program removes any velocity pointing into the rock. The air has to
go around it.

---

## 3. Carrying things on the wind: advection

To know what will reach a point, the simulation follows the wind backwards and reads
the gas at the point of origin.

This is the **semi-Lagrangian** method (Stam, 1999). Advection stays stable even with the
jet at 34 m/s.

$$
q^{\,n+1}(\mathbf{x}) = q^{\,n}\big(\mathbf{x} - \mathbf{u}\,\Delta t\big)
$$

The gas uses two half steps (second-order Runge-Kutta) to follow the curve of the wind.

The plain method blurs the smoke. From the `medium` preset up, **MacCormack** (Selle et
al., 2008) reduces that loss: it steps forward, steps back and corrects half of the measured error.

$$
\hat\phi = A(\phi),\qquad
\bar\phi = A^{-1}(\hat\phi),\qquad
\phi^{\,n+1} = \hat\phi + \tfrac{1}{2}\big(\phi - \bar\phi\big)
$$

The correction is clamped between the values of the 8 source cells. This prevents
creating gas where there was none.

---

## 4. Keeping the air from being compressed: pressure and projection

After the pushes, some regions pile up air. Pressure redistributes that flow while
respecting the flame's expansion. The program computes the pressure and corrects the velocity:

$$
\nabla^2 p = \nabla\cdot\mathbf{u}^{*} - e
\qquad\Longrightarrow\qquad
\mathbf{u} = \mathbf{u}^{*} - \nabla p
$$

The **Jacobi** method repeats an average of the 6 neighbors 40 times per step in `inferno`.
The GPU computes every cell in parallel. Here $b_i$ is the divergence corrected for the
expansion and $h$ is the width of one cell:

$$
p_i \leftarrow (1-\omega)\,p_i + \omega\,\frac{\sum_{\text{6 neighbors}} p_j - h^2\,b_i}{6},
\qquad \omega = \tfrac{6}{7}
$$

### The staggered grid

The original project stores velocity at the **center** of each cell. In our measurements,
that layout removed only **half** of the compression, even with more iterations. The
pressure solve and the velocity correction treat an alternating, checkerboard-like pattern
differently.

The **staggered (MAC) grid** of Harlow and Welch (1965) stores each velocity component on
a cell **face**, where air actually flows through. Pressure and flow then use the same
difference between cells. The remaining compression follows the Jacobi error, which halves
every time the iterations double.

![Divergence left after projection, measured in both layouts](fisica/divergencia.en.png)

*Measured in `inferno` with `--diag`: average of three readings with the fire on.*

In practice, the fire now flows around the rock like a real flow, and the tongues of
flame got sharper.

![Collocated grid (left) and staggered grid (right)](media/mac-comparacao.png)

The weight $\omega = 6/7$ damps the checkerboard error. Without it, that error leaked back
into the velocity and every smaller preset became unstable, even in still air.

---

## 5. The fire: combustion

The dragon injects hot fuel. Above the ignition temperature it burns and heats the gas.
As it cools, slow gas produces soot, which forms the smoke.

In the reaction of each cell, every step:

$$
\begin{aligned}
q &= \min\!\big(F,\; k\,\Delta t\;S_{\mathrm{ign}}(T)\big) && \text{amount that burns}\\
F &\leftarrow F - q && \text{the fuel runs out}\\
T &\leftarrow T + H\,q && \text{burning releases heat}\\
T &\leftarrow \max\!\big(0,\;T\,e^{-c\,(1+1.2\,\ell)\,\Delta t} - 0.4\,T^4\,\Delta t\big) && \text{cools by contact and radiation}\\
s &\leftarrow \big[s + Y\,\Delta T_{\text{lost}}\;\ell\;\big(1 - S_{\mathrm{hot}}(T)\big)\big]e^{-d\,\Delta t} && \text{soot appears, and also fades}
\end{aligned}
$$

- $S_{\mathrm{ign}}$ rises from 0 to 1 between $T=0.1$ and $T=0.28$; $S_{\mathrm{hot}}$
  does the same between $T=0.35$ and $T=0.95$.
- $\ell$ approaches 1 in **slow** gas and 0 in fast gas. $\Delta T_{\text{lost}}$ is the
  temperature drop in that step. So the core of the jet tends to stay clean.
- The $T^4$ term approximates radiative loss: hotter bodies lose heat faster.
- Burning also feeds the expansion $e$ from section 2 (Feldman, O'Brien and Arikan, 2003):
  burning gas pushes the surrounding air, and the flame "inflates".

The chart shows a single isolated cell, with no wind, under these rules:

![Fuel, temperature and soot of a burning cell](fisica/combustao.en.png)

In the fast jet, the fuel runs out in 0.3 s and almost no smoke is left. Outside it,
the burn leaves soot that takes seconds to fade.

---

## 6. The color of fire: blackbody radiation

A very hot body emits light. For an ideal blackbody, temperature sets the color: red in
the cooler regions, orange and yellow in the hotter ones. Planck's law describes the light
emitted at each wavelength:

$$
B(\lambda, T_{\mathrm K}) = \frac{2hc^2}{\lambda^5}\;\frac{1}{e^{hc/(\lambda k_B T_{\mathrm K})} - 1}
$$

Here $T_{\mathrm K}$ is the temperature in kelvin. The code sums samples from 380 to 780 nm
and weights them by the sensitivity of the human eye (CIE 1931). It then converts to RGB,
adjusts saturation and writes 256 colors into a table. Every gas sample looks up this table.

![The color and brightness of fire at each temperature](fisica/lut-corpo-negro.en.png)

Total physical brightness grows with $T_{\mathrm K}^4$, and even faster in the visible
range. To fit into a real-time image, the code compresses the intensity. In the formula
below, $T$ is the normalized temperature again:

$$
I(T) = \operatorname{smoothstep}(0.1,0.4;T)\;T^{2.2}\,\big(1 + 0.9\,T^2\big)
$$

The curve starts to glow above $T=0.1$, about 910 K. Below that the gas stays dark; the
Draper point is near 800 K.

### The light the fire casts on the scene

The fire lights the smoke, the dragon, the rock and the ground. To spread that light
through the volume, each cell receives part of its neighbors' light. Soot reduces that share:

$$
L_i \leftarrow E_i + \tau_i\;\overline{L}_{\text{neighbors}},
\qquad \tau_i = 0.992\,e^{-0.1\,(1.9s_i+0.4T_i)h}
$$

When **hardware ray tracing** is available, each cell casts rays toward the fire and
estimates how much of it it can see. That way the dragon and the rock cast shadows in this light.

---

## 7. Drawing the volume: radiative transfer

To draw the fire, one ray per pixel leaves the camera and crosses the box in up to 176
steps in `inferno`. At each step it adds the emission and the light scattered by the gas.
Absorption dims the light coming from behind, following Beer-Lambert:

$$
C = \sum_{i} \big(L_i + E_i\big)\,\big(1 - e^{-\sigma_i\,\Delta l}\big)\,\mathcal{T}_i,
\qquad
\mathcal{T}_{i+1} = \mathcal{T}_i\,e^{-\sigma_i\,\Delta l}
$$

- $E_i$ comes from the blackbody table; $L_i$ gathers fire light and moonlight scattered
  by the smoke. Emission and absorption accumulate together, giving the thick flame body.
- Extinction is $\sigma=0.9\dfrac{\rho^2}{\rho+0.35}+4.5T\operatorname{smoothstep}(0.12,0.34;T)$,
  with $\rho=1.9s$. Thin smoke nearly disappears; dense smoke gets an outline.
- The ray stops at the scene depth, so the fire passes behind the dragon.
- When the mask says a region is empty, the ray skips it without reading the gas grid.

### Moonlight in the smoke: Henyey-Greenstein scattering

Smoke scatters more light forward than sideways. Looking toward the moon, the edge of the
smoke lights up; with the moon behind you, it darkens.

$$
p_{\mathrm{rel}}(\theta) = \frac{1 - g^2}{\big(1 + g^2 - 2g\cos\theta\big)^{3/2}},
\qquad g = 0.35
$$

![Where the smoke scatters moonlight](fisica/fase-hg.en.png)

The factor $p_{\mathrm{rel}}$ averages 1 over all directions, as in the shader.

Each pixel starts its ray at a random offset that changes every frame (a golden-ratio
sequence). This trades visible banding for fine noise, which a **temporal filter**
averages across frames.

---

## 8. Embers: particles on the wind

Each ember follows the simulation's wind, falls, flickers and bounces on the ground.
The GPU updates its velocity like this:

$$
\mathbf{v} \leftarrow \mathbf{v} + \big(\mathbf{u}_{\text{fluid}} - \mathbf{v}\big)\,\min(1,\;3.2\,\Delta t) + \big(\mathbf{r} + \mathbf{g}\big)\,\Delta t,
\qquad g = -2.6\ \text{m/s}^2
$$

There are 80,000 particles on the GPU. They spawn at the impact, inside the jet and on the
glowing rock, and each one reads the fluid velocity at its own position. On the ground, an
ember loses half its horizontal speed and bounces back with 30% of its vertical speed.

---

## 9. The rock that melts

Each of the rock's roughly 20,000 vertices stores heat and a melt amount. Heat flows to
the neighbors, rises at the jet's impact and fades over time:

$$
h \leftarrow h + \underbrace{(\bar h_{\text{neighbors}}-h)\min(1,\;2.2\,\Delta t)}_{\text{conduction}}
+ \underbrace{Q_{\text{jet}}\,\Delta t}_{\text{impact}}
- \underbrace{h\,(0.035+0.11\,h)\,\Delta t}_{\text{loss to the air}}
$$

$$
\text{if } h > 0.72:\qquad m \leftarrow m + 0.16\,(h-0.72)\,\Delta t
$$

$Q_{\text{jet}}$ is larger on faces turned toward the breath, and the loss to the air
shrinks while the jet is hitting. Above $h = 0.72$ the rock melts ($m \to 1$) and flows.
The new shape also changes the obstacle the air flows around.

### Wood and iron: the same math, another material

The rock is one of the things that burn (T switches the target). The rules above work for any mesh;
the material (a `.tres` file) changes the numbers and turns on two behaviors.

**Wood (the post).** It conducts little, so the surface heats up on its own, and it is also heated
by the hot gas around it: the flames that rise set the wood above on fire. Above ignition
($h > 0.32$, about 300 °C) the vertex catches fire ($b \to 1$), and the burning sustains itself and
consumes the wood:

$$
h \leftarrow h + 0.2\,b\,\Delta t
\qquad\qquad
m \leftarrow m + 0.018\,b\,\Delta t
$$

The burning surface releases fuel gas into the simulation (pyrolysis). It burns around the post under
the same rules as section 5, so the post keeps burning after the breath stops. Once consumed, the
surface recedes by up to 22 cm and turns to ash.

**Iron (the shield).** It absorbs about one ninth of the jet's heat that the rock absorbs and conducts
six times faster: it heats slowly and all over. At its skin, the part of the flow coming in bounces
back with a restitution $e$, and the jet spreads to the sides:

$$
\mathbf{u} \leftarrow \mathbf{u} - (1+e)\,\min(\mathbf{u}\cdot\mathbf{n},\,0)\,\mathbf{n},
\qquad e = 0.6
$$

Embers bounce off it with 75% of their speed. The paint burns off and the oxide changes color, and
both stay after it cools. Above about 1540 °C the iron melts and sags straight down.

The fluid sees any object through a 3D signed-distance volume (64³ voxels), built on the GPU from the
mesh's vertices (jump flooding).

---

## 10. The core algorithm

Everything fits into one loop. The simulation uses fixed 1/60 s steps. If the GPU falls
behind, the fire moves more slowly to keep that step. Every frame turns the computed state
into an image.

![The algorithm: the simulation step and the drawing of each frame](fisica/algoritmo.en.svg)

```text
every frame:
    if 1/60 s has passed since the last step:
        ── GAS (14.2 M cells) ──────────────────────────────────
        advect soot, heat and fuel                 (MacCormack + RK2)
        inject the jet; burn; cool; create soot
        ── VELOCITY (1.8 M cells, MAC grid) ────────────────────
        advect the velocity on the faces
        add forces: jet, buoyancy, wind, rock
        add vorticity, turbulence and viscosity
        compute the divergence (minus the combustion expansion)
        repeat 40×: damped Jacobi for the pressure
        project: velocity ← velocity − ∇pressure
    ── LIGHT ───────────────────────────────────────────────────
    moonlight shadow; gather emission; ray-traced visibility
    diffuse the fire light through the volume
    ── IMAGE ───────────────────────────────────────────────────
    176-step raymarch per pixel (emission + scattering + Beer-Lambert)
    temporal filter; lens (aberration, anamorphic streak, soot tint)
    Godot: auto exposure → glow → AgX tone mapping → SMAA
    in parallel: move 80k embers; heat and melt the rock
```

Two rules hold the whole project together:

1. **No pass reads and writes the same texture.** Updated fields alternate between copies
   (ping-pong), so GPU threads always read complete values.
2. **The GPU does the heavy math.** It simulates the air, the light, the embers and the
   rock's heat. The CPU coordinates the passes and reads statistics asynchronously.

---

## 11. Each step, with and without

The easiest way to understand the algorithm is to turn a step off and see what is lost.
Each pair below is the same scene at the same moment (9 s after the first breath; 12 s
for the soot pair), in `inferno`, with exposure locked. On the left one step is missing;
on the right everything is on.

### Gas: MacCormack advection

Without the correction, each advection step blurs the gas a little, and 60 steps per second
wipe out the detail. With MacCormack, the folds and tongues of fire stay sharp on the same grid.

![Plain semi-Lagrangian advection (left) and with MacCormack (right)](media/etapas/gas-maccormack.en.jpg)

### Gas: the combustion that creates soot

With the studio light on so the smoke shows up, it is clear where it comes from: the heat
that slow gas loses (section 5). Without this rule the flame burns clean and nothing rises.

![No soot (left) and with soot (right)](media/etapas/gas-fuligem.en.jpg)

### Velocity: vorticity and turbulence

Without vorticity confinement and divergence-free noise, the jet becomes a smooth tube and
the fireball looks like a smudge. These forces are what curl the flame.

![No vorticity or turbulence (left) and with them (right)](media/etapas/vel-vorticidade.en.jpg)

### Velocity: the pressure projection

With only 2 Jacobi iterations, almost none of the compression leaves the field. The air
piles up against the rock instead of flowing around it, and the fire gets stuck at the
impact. With 40 iterations, it opens up around the rock.

![Pressure with 2 iterations (left) and with 40 (right)](media/etapas/vel-pressao.en.jpg)

### Light: fire light spread through the volume

Turning off the diffused light (in the smoke and in the materials), the edge of the flame
turns dark red and the ground near the rock loses its glow. This step is what lets the
fire light its own smoke.

![No fire light (left) and with it (right)](media/etapas/luz-fogo.en.jpg)

### Raymarch: drawing the volume

Without the raymarch, the simulation keeps running but is invisible: only the embers, the
glowing rock and the light the fire casts on the scene remain.

![No raymarch (left) and with it (right)](media/etapas/raymarch.en.jpg)

With few steps per pixel, the ray skips pieces of the gas. The random start of each ray
trades banding for a grid-like noise, visible in the core of the impact. With 176 steps
the volume is smooth.

![24 steps per pixel (left) and 176 (right), zoomed in](media/etapas/raymarch-passos.en.jpg)

The shots are regenerated by [`fisica/gerar_comparacoes.py`](fisica/gerar_comparacoes.py),
which runs the project with the arguments `--maccormack=0`, `--set=soot_yield=0`,
`--set=confine=0,turbulence=0,subgrid=0`, `--jacobi=2`, `--look=fire_on_smoke=0,far_on_smoke=0 --gi=0`,
`--no-volume` and `--steps=24`.

---

## 12. What it costs

![GPU time per step in inferno and frames per second for each preset](fisica/desempenho.en.png)

In `inferno`, a full step with gas, velocity, light and volume rendering costs **about
11.6 ms** of GPU time. A frame at 60 Hz has 16.7 ms. Velocity is the most expensive stage:
40 pressure iterations over 1.8 million cells per step.

---

## References

### Projects this work builds on

- [**Dracarys in three.js + WebGPU**](https://github.com/alan-araya/ai.fable5_2.fire-simulation):
  the original web project by the same author, source of the solver, the constants and the
  scene. This port follows its behavior step by step.
- [**lejrimostfa/force-field-vfx-threejs**](https://github.com/lejrimostfa/force-field-vfx-threejs) (MIT):
  the structure of the original's solver (two grids, MacCormack on the gas only, 32-bit
  pressure with an embedded solid flag, soot from lost heat, compute raymarch with a
  temporal filter).
- [**three.js `webgpu_volume_fire`**](https://github.com/mrdoob/three.js/blob/dev/examples/webgpu_volume_fire.html):
  the official TSL volumetric fire example, consulted for the original.
- [**NVIDIA FlameWorks**](https://developer.nvidia.com/gtc-fire-demo) (Green and Chentanez, GTC
  and SIGGRAPH 2014): a reference for grid-based GPU fire with combustion and raymarching.
- **Ignis Divinus** (UC Berkeley CS184 course project, 2025): the blackbody color table used
  in the raymarch.

### Godot documentation and specifications

- [Using compute shaders](https://docs.godotengine.org/en/latest/tutorials/shaders/compute_shaders.html)
  and the [`RenderingDevice`](https://docs.godotengine.org/en/latest/classes/class_renderingdevice.html) class:
  the basis of `GpuKit`, which compiles the `.comp` files, creates the 3D textures and dispatches the passes.
- [Compositor](https://docs.godotengine.org/en/latest/tutorials/rendering/compositor.html) and
  [`CompositorEffect`](https://docs.godotengine.org/en/latest/classes/class_compositoreffect.html):
  how the raymarch writes into the HDR buffer while reading the current frame's depth.
- [`Texture3DRD`](https://docs.godotengine.org/en/latest/classes/class_texture3drd.html):
  the simulation grids read by materials and particles.
- [Particle shaders](https://docs.godotengine.org/en/latest/tutorials/shaders/shader_reference/particle_shader.html):
  the `GPUParticles3D` embers that read the fluid velocity.
- [Environment and post-processing](https://docs.godotengine.org/en/latest/tutorials/3d/environment_and_post_processing.html):
  glow, AgX tone mapping and auto exposure.
- [GLSL_EXT_ray_query](https://github.com/KhronosGroup/GLSL/blob/main/extensions/ext/GLSL_EXT_ray_query.txt)
  (Khronos): the `rayQueryEXT` extension used for the fire-light shadow.

### Papers and studies

- Stam, J. [**Stable Fluids**](https://doi.org/10.1145/311535.311548). SIGGRAPH, 1999.
- Fedkiw, R.; Stam, J.; Jensen, H. W. [**Visual Simulation of Smoke**](https://doi.org/10.1145/383259.383260). SIGGRAPH, 2001.
- Feldman, B. E.; O'Brien, J. F.; Arikan, O. [**Animating Suspended Particle Explosions**](https://doi.org/10.1145/1201775.882336). SIGGRAPH, 2003.
- Selle, A. et al. [**An Unconditionally Stable MacCormack Method**](https://doi.org/10.1007/s10915-007-9166-4). Journal of Scientific Computing, 2008.
- Harlow, F. H.; Welch, J. E. [**Numerical Calculation of Time-Dependent Viscous Incompressible Flow of Fluid with Free Surface**](https://doi.org/10.1063/1.1761178). Physics of Fluids, 1965.
- Bridson, R.; Müller-Fischer, M. [**Fluid Simulation**](https://www.cs.ubc.ca/~rbridson/fluidsimulation/fluids_notes.pdf). SIGGRAPH course notes, 2007: staggered grid and pressure projection.
- Crane, K.; Llamas, I.; Tariq, S. [**Real-Time Simulation and Rendering of 3D Fluids**](https://developer.nvidia.com/gpugems/gpugems3/part-v-physics-simulation/chapter-30-real-time-simulation-and-rendering-3d-fluids). GPU Gems 3, 2007.
- Green, S.; Chentanez, N. [**NVIDIA FlameWorks: Real-Time Fire Simulation**](https://doi.org/10.1145/2633956.2658828). SIGGRAPH, 2014.
- Henyey, L. G.; Greenstein, J. L. [**Diffuse Radiation in the Galaxy**](https://doi.org/10.1086/144246). Astrophysical Journal, 1941.
- Wyman, C.; Sloan, P.-P.; Shirley, P. [**Simple Analytic Approximations to the CIE XYZ Color Matching Functions**](https://jcgt.org/published/0002/02/01/). JCGT, 2013.

The charts are generated by [`fisica/gerar_graficos.py`](fisica/gerar_graficos.py) with the
same equations and constants as the shaders. The diagram comes from [`fisica/algoritmo.en.d2`](fisica/algoritmo.en.d2).
