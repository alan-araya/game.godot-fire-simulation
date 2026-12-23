# Asset origin and licensing

| asset | origin | license / notes |
|---|---|---|
| `assets/textures/rock.png` | copied from `FireDemo/public/textures`; generated in Codex (GPT image) for the original project | by the author (Alan Araya) |
| `assets/textures/ground.png` | same as above | by the author |
| `assets/textures/scales.png` | same as above | by the author |
| `assets/textures/belly.png` | same as above (belly scutes, seamless) | by the author |
| `assets/textures/wing.png` | same as above (wing membrane, seamless) | by the author |
| `assets/models/tora/tora.glb`, `tora.blend` | wooden post (burnable target) modeled in Blender 5.2 by script (`tools/modelos/tora.py`: displaced cylinder, axe facets, crack booleans, voxel remesh) | generated for this project, MIT |
| `assets/models/tora/tora_albedo.png`, `_normal.png`, `_orm.png`, `tora_preview.png` | textured in ArtCraft TextureCraft 0.6.1 (`tools/modelos/tora_texturecraft.json`, run by `tools/modelos/texturizar.sh`): baked mesh maps, fill layers from the Codex wood texture, dirt generator, exported with the "Godot 4 (ORM)" preset | generated for this project, MIT |
| `assets/models/tora/ref/tora_conceito.png`, `ref/madeira_lavrada.png` | generated in Codex (GPT image): concept image and seamless hewn-oak texture | generated for this project, MIT |
| `assets/models/escudo/escudo.glb`, `escudo.blend` | iron heater shield on a stake, modeled in Blender 5.2 by script (`tools/modelos/escudo.py`: plate, rim, boss and straps, voxel remesh, curved and tilted, stake joined by a second voxel remesh) | generated for this project, MIT |
| `assets/models/escudo/escudo_albedo.png`, `_normal.png`, `_orm.png`, `escudo_preview.png` | textured in ArtCraft TextureCraft 0.6.1 (`tools/modelos/escudo_texturecraft.json`, run by `tools/modelos/texturizar.sh`): Codex hammered-iron fill, painted emblem and rivets as decals, rust/soot dirt generator, "Godot 4 (ORM)" preset | generated for this project, MIT |
| `assets/models/escudo/ref/escudo_conceito.png`, `ref/ferro_martelado.png`, `ref/escudo_emblema.png` | generated in Codex (GPT image): concept image, seamless hammered-iron texture and an original emblem (white tower on red; not a real coat of arms) | generated for this project, MIT |
| `assets/models/escudo/ref/escudo_pintura.png`, `ref/escudo_rebites.png` | decal images made from the Codex emblem by `tools/modelos/escudo_decalques.py` (Pillow): emblem cut to the field inside the rim, chipped paint, rivet heights | generated for this project, MIT |
| `assets/models/tocha/tocha.glb`, `tocha_ponta.glb`, `tocha.blend` | medieval wall torch modeled in Blender 5.2 by script (`tools/modelos/tocha.py`): forged iron bracket (plate, nails, arm, collar, scroll, cup; voxel remesh, hammer-mark noise, decimate), tapered wooden handle, and the burnable tip (spiral-wrapped cloth bulb, voxel remesh); `tocha.glb` assembled with embedded textures by `tools/modelos/tocha_montar.py` | generated for this project, MIT |
| `assets/models/tocha/tocha_ponta_albedo.png`, `_normal.png`, `_orm.png`; textures embedded in `tocha.glb`; `tocha_preview.png` | textured in ArtCraft TextureCraft 0.6.1 (`tools/modelos/tocha_texturecraft.json` for bracket and handle, `tools/modelos/tocha_ponta_texturecraft.json` for the tip, run by `tools/modelos/texturizar.sh tocha`): Codex fills, fiber mask generated from the spiral by `tocha.py`, "Godot 4 (ORM)" preset; preview rendered in Blender (Cycles) | generated for this project, MIT |
| `assets/models/tocha/ref/tocha_conceito.png`, `ref/ferro_forjado.png`, `ref/madeira_cabo.png`, `ref/pano_piche.png` | generated in Codex (GPT image): concept image and seamless wrought-iron, handle-wood and tarred-cloth textures | generated for this project, MIT |
| `assets/models/boneco/*.res`, `scenes/burnables/boneco.tscn` | test dummy (12 segments) and its shield (wooden boards, iron rim, boss and straps), procedural closed meshes built by `tools/modelos/boneco.gd` (deformed subdivided boxes and a torus) | generated for this project, MIT |
| `assets/textures/boneco/escudo_tabuas.png`, `escudo_ferro.png`, `*_orm.png` | made by `tools/texturas/boneco_escudo.py` (Pillow) from the Codex textures `assets/models/tocha/ref/madeira_cabo.png` (six boards with dark gaps and nails) and `ref/ferro_forjado.png`; ORM maps are flat colors | generated for this project, MIT |
| `assets/models/tocha/ref/pano_trama.png` | made from `ref/pano_piche.png` by `tools/modelos/tocha_pano.py` (Pillow): a clean band of the weave, mirrored and stacked to tile without the fringes | generated for this project, MIT |
| `assets/textures/corredor/ref/parede_codex.png`, `ref/piso_codex.png`, `ref/teto_codex.png` | generated in Codex (GPT image): castle wall of dressed stone blocks, worn stone flagstones with earth joints, low ceiling of dark stone slabs with old soot (raw albedo, edges mirror-blended by Codex) | generated for this project, MIT |
| `assets/textures/corredor/parede_*.png`, `piso_*.png`, `teto_*.png` (`_albedo`, `_normal`, `_orm`) | made from the Codex albedos by `tools/texturas/corredor.py` (numpy + Pillow): seamless tiling redone by a joint-following minimum cut, light gradient removed, height/normal (OpenGL), occlusion and roughness derived from the albedo; 2048 px = 2 m | generated for this project, MIT |
| `assets/models/escudo_aco/escudo_aco.res`, `scenes/escudo_aco.tscn`, `assets/materials/aco_polido.tres` | polished steel heater shield for the corridor, procedural mesh built by `tools/modelos/escudo_aco.gd` (face height field, tube rim, flat back); material is the project's `steel_mirror.gdshader`, no textures | generated for this project, MIT |
| `assets/textures/corredor/fuligem.png` | procedural soot decal (RGBA) for above each torch, generated by `tools/texturas/corredor.py` | generated for this project, MIT |
| `addons/anyfire/props/**` (hand torch, campfire, brazier, candles, barrels and debris, crystal brazier, gas burner, flamethrower, rocket nozzle) | modeled and baked by script in Blender 5.2 (`tools/modelos/anyfire/`), procedural materials plus this project's own textures (`tocha/ref/*`, `tora/ref/madeira_lavrada.png`, `assets/textures/rock.png`); the baked maps are the `.jpg` files next to each `.glb` (`tools/modelos/glb_externo.py`); flame pictogram drawn by script | generated for this project, MIT |
| `addons/anyfire/props/puffs.png`, `scorch.png` (smoke puffs and burn mark of the explosions) | computed from scratch by `tools/anyfire/sprites.py` (NumPy): no photos; the puffs store how light enters them from each side, not a colour | generated for this project, MIT |
| `assets/models/anyfire/**` (cottage, trees, crates, woodpile, haystack, cart, fence, target dummy, pillar, rocks, grass) | modeled by script in Blender 5.2 (`tools/modelos/anyfire_cenario/`); albedos generated in Codex (GPT image) for this project, raw files in `ref/` there; normal and ORM maps by `texturas.py`; the maps used by more than one model are in `assets/models/anyfire/texturas/` | generated for this project, MIT |
| `assets/textures/anyfire/*` (meadow, dirt, concrete) | Codex (GPT image) albedos made seamless, normal and ORM derived by `texturas.py` | generated for this project, MIT |
| `addons/anyfire/sounds/*.wav` | synthesized from scratch by `tools/anyfire/sons.py` (NumPy): no recordings and no samples | generated for this project, MIT |
| `assets/ui/menu/*.jpg` | screenshots of the project's scenes (`tools/cenas/miniaturas.sh`) | by the author |
| castle corridor | geometry built in code (`scripts/scene/corridor.gd`: walls, pilasters, arches) | by the author |
| `icon.svg` | hand-drawn in this project (SVG) | by the author |
| dragon, rock, mountains | procedural geometry generated in code (`scripts/scene/dragon.gd`, `scripts/burn/rock_body.gd`, `scripts/scene/world_env.gd`) | by the author |
| 3D noise and blackbody LUT | generated at startup (`noise_gen.comp`, `scripts/core/blackbody.gd`) | by the author |
| `docs/media/*` (`.png`, `anyfire.webp`, `anyfire-prefabs.jpg`) | pictures and recordings of this project (`tools/cenas/filme.sh`, `tools/cenas/folha_prefabs.sh`) | by the author |
| interface fonts | system fonts via `SystemFont`: Georgia or Times New Roman for titles, Segoe UI or Arial for the rest (Cinzel, SF Pro and Noto Sans where installed) | nothing is redistributed in the project |

No third-party assets are distributed with the project. The assets above, like the code, are released under the MIT license in [`LICENSE`](LICENSE).

## Reference code

- The solver structure (two grids, MacCormack on gas only, soot from lost heat, compute
  raymarch with temporal filter) follows the study of the
  [lejrimostfa/force-field-vfx-threejs](https://github.com/lejrimostfa/force-field-vfx-threejs) (MIT) project,
  as in the original three.js version.
- Engine: Godot 4.8 (MIT).
