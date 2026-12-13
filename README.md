# Whisker Grid 🐱

A cosy logic puzzle for phones, made with **Godot 4** and **Blender**. Hide one friend in every row, column and colour, and never let two of them touch.

## Features
- **100 levels in 5 worlds** (Cosy Kitchen, Sunny Garden, Rooftops, Snowy Cabin, Starry Sky). Grids grow from 4×4 to 10×10:

  | Levels | Grid |
  |---|---|
  | 1–5 | 4×4 |
  | 6–12 | 5×5 |
  | 13–22 | 6×6 |
  | 23–36 | 7×7 |
  | 37–54 | 8×8 |
  | 55–76 | 9×9 |
  | 77–100 | 10×10 |

  Every level has exactly one solution and can be solved by logic alone (no guessing). Difficulty
  follows a saw-tooth: a harder "spike" level, then two gentler breathers, and every world ends on a
  little boss level. See `design/DIFFICULTY.md`.
- **Stars:** 3 for no mistakes, no hints and under the par time; 2 for up to 2 mistakes/hints (or a perfect solve over par); 1 otherwise.
- **Hints that teach:** your friend points at the cell, lights up the rows/columns/colours involved, and explains the trick (one spot left, colour in one line, touching, pairs, triples).
- **Interactive tutorial** on first launch.
- **Daily puzzle:** the same for everyone, sized by weekday (gentle 6×6 on Monday up to hard 8×8 at the weekend), with a streak calendar and a treasure chest every 7 days in a row.
- **Four 3D friends** built in Blender (Mochi the cat, Biscuit the dog, Clover the bunny, Pip the mouse), each with a rig, personality, voice and favourite thing. Unlock them by finishing worlds or with coins; a gift-box reveal plays when they join.
- **Juice:** pop-out friends, shimmering lines, combo pitch, slow-motion finish, stars and coins that fly, a layered soundtrack.
- **Settings:** music and effects volume, vibration, auto-mark ×, colour-blind patterns, reduced motion, larger text, battery saver, 4 themes, tutorial replay, privacy policy, reset progress.
- **Performance:** quality tiers (anti-aliasing, render scale, particles, animated backdrop) that step down automatically if the frame rate drops; hidden screens stop animating.
- **Original music and sound effects**, composed in code.

## Controls
- **Tap** a cell for an X.
- **Double-tap** a cell to place your friend.
- **Drag** across cells to paint X's.
- A wrong guess costs a heart (you have 3).
- **Hint** reveals a friend (3 per level).

## Project layout
```
scenes/main.tscn                  entry scene
scripts/main.gd                   app flow: home, levels, settings, game, popups, results
scripts/board.gd                  puzzle grid: drawing, touch, undo/redo, hints, juice
scripts/puzzle_generator.gd       generator, uniqueness solver, difficulty curve, par times
scripts/game/puzzle_rater.gd      human-logic solver that rates puzzles by technique
scripts/game/hint_coach.gd        picks and explains hints
scripts/game/tutorial.gd          interactive first-launch tutorial
scripts/game/worlds.gd            the 5 worlds and their rewards
scripts/ui/screens/               splash, level map, friends, unlock reveal, daily
scripts/ui/components/            CandyButton, Pill, Card, Badge, SoftProgress, Toast, BottomSheet
scripts/theme/tokens.gd           design tokens (colour, spacing, type, motion, quality, a11y)
scripts/character_view.gd         3D character stage (vinyl shader, rim light, contact shadow)
scripts/characters/character_rig.gd  procedural bone animation and personality
scripts/characters.gd             friends: names, prices, personalities, favourite things
scripts/palette.gd                colour themes
scripts/audio.gd                  autoload "Sfx": layered music, effects, vibration, volumes
scripts/ads.gd                    autoload "Ads": rewarded videos and capped break ads
assets/levels.json                the 100 pre-built, rated levels
assets/characters/                <id>.glb (rigged) + <id>_icon.png
blender/vinyl_characters.py       builds all four friends in Blender
tools/build_levels.gd             generates, rates and picks the 100 levels
tools/make_audio.py               composes the music and sound effects (numpy + ffmpeg)
tools/export_web.sh               web build, for testing on a phone
design/                           audit, art bible, characters, difficulty notes
docs/                             game website (GitHub Pages): home, privacy policy, terms, app-ads.txt
store/                            Play Store listing text and graphics
addons/admob/                     AdMob plugin (Poing Studios, MIT)
```

## Rebuilding assets
Run these from the project root:
Each friend (`cat`, `dog`, `bunny`, `mouse`), then its board sticker:
```bash
"C:/Program Files/Blender Foundation/Blender 5.3/blender.exe" -b -P blender/vinyl_characters.py -- dog
```
```bash
python tools/sticker_icon.py assets/characters/dog_icon.png
```
```bash
python tools/make_audio.py
```
```bash
D:/Tools/Godot/Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tools/build_levels.gd
```

## Testing
Headless test suite (about 95 checks: puzzles, ratings, app flow, rewards, daily, settings, hints):
```bash
D:/Tools/Godot/Godot_v4.7.2-stable_win64_console.exe --headless --path . res://tests/smoke_test.tscn
```
Screenshots of every screen, saved to `%APPDATA%\Godot\app_userdata\Whisker Grid\screens`. Add `-- night` at the end for the dark theme:
```bash
D:/Tools/Godot/Godot_v4.7.2-stable_win64_console.exe --path . res://tests/screenshots.tscn
```
Milestone screenshots at phone resolution, saved to `build/preview/` (modes: `friends`, `shop`, `reveal`, `daily`, `settings`, `colorblind`, `bigtext`, `teach`, `par`):
```bash
D:/Tools/Godot/Godot_v4.7.2-stable_win64_console.exe --path . --resolution 1080x1920 res://tests/m4_qa.tscn -- daily
```
Difficulty report for all 100 levels:
```bash
D:/Tools/Godot/Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/difficulty_report.gd
```

## Playing on your phone over USB
Connect the phone with USB debugging on, then run these three commands:
```bash
bash tools/export_web.sh
```
```bash
cd build/web && python -m http.server 8000
```
```bash
~/AppData/Local/Android/Sdk/platform-tools/adb.exe reverse tcp:8000 tcp:8000
```
Then open `http://localhost:8000` in the phone's browser.

## Website
https://rahul-verma28.github.io/whisker-grid/ is served from `docs/`. See `docs/README.md`.

## Releasing on Google Play
This still needs an Android export: Godot's Android export template, a release keystore, and an `.aab` file. It also needs a Play Console account, a store listing, a privacy policy, and a 14-day closed test with 12 testers.
