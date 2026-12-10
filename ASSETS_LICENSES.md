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
| `icon.svg` | hand-drawn in this project (SVG) | by the author |
| dragon, rock, mountains | procedural geometry generated in code (`scripts/scene/dragon.gd`, `scripts/burn/rock_body.gd`, `scripts/scene/world_env.gd`) | by the author |
| 3D noise and blackbody LUT | generated at startup (`noise_gen.comp`, `scripts/core/blackbody.gd`) | by the author |
| `docs/media/*.png` | screenshots from this project | by the author |
| HUD fonts | system fonts (Georgia / Times New Roman, Cascadia Mono / Consolas) via `SystemFont`, plus the default Godot font | nothing is redistributed in the project |

No third-party assets are distributed with the project. The assets above, like the code, are released under the MIT license in [`LICENSE`](LICENSE).

## Reference code

- The solver structure (two grids, MacCormack on gas only, soot from lost heat, compute
  raymarch with temporal filter) follows the study of the
  [lejrimostfa/force-field-vfx-threejs](https://github.com/lejrimostfa/force-field-vfx-threejs) (MIT) project,
  as in the original three.js version.
- Engine: Godot 4.8 (MIT).
