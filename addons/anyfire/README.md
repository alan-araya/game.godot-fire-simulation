# AnyFire

Real-time simulated fire for Godot 4.8. Every flame is a small fluid simulation on the GPU: it trails behind the torch
you move, flows around solids, lights its surroundings and sets fire to what it touches.

- 14 prefabs: candles, hand torch, campfire, brazier, fire barrel, crystal brazier, gas burner, ground fire, flamethrower,
  rocket nozzle, smoke column, fireball, explosion and explosive barrel.
- Any object of yours can catch fire, spread it, char and burn down.
- Self-contained: no autoload, no compositor, nothing to set on the camera. MIT.

## Install

Copy `addons/anyfire` into your project and drag a prefab from `addons/anyfire/prefabs` into a 3D scene. It burns in the
editor too. There is nothing to enable in Project Settings → Plugins; the plugin only adds a warning when the renderer has
no compute shaders.

The renderer should be **Forward+** or **Mobile**. See [Without compute shaders](#without-compute-shaders) for
Compatibility.

## First steps

```gdscript
# a fire from a prefab
var fire: Node3D = preload("res://addons/anyfire/prefabs/campfire.tscn").instantiate()
add_child(fire)

# a fire from a profile, with no model
var torch := AnyFire.new()
torch.profile = preload("res://addons/anyfire/profiles/torch.tres")
add_child(torch)

torch.stop()         # stops feeding it: flame and smoke die out, then `finished`
torch.play()         # lights it again
torch.extinguish()   # out at once, smoke included

# an explosion: it explodes on its own and frees itself
var boom: AnyFireExplosion = preload("res://addons/anyfire/prefabs/explosion.tscn").instantiate()
boom.size = 0.5
add_child(boom)
boom.global_position = where

# a fireball
var ball: AnyFireProjectile = preload("res://addons/anyfire/prefabs/fireball.tscn").instantiate()
add_child(ball)
ball.launch(hand.global_position, -camera.global_basis.z * ball.speed)

# damage: about 1 inside a flame, 0 away from it
health -= 10.0 * AnyFireServer.heat_at(global_position) * delta
```

## The nodes

| Node | What it is for |
|---|---|
| `AnyFire` | a fire. `profile` says which kind (left empty, a campfire) |
| `AnyFireBurnable` | put it inside an object and the object can burn |
| `AnyFireExplosion` | the explosion prefab: fireball, flash, sparks, debris, dust, push on the bodies, burn mark, sound |
| `AnyFireProjectile` | the fireball prefab: flies, hits and leaves an explosion |
| `AnyFireExplosiveBarrel` | a rigid body that explodes when it burns for a while or when a blast reaches it |
| `AnyFireCollider` | a solid the 3D fires flow around: sphere, box or capsule |
| `AnyFireWind` | wind with gusts, for the whole world or within a radius |
| `AnyFireEmbers` | makes coals, logs or runes glow along with a fire |
| `AnyFireServer` | runs everything. It creates itself; its static members are the global settings |

Every property has a description in the inspector and in the built-in help (F1).

### AnyFire

| Property | What to know |
|---|---|
| `mode` | `VOLUME` is a 3D fluid, right from any angle. `CARD` is a 2D fluid on a quad that faces the camera, dozens for the price of one volume. `AUTO` (default) uses the volume up close and the card far away, with a cross-fade |
| `size` | scales the fire as in nature: a bigger one is also slower. The scale of the node multiplies it, and both can change while it burns |
| `intensity` | strength of the emitter, 0 to 1. Above 1 the fire is overfed |
| `floor_enabled`, `floor_offset` | a solid floor below the fire. Leave it off for torches |
| `room_below` | lowers the simulated box, for a blast in mid-air |
| `use_colliders`, `wind_scale` | whether it flows around `AnyFireCollider` nodes, and how much of the wind it feels |
| `ignites` | how fast its flames, 3D or 2D, light the `AnyFireBurnable` objects they touch. 1 is a torch, 4 or more a flamethrower, 0 never lights anything |
| `jet_mask` | `JET` profiles: physics layers that stop the stream |
| `light_enabled`, `light_scale`, `shadow_enabled`, `sparks_enabled`, `smoke_enabled` | turn the parts on and off |
| `loop_sound`, `sound_db`, `sound_pitch`, `sound_bus` | played while it burns, louder with the flame |
| `volume_distance` | `AUTO`: metres (at size 1) up to which it burns in 3D |
| `sleep_distance` | beyond it the simulation stops |
| `detail_scale` | multiplies the resolution of this fire only |
| `share_cards` | still 2D fires with the same profile share a few simulations. Turn it off for a fire that must be unique |

Signals: `started`, `stopped`, `finished`. For your game logic: `is_burning()`, `is_hot()`, `heat_centre()`,
`heat_radius()` and, for jets, `heat_end()`, which is where the stream lands. `main_light()` is the strongest of its lights
right now. A hidden fire (`visible = false`) is put away: it simulates nothing, lights nothing, heats nothing and makes no
sound until you show it again.

### AnyFireBurnable

Put the node inside the object (or point `target` at it). It needs no special mesh, UVs or collision shape: the surface is
sampled into a small 3D grid when the scene loads, and the fire spreads over that grid.

```gdscript
$Tree/AnyFireBurnable.ignite(hit.position)            # lights the surface around a point
$Tree/AnyFireBurnable.ignite_all()                    # the whole object at once
$Tree/AnyFireBurnable.extinguish(splash_point, 1.0)   # water
$Tree/AnyFireBurnable.reset()                         # back to new
$Tree/AnyFireBurnable.burnt_out.connect(func(consumed: float) -> void: print("consumed: ", consumed))
```

- `vanishing`: names of the meshes that disappear as they burn, such as leaves and straw. `fireproof`: the ones that do
  not burn, such as stone and iron. Part of the name is enough.
- `spread_speed`, `climb`, `burn_time` and `ember_time` set the pace.
- `burning_at_start`: already on fire when the scene opens.
- `catches_fire`: other fires light it, with no code: a torch held against it, a flamethrower, the crate next to it.
- An object that never burns costs nothing per frame, and neither does one that has burnt out. Leave the node in it: if you
  free the node and keep the object, the object looks new again.
- Added a mesh, or changed one? Call `build()`: it measures the object again, and the object is back to new.
- `StandardMaterial3D` and `ORMMaterial3D` are replaced by a copy that knows how to burn. The copy keeps the colour, the
  normal, roughness and metallic maps, transparency (as alpha scissor), backlight, vertex colours and the scale of the
  first UV; emission, detail layers and triplanar mapping are lost.
- To burn an object with your own shader, include `res://addons/anyfire/shaders/anyfire_burnable.gdshaderinc` in it, as
  `anyfire_burnable.gdshader` does; other `ShaderMaterial`s stay as they are. The `clock` uniform is set for you: do not
  use `TIME` together with `discard`, or Godot redraws every shadow of the object in every frame.

### Explosions, fireballs and barrels

- `AnyFireExplosion` pushes the rigid bodies within `blast_radius`, lights the burnables near it and calls
  `on_blast(from: Vector3, power: float)` on the bodies that have that method. Use it for damage.
- It looks for the ground below it. Near the ground the blast raises dust and leaves a burn mark and a few small fires; in
  mid-air it is a round ball. `finished` is emitted when the smoke is gone and nothing burns on the ground any more, and
  the node frees itself once the burn mark has faded.
- `AnyFireProjectile` emits `hit(collision)`, with the result of the ray cast.
- `AnyFireExplosiveBarrel` explodes after `fuse` seconds in the flames, or when another blast reaches it. `chain_delay`
  spreads a chain reaction over time.

What an explosion throws around:

| Property | What to know |
|---|---|
| `size` | scales everything. As in nature, a bigger blast is also slower |
| `particles` | multiplies the numbers below. 0 leaves only the fire, the smoke and the flash |
| `sparks`, `dirt`, `pieces`, `burning_pieces`, `dust`, `dirt_spray` | how many of each |
| `dust_color` | the colour of your ground: snow, sand, grass |
| `flash` | the flash of the first instant. 0 turns it off |
| `ground_fires`, `ground_fire_life` | the small fires left on the ground |
| `scorch`, `scorch_life` | the burn mark |

Set them before the node enters the tree, which is when the particles are prepared. Nothing simulates these particles: the
vertex shader works out where each one is from the age of the blast. They follow `AnyFireServer.time_scale` and look the
same in the three renderers.

Call `AnyFireServer.prewarm(self, preload("res://addons/anyfire/profiles/explosion.tres"), 3)` from your loading screen,
with a 3D camera active, so the first explosion does not have to create its textures, meshes and shaders in the middle of
the game. On the test machine creating the first one takes 29 ms without it and less than 1 ms with it.

## Make your own fire

Duplicate a `.tres` from `profiles/`, give it to an `AnyFire` and change it in the inspector: the flame in the editor
changes with it. Units are metres and seconds.

| To get | Change |
|---|---|
| longer flames | lower `burn_rate` and `cooling`, more `fuel` |
| a faster, more nervous fire | more `buoyancy` and `turbulence`, smaller `eddy_size` |
| tongues that bend in an S | `sway`, `sway_speed` |
| black smoke | `dirty_smoke`, `smoke_density`, a dark `smoke_color` |
| a solid flame with a sharp edge | higher `flame_density` |
| magic colours | `palette` `TINTED` with a `tint`, or `GRADIENT` from the coldest to the hottest gas |
| the blue of gas and of a candle's foot | `reaction_light`, `reaction_color` |
| a dark crust with glowing cracks | `core_heat` (3D only) |
| a flamethrower | shape `JET`: `jet_length`, `jet_opening`, `jet_fall`. The stream leaves along the node's -Z |
| a gas burner | shape `PORTS`: a ring of small flames |
| an explosion | shape `BLAST`: a ball that swells to `emitter_size` in `duration` seconds and is let go. With `start_size`, `growth_delay` and `growth_time` the simulated box starts small, for a detailed ball, and opens up as the smoke climbs |
| a finer simulation | `detail`. The cost grows with the cube of it |
| no 2D version | `card_height = 0` |

`volume_size` is the simulated box: leave room above the flame for the smoke. Gas that reaches the border fades out.

## Cost and budgets

The settings are static members of `AnyFireServer`:

| Setting | Default | What it does |
|---|---|---|
| `quality` | `HIGH` | cells of every fire. Applies to fires lit from then on; `restart()` applies it to one that is burning |
| `max_volumes` | 6 | how many `AUTO` fires may be 3D at the same time, the nearest first |
| `max_cells` | 9 million | 3D cells for the whole game. Close to the limit, new fires get a coarser grid |
| `max_shadows` | 4 | how many fires cast real shadows, one light each, the nearest first |
| `wind` | none | wind for the whole world, added to the `AnyFireWind` nodes |
| `time_scale`, `paused` | 1, off | slow motion and pause |
| `ambient_override` | automatic | ambient light on the smoke |

Nine objects burning at once, on an RTX 4060 Laptop at 1600×900 and 60 fps:

| `quality` | 3D cells | GPU memory | simulation (GPU) |
|---|---|---|---|
| `LOW` | 1.2 M | 33 MB | 2.5 ms |
| `MEDIUM` | 3.8 M | 107 MB | 3.9 ms |
| `HIGH` | 8.6 M | 242 MB | 6.2 ms |
| `ULTRA` | 10.3 M | 290 MB | 7.2 ms |

Fifteen fires in an otherwise empty project (8 volumes, 8.4 M cells), with no frame limit: 277 fps in Forward+, 398 in
Mobile. A hundred torches hold 60 fps with about 2 ms of simulation, and four hundred run at 52 to 56 fps. One explosion
takes 1.2 ms of simulation at `HIGH`.

## Tips

- **Picture.** The colours are HDR and expect tone mapping and glow. The example scenes use AgX, additive glow with
  intensity 0.34 and HDR threshold 1.15. With linear tone mapping the brightest part of a flame clips to a flat, pale
  colour.
- **Shadows are the expensive part.** A fire that moves redraws the shadows of everything around it. Lower `max_shadows`
  before you lower `quality`, and turn off `cast_shadow` on the thing that carries the fire: the prefab of the hand torch
  does it.
- **Mobile and Compatibility light each mesh with eight point lights at most**, the ones nearest to its middle, faint or
  not. Split a large ground into tiles, and turn off `light_enabled` in the fires that can do without it. In both, the
  small fire lights next to an explosion go out while it is bright, so that they do not take its place.
- **No fire shadows on the ground in Compatibility?** It draws none on a plane made of a single square of 200 m or more.
  Give the `PlaneMesh` some subdivisions. Only one explosion at a time casts shadows there: that renderer adds up lights
  with shadows in sRGB, and several would turn the ground white.
- **Small lights.** `light_falloff` and `light_radius` of the profile control how the light behaves right next to the
  flame. Candles use a lower falloff so that they do not burn out the wax.
- **Vertical sync.** Use Mailbox (`display/window/vsync/vsync_mode`). On our test laptop, plain V-Sync lowers the clock of
  the GPU, and the same scene falls to a few frames per second.
- **The editor is slow with fires on screen?** For the same reason, set Editor Settings → Interface → Editor → Display →
  V-Sync Mode to Mailbox. On that laptop a scene with five fires went from 4 to more than 130 fps. You can also turn off
  `preview_in_editor`.
- **Sound.** Several fires and explosions at once can clip. Put an `AudioEffectHardLimiter` on the Master bus.

## Without compute shaders

The Compatibility renderer cannot run the simulation. The same scenes still work there: flames are drawn from animated
noise, and objects burn with a simpler model that runs on the CPU and emits the same signals. The fireball of an explosion
is built from puffs, with the same sparks, debris and dust around it. Lights, embers and sounds are the same. There is no
simulated smoke, and flames ignore colliders. It was tested on Windows; web exports, which use this renderer, were not.

## Known limits

- 2D fires ignore colliders and look flat when seen from right above. Use `VOLUME` where that matters.
- The smoke is lit by its own fire and by the brightest directional light, not by other lamps.
- A 3D fire takes the 8 nearest colliders.
- `AnyFireBurnable` burns `MeshInstance3D` nodes and moves with the object, but it does not follow a skeleton: the grid is
  made from the mesh at rest.
- The particles of an explosion bounce on the ground below it and go through everything else.
- The first fire of a kind may take one longer frame (26 ms on the test machine) to create its textures: see `prewarm()`.

## Credits

The 2D mode was inspired by a demo by rAnMA ([@r4nM4_64](https://x.com/r4nM4_64)) of a real-time 2D fluid on a billboard.
Pixels share samples in groups of four, an idea from Eric Penner's "Shader Amortization using Pixel Quad Message Passing"
(GPU Pro 2). No code or assets from either are used. Models, textures and sounds were made for this project.

By Alan Araya, with Claude Code. MIT, see [`LICENSE`](LICENSE).
