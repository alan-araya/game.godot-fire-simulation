# Asset origin and licensing

| asset | origin | license / notes |
|---|---|---|
| `assets/textures/rock.png` | copied from `FireDemo/public/textures`; generated in Codex (GPT image) for the original project | by the author (Alan Araya) |
| `assets/textures/ground.png` | same as above | by the author |
| `assets/textures/scales.png` | same as above | by the author |
| `assets/textures/belly.png` | same as above (belly scutes, seamless) | by the author |
| `assets/textures/wing.png` | same as above (wing membrane, seamless) | by the author |
| `icon.svg` | hand-drawn in this project (SVG) | by the author |
| dragon, rock, mountains | procedural geometry generated in code (`scripts/scene/dragon.gd`, `scripts/sim/rock.gd`, `scripts/scene/world_env.gd`) | by the author |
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
