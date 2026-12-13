# Character pipeline: dropping in new or better models

Any `.glb` that follows these conventions animates automatically through `CharacterRig`. No code changes are needed.

## Where files go
| File | Path |
|---|---|
| 3D model | `assets/characters/<id>.glb` (`<id>` = `cat`, `dog`, `bunny`, `mouse`, or a new id added to `scripts/characters.gd`) |
| Board / HUD icon | `assets/characters/<id>_icon.png` (head portrait, transparent, ~384 px, then `python tools/sticker_icon.py <file>`) |
| Store art | `store/art/<id>_full.png` (full body, transparent, 1024 px) |

## Required skeleton (bone names are case-sensitive)
| Bone | Parent | What the rig does with it |
|---|---|---|
| `root` | — | (nothing; keep at the feet) |
| `hips` | root | idle sway |
| `spine` | hips | breathing (local Y scale), follows head yaw a little |
| `head` | spine | look-at yaw/pitch, tilt, nods, sleep droop |
| `ear_L`, `ear_R` | head | spring physics (lag, twitches, perk up, droop when sad) |
| `eye_L`, `eye_R` | head | look-at (eyes lead the head) |
| `lid_up_L/R`, `lid_lo_L/R` | head | blinks and expressions. **Rest pose = closed.** Lids are front-half shells around the eye centre; the rig rotates them by up to 180° about X to open. |
| `arm_L`, `arm_R` | spine | wave, celebrate |
| `tail_1` … `tail_4` | hips → chain | sine + noise swing with per-segment springs |

Missing optional bones (ears, arms, tail) are simply skipped. `head` and `lid_up_L` are required: `CharacterRig.is_compatible()` checks for them.

## Meshes and materials
| Mesh name | Purpose |
|---|---|
| `Body` | everything furry (body, ears, tail, lids, whiskers) in one skinned mesh, one draw call |
| `Eyes` | both eyeballs, material `Eye` with the painted iris texture |
| `Nose` | material `Gloss` |
| `Mouth_cat`, `Mouth_smile`, `Mouth_open`, `Mouth_sad` | swapped by mood (exactly one visible) |

Materials are matched **by name** and replaced with `assets/shaders/vinyl.gdshader`:
- `Fur`: albedo from vertex colours (`COLOR_0`), satin.
- `Gloss`: vertex colours, clearcoat glint.
- `Eye`: albedo texture, sharp glint.

## Moods and actions the rig understands
- **Moods** (`view.set_mood(...)`): `idle`, `happy`, `sad`, `surprised`, `sleep`, `effort`. `sleep` also starts by itself after 20 s without player input.
- **Actions** (`view.play(...)`): `hop`, `spin`, `giggle`, `surprised`, `wave`, `celebrate`, `sad`, `yawn`, `nod`, `tail_flick`, `ear_twitch`, `look_around`.
- **Personality:** `Characters.PROFILES` (tempo, bounce, blink range, double-blink chance, resting lids, tilt, sway, tail, idle-variant weights).

## Building with the included script
```bash
"C:/Program Files/Blender Foundation/Blender 5.3/blender.exe" -b -P blender/vinyl_characters.py -- cat
```
```bash
python tools/sticker_icon.py assets/characters/cat_icon.png
```
Add `--preview` to the Blender command to render front, ¾ and side views into `build/preview/` without exporting.
Visual QA in Godot (idle, look, happy, surprised, wave at phone resolution, saved to `build/preview/`):
```bash
D:/Tools/Godot/Godot_v4.7.2-stable_win64_console.exe --path . --resolution 1080x1920 res://tests/stage_poses.tscn
```

## Status
| Friend | Model |
|---|---|
| Mochi (cat) | ✅ vinyl pipeline, rigged (M1) |
| Biscuit (dog) | ✅ vinyl pipeline, rigged (M4): floppy ears, snout, eye patch |
| Clover (bunny) | ✅ vinyl pipeline, rigged (M4): long ears, chubby cheeks, pom-pom tail (`tail_1` only) |
| Pip (mouse) | ✅ vinyl pipeline, rigged (M4): round ears, long pink tail |

Build any friend by id: `-- dog`, `-- bunny` or `-- mouse` (specs live in `FRIENDS` in `blender/vinyl_characters.py`).
Personalities (reaction weights, voice pitch, favourite thing) live in `scripts/characters.gd`.
