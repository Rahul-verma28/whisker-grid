# Whisker Grid: build audit (before the premium rebuild)

The top 15 problems, ranked by how much they hurt how the game looks and feels.

| # | Area | Problem | Why it matters | Fixed in |
|---|---|---|---|---|
| 1 | Art | **Characters are glued-together spheres.** Each friend is 25–40 separate primitives with visible intersections at the neck, cheeks and legs, and stripes are blobs stuck on the surface. | The friends are the soul of the game, and they read as "toddler app" at first glance. | **M1** (Mochi), M4 (others) |
| 2 | Art | **No skeleton and no expressions.** Animation moves whole objects on pivots; the face can't smile, frown or show surprise. | Characters can't react to the player, so they feel dead. | **M1** |
| 3 | Feel | **Two baked clips (idle, happy) loop forever.** No random blinks, no secondary motion, no look-at, no personality. | Idle loops look mechanical after about 5 seconds. | **M1** |
| 4 | Feel | **Board friends are flat stickers** that scale in once. No pop-out, dust, shockwave or line-complete wave. | The core action (placing a friend) has the weakest payoff. | M2 |
| 5 | UX | **Regions are colour-only.** Ten pastel colours, two of them close in hue, no patterns, no region outlines (only tile gaps). | Hard for colour-blind players; large boards read poorly. | M2 |
| 6 | UX | **Rule cards permanently take 75 px** of the game screen, and there's no tutorial. | Clutters the HUD, and new players learn by reading text instead of doing. | M2, M3 |
| 7 | Code | **`main.gd` is a 1,830-line monolith** building every screen, with ~100 hard-coded colours and sizes. | Every visual change is risky; there's no consistency. | **M1** (tokens + components), M3 (screens split) |
| 8 | Art | **No design system.** Spacing, radii, shadows, durations and easings are ad hoc; one font weight trick for everything. | Screens drift apart visually; it doesn't feel crafted. | **M1** |
| 9 | Art | **3D lighting is three flat lights and a linear tonemap.** No contact shadow, no cool rim, black-ish inverted-hull outlines. | Characters look pasted on, not standing in a lit space. | **M1** |
| 10 | Feel | **Thin feedback.** Few channels per action; no combo pitch, line shimmer, slow-mo finish or reward fly-to-counter. | The game works but doesn't feel *good*. | M2 |
| 11 | UX | **The level map is a 5-column list of tiles.** No worlds, no path, no companion. | No sense of journey; 100 levels feel like a spreadsheet. | M3 |
| 12 | Feel | **Hints only reveal a cell.** They don't explain the deduction. | Players don't get better; hints feel like cheating. | M2 |
| 13 | Audio | **One music loop, no layers, no character voices**; SFX aren't pitch-varied by combo. | Audio doesn't support the action or the characters. | **M1** (voices), M2 (stems, combo) |
| 14 | Meta | **Daily challenge has no calendar, streak or reward**; the friends screen is a plain 2×2 grid; no unlock reveal. | Little reason to come back tomorrow. | M4 |
| 15 | A11y | **No colour-blind mode, reduced motion, text scaling or auto-✕ assist**; stars ignore time. | Excludes players and makes the difficulty feel flat. | **M4** (colour-blind, reduced motion), **M5** (larger text, par-time stars, contrast, screen-reader labels) |

## Stack decision
The brief suggests React + three.js. The game is a **Godot 4.7** project that already ships to Android (signed AAB, AdMob, Play listing). Rewriting the engine would throw away the working, store-ready build for no gain in quality. Every principle in the brief maps onto Godot:

| Brief (web) | Godot equivalent used here |
|---|---|
| glTF + `useAnimations` | glTF/GLB import with `Skeleton3D`; procedural bone animation in `CharacterRig` |
| `MeshPhysicalMaterial` sheen/clearcoat | custom `vinyl.gdshader` (wrap lighting, warm terminator, cool fresnel rim, satin spec) |
| `<ContactShadows>` | soft radial shadow decal that reacts to jump height |
| CSS variables / theme object | `Tokens` (colour, space, radius, elevation, type scale, motion) |
| framer-motion springs | `Spring` helper (stiffness/damping) + Godot tweens with back/elastic easing only |
| zustand | autoload singletons (`Sfx`, `Ads`) and, from M3, a `GameState` store |
| One `<Canvas>` | one 3D stage per visible screen, input disabled, rendering only while visible |
