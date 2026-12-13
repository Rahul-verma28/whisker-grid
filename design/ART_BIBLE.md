# Whisker Grid: art bible

**One line:** premium designer vinyl toys on a warm paper table, lit like a product shot.

## 1. Style
- **Soft-physical vinyl**, never toon-outlined. Satin surfaces, airbrushed paint details (stripes, blush, inner ears, muzzle) as soft-edged *paint*, not stuck-on blobs.
- 3D characters, 2D UI. The UI is tactile and chunky (candy buttons with a lip), but flat-shaded so the characters stay the stars.
- Reference feelings (inspiration only): Animal Crossing's character appeal, Royal Match / Two Dots' tactile UI, Monument Valley's calm.

## 2. Characters
| Rule | Value |
|---|---|
| Head : body height | about **1 : 1.1** (head ~1.0 u tall, body ~0.9 u) |
| Head shape | wider than tall (≈ 1.24 × 1.0), chubby cheek fluff blends into the jaw |
| Eyes | set **low and wide** (at or below head centre), big glossy, painted iris gradient, 2 catchlights |
| Forms | **Primary:** one fused bean (head + body + legs, no seams). **Secondary:** ears, tail, paws. **Tertiary:** eyes, nose, mouth, whiskers, paint. |
| Silhouette test | must read at **64 px** as "cat / dog / bunny / mouse" from ears + tail alone |
| Rig (bone names) | `root, hips, spine, head, ear_L/R, eye_L/R, lid_up_L/R, lid_lo_L/R, arm_L/R, tail_1..4` |
| Expressions | lids (smug, blink, happy `^ ^`, surprised) + mouth swaps (`Mouth_cat, Mouth_smile, Mouth_open, Mouth_sad`) |

**Personalities** (animation profiles):

| Friend | Personality | Tempo | Bounce | Blinks | Idle lids | Signature |
|---|---|---|---|---|---|---|
| Mochi (cat) | smug, lazy | slow 0.8× | low | rare (4–7 s) | half-lidded | slow tail flick, yawns |
| Biscuit (dog) | hyper, bouncy | fast 1.4× | high | normal | wide open | tail wag, hops in place |
| Clover (bunny) | shy | 1.0× | medium | frequent, double blinks | slightly lowered | ear flops, looks away |
| Pip (mouse) | curious | quick 1.2× | small | normal | wide open | head tilts, follows the finger |

## 3. Colour
**Base:** warm cream table `#FFF4E6`, cards `#FFFAF3`, ink `#3E2C27`, soft ink `#8C7B72`.
**Brand:** orange `#F2882C` (primary), lip `#C9661A`.

**Region palette:** 10 colours at equal perceived lightness (OKLCH L ≈ 0.80, C ≈ 0.11, hue steps ≈ 36°). Each region also has a **pattern**, so colour is never the only cue:

| # | Colour | Hex | Pattern |
|---|---|---|---|
| 1 | Peach | `#F7A68C` | dots |
| 2 | Butter | `#EEC56A` | diagonal stripes |
| 3 | Pistachio | `#B6CF73` | waves |
| 4 | Mint | `#7FD3A4` | checks |
| 5 | Lagoon | `#6CCBCB` | rings |
| 6 | Sky | `#86B7EC` | horizontal stripes |
| 7 | Periwinkle | `#A7A3EE` | triangles |
| 8 | Lilac | `#CE9BE3` | crosses |
| 9 | Rose | `#F09AC0` | hearts |
| 10 | Sand | `#D7B796` | diamonds |

**Character paint (Mochi):** fur `#F3A24C`, tabby stripes `#D8742A`, cream `#FFF1DE`, inner ear / blush `#F6A2A6`, nose `#EE7E8C`, eyes iris amber `#F0B43C` → green `#7CB84E`.

## 4. Lighting (every 3D view)
| Light | Colour | Direction | Energy |
|---|---|---|---|
| Key | warm `#FFF1DE` | 40° above, from front-left | 1.0 |
| Fill | warm `#FFD9B8` | low, front-right | 0.35 |
| Rim | cool `#B8D4FF` | behind, upper right | 0.9 (shader fresnel adds the soft edge) |
| Ambient | warm cream | — | 0.35 |

- Shadows are never black: the vinyl shader tints the terminator warm (fake subsurface).
- Every character stands on a **soft contact shadow** that shrinks and fades as it jumps.
- Tonemap **AgX** (fallback Filmic), sRGB output.

## 5. Typography
- **Display:** Fredoka SemiBold/Bold. Titles, buttons, big numbers.
- **UI:** Nunito Medium/Bold. Body text, labels, settings. **Tabular numerals** (`tnum`) for timers, scores, coins.
- **Type scale** (ratio 1.25, base 26 px on a 720-wide canvas):
  `caption 21 · body 26 · label 32 · title 40 · headline 51 · display 64 · hero 80`

## 6. Design tokens (source of truth: `scripts/theme/tokens.gd`)
| Group | Tokens |
|---|---|
| Spacing (4/8 grid) | `s1 4 · s2 8 · s3 12 · s4 16 · s5 24 · s6 32 · s7 48 · s8 64` |
| Radius | `sm 12 · md 20 · lg 28 · xl 40 · pill 999` |
| Elevation | `e0` none · `e1` 0/4/10 @12% · `e2` 0/8/22 @16% · `e3` 0/14/36 @22% (warm brown shadow, never grey) |
| Touch target | minimum 96 px on the 720 canvas (= 48 dp) |
| Motion duration | `instant 0.08 · fast 0.14 · base 0.24 · slow 0.4 · reward 0.8` |
| Easing | `out_back` (pops), `out_elastic` (rewards), `in_out_cubic` (moves), `out_expo` (count-ups), springs (k 420, d 22) for press/release. **No linear tweens.** |

## 7. Motion rules
1. Anticipation → action → overshoot → settle on every big move.
2. Squash and stretch preserve volume: `scale.y = s`, `scale.x = scale.z = 1/√s`.
3. Secondary parts (ears, tail, cheeks) lag behind on springs.
4. Every interaction answers on 3 channels: visual + motion + sound (+ haptic on phones).
5. Reduced-motion mode swaps bounces for fades.
