class_name Tokens
extends RefCounted
## Design tokens: the single source of truth for spacing, radius, elevation, type,
## motion and colour. UI code reads from here instead of hard-coding values.
## See design/ART_BIBLE.md for the reasoning behind each number.

# ---------------------------------------------------------------- spacing (4/8 grid)
const S1 := 4
const S2 := 8
const S3 := 12
const S4 := 16
const S5 := 24
const S6 := 32
const S7 := 48
const S8 := 64
const SCREEN_MARGIN := 28          # left/right margin on the 720-wide canvas
const TOUCH_MIN := 96              # 48 dp on a 720-wide canvas

# ---------------------------------------------------------------- radius
const R_SM := 12
const R_MD := 20
const R_LG := 28
const R_XL := 40
const R_PILL := 999

# ---------------------------------------------------------------- type scale (1.25, base 26)
const T_CAPTION := 21
const T_BODY := 26
const T_LABEL := 32
const T_TITLE := 40
const T_HEADLINE := 51
const T_DISPLAY := 64
const T_HERO := 80

# ---------------------------------------------------------------- motion
const D_INSTANT := 0.08
const D_FAST := 0.14
const D_BASE := 0.24
const D_SLOW := 0.4
const D_REWARD := 0.8
const SPRING_K := 420.0            # press/release spring stiffness
const SPRING_D := 22.0             # and damping
const PRESS_SCALE := 0.94

## Elevation levels: [y offset, blur size, opacity]. Shadows are warm brown, never grey.
const ELEVATION := [[0, 0, 0.0], [4, 10, 0.12], [8, 22, 0.16], [14, 36, 0.22]]

# ---------------------------------------------------------------- region palette (OKLCH L≈0.80)
const REGION_COLORS := ["#F7A68C", "#EEC56A", "#B6CF73", "#7FD3A4", "#6CCBCB",
	"#86B7EC", "#A7A3EE", "#CE9BE3", "#F09AC0", "#D7B796"]
const REGION_PATTERNS := ["dots", "diag", "waves", "checks", "rings",
	"hstripes", "triangles", "crosses", "hearts", "diamonds"]


# ---------------------------------------------------------------- accessibility (set from Settings)
static var reduced_motion := false     # no slides, shakes, parallax, slow-mo or big bursts
static var colorblind := false
static var quality := 2                  # 0 low · 1 medium · 2 high; lowered automatically if frames drop
static var battery_saver := false        # forces low quality and 30 fps
static var text_scale := 1.0             # 1.15 with "Larger text" (applied as labels are created)


static func tier() -> int:
	return 0 if battery_saver else quality


## Particle counts scale with the quality tier.
static func particles(count: int) -> int:
	return maxi(1, roundi(count * [0.35, 0.7, 1.0][tier()]))         # stronger region patterns + thicker region outlines


# ---------------------------------------------------------------- tweens
## Every tween in the game starts here: no linear easing anywhere.
## Accepts a whole Tween or a single PropertyTweener/MethodTweener step.
static func pop(t: Variant) -> Variant:
	return t.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


static func bounce(t: Variant) -> Variant:
	return t.set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


static func move(t: Variant) -> Variant:
	return t.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)


static func settle(t: Variant) -> Variant:
	return t.set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)


# ---------------------------------------------------------------- elevation
## Plain easing curves (0..1 -> 0..1) for hand-drawn animation.
static func ease_out_back(t: float) -> float:
	var c := 1.70158
	t = clampf(t, 0.0, 1.0) - 1.0
	return 1.0 + (c + 1.0) * t * t * t + c * t * t


static func ease_out_bounce(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	if t < 1.0 / 2.75:
		return 7.5625 * t * t
	if t < 2.0 / 2.75:
		t -= 1.5 / 2.75
		return 7.5625 * t * t + 0.75
	if t < 2.5 / 2.75:
		t -= 2.25 / 2.75
		return 7.5625 * t * t + 0.9375
	t -= 2.625 / 2.75
	return 7.5625 * t * t + 0.984375


static func ease_out_expo(t: float) -> float:
	return 1.0 if t >= 1.0 else 1.0 - pow(2.0, -10.0 * clampf(t, 0.0, 1.0))


static func shadow(sb: StyleBoxFlat, level: int, dark := false) -> StyleBoxFlat:
	var e: Array = ELEVATION[clampi(level, 0, ELEVATION.size() - 1)]
	sb.shadow_offset = Vector2(0, e[0])
	sb.shadow_size = e[1]
	sb.shadow_color = Color(0, 0, 0, e[2] * 1.8) if dark else Color(0.36, 0.2, 0.1, e[2])
	return sb


static func box(color: Color, radius := R_LG, elevation := 1, pad := S5) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(radius)
	sb.corner_detail = 10
	sb.anti_aliasing_size = 1.2
	sb.set_content_margin_all(pad)
	return shadow(sb, elevation, Pal.dark())


# ---------------------------------------------------------------- fonts
static var _fonts := {}


## kind: "display" (Fredoka), "ui" (Nunito), "num" (Nunito, tabular figures).
static func font(kind := "ui", weight := 600) -> Font:
	var key := "%s_%d" % [kind, weight]
	if _fonts.has(key):
		return _fonts[key]
	var path := "res://assets/fonts/Fredoka.ttf" if kind == "display" else "res://assets/fonts/Nunito.ttf"
	var ts := TextServerManager.get_primary_interface()
	var fv := FontVariation.new()
	fv.base_font = load(path)
	fv.variation_opentype = {ts.name_to_tag("wght"): weight}
	if kind == "num":
		fv.opentype_features = {ts.name_to_tag("tnum"): 1}
	_fonts[key] = fv
	return fv


# ---------------------------------------------------------------- colour helpers
static func region_color(i: int) -> Color:
	return Color(REGION_COLORS[i % REGION_COLORS.size()])


## Darker "lip" colour for chunky buttons and tiles.
static func lip(c: Color) -> Color:
	return c.darkened(0.24)
