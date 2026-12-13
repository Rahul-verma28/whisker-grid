# Difficulty, levels and stars

## How a puzzle is rated
`scripts/game/puzzle_rater.gd` solves a puzzle the way a person would. It always uses the easiest
trick that makes progress, and it never guesses.

| Tier | Technique | What the player thinks |
|---|---|---|
| 0 | **Single** | "This row / column / colour has only one spot left." |
| 1 | **Line** | "Pink only fits in row 3, so nothing else goes in row 3." (and the reverse) |
| 2 | **Touch** | "A friend here would block every spot blue has left, so not here." |
| 3 | **Pair** | "Pink and green both only fit in rows 3 and 4, so those rows are theirs." |
| 4 | **Triple** | The same with three (or four) colours or lines. |
| 5 | **Stuck** | Logic alone can't finish. These puzzles are never used. |

`PuzzleGenerator.rating()` turns a result into one number: the hardest tier used, plus a fraction
for how much work it took (`score / (size × 6)`, capped at 0.95). Labels shown in game:
under 1.6 **Easy**, under 2.6 **Medium**, under 3.4 **Hard**, otherwise **Expert**.

## The campaign curve
`PuzzleGenerator.target_rating(level)`:
- Each board size has a gentle base line (`CURVE`), rising from the first to the last level of that size.
- **Saw-tooth:** inside a size band, every third level is a *spike* (+0.9), followed by two gentler
  *breathers*. The companion warns you on spike levels.
- The last level of every world (20, 40, 60, 80) is always a spike, and level 100 is the finale.
- Levels 1–5 use singles only.

`tools/build_levels.gd` builds up to 40 candidates per level, keeps only puzzles with exactly
one solution that logic alone can finish, and stores the one closest to the target in
`assets/levels.json` (with `rating`, `tier`, `label`, `spike`). Rebuild with:
```bash
D:/Tools/Godot/Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tools/build_levels.gd
```
`tests/difficulty_report.gd` prints the rating and techniques of every level.

## Daily puzzle
The same for everyone (seeded by the date). The size and mood follow the weekday
(Mon/Tue gentle 6×6, Wed/Thu medium 7×7, Fri tricky 7×7, Sat/Sun hard 8×8). A few candidates are
built, one per frame so the screen never freezes, and the one nearest the mood's target wins.

## Stars
- **3 stars:** no mistakes, no hints, and under the *par* time.
- **2 stars:** up to 2 mistakes or hints, or a perfect solve over par.
- **1 star:** anything else.

Par is generous (`PuzzleGenerator.PAR`: 1 min for 4×4 up to 9 min for 10×10) and grows a little
with the puzzle's rating. The results screen shows it next to your time.

## Hints
`HintCoach` first looks for a single or a colour squeezed into one line. Otherwise it asks the
rater for the next friend and explains the hardest trick that was needed (touch, pair or triple),
highlighting the rows, columns or colours involved.
