extends Control
## Whisker Grid app shell. Builds every screen in code:
##   home · levels map · friends shop · settings · game, plus popup and level-complete celebration.

const SAVE_PATH := "user://save.cfg"
const MAX_LIVES := 3
const HINT_COST := 60
const PRAISE := ["Nice!", "Great!", "Awesome!", "Clever!", "Brilliant!", "Super!", "Sharp eyes!"]
const BAND_NAMES := ["Easy", "Warm-up", "Medium", "Tricky", "Hard", "Expert", "Master"]

## Screen to reopen after the scene reloads (used when switching themes).
static var reopen := ""

signal booted

# ---- theme colours (filled from Pal in _ready)
var BG: Color
var CARD: Color
var INK: Color
var SOFT: Color
var ACCENT: Color
var ACCENT_INK: Color       # accent for text: meets WCAG AA contrast on the background
var BLUE: Color
var PINK: Color
var GREEN: Color
var RED: Color
var NEUTRAL: Color
var GOLD: Color

# ---- saved state
var level := 1                 # highest unlocked campaign level (101 = all done)
var points := 0
var stars := {}                # "12" -> 0..3
var daily_done := ""
var daily_history: Array = []      # dates ("2026-12-11") of solved daily puzzles
var daily_times := {}              # date -> seconds
var best_streak := 0
var owned: Array = ["cat"]
var selected := "cat"
var theme_id := "cream"
var hints := 3                 # hint stock (saved); refilled by videos, coins or the daily gift
var gift_date := ""
var tutorial_done := false
var best_times := {}           # "12" -> seconds
var is_booted := false
var tutorial: Tutorial

# ---- round state
var playing := 1
var daily := false
var lives := MAX_LIVES
var hints_used := 0
var mistakes := 0
var earned := 0
var elapsed := 0.0
var cur_rating := 1.0          # PuzzleGenerator.rating() of the puzzle being played
var cur_par := 0.0             # seconds; under it (with no mistakes/hints) = 3 stars
var cur_label := ""            # "Easy", "Medium", "Hard", "Expert"
var cur_spike := false
var over_par := false
var daily_cache := {}          # date -> puzzle (built once per day)
var ad_privacy_btn: Button = null   # "Ad privacy choices" (EU/UK consent can be changed later)
var _round := 0                # bumps every time a puzzle starts; stale coroutines check it
var last_find_time := 0.0
var running := false
var hinting := false
var revived := false
var level_reward := 0
var doubled := false
var shown_points := 0.0
var head_pop := {}
var bg_time := 0.0

var font_body: Font
var font_bold: Font
var generator := PuzzleGenerator.new()
var current: Control
var home: Control
var levels_screen: Control
var shop: FriendsScreen
var daily_screen: DailyScreen
var settings: Control
var game: Control
var fx: Control
var backdrop: Control
var board: Board
var point_labels: Array = []
var star_labels: Array = []

var stage: Control
var stage_view: CharacterView
var stage_name: Label
var play_title: Label
var play_sub: Label
var daily_btn: Button
var daily_sub: Label
var shop_sub: Label
var levels_sub: Label
var home_greet: Label
var daily_badge: Badge
var friends_badge: Badge
var levels_icon: Control
var _parallax := Vector2.ZERO
var level_map: LevelMap

var level_title: Label
var level_value: Label
var time_label: Label
var hearts: Control
var heads: Control
var rule_labels := {}
var rule_icons := {}
var hud_rule_labels := {}
var hud_rule_icons := {}
var hint_button: Button
var undo_btn: Button
var redo_btn: Button
var erase_btn: Button
var companion: CharacterView
var hint_banner: PanelContainer
var hint_banner_label: Label
var _bubble_id := 0
var coin_pill: Control
var rules_sheet: BottomSheet
var streak := 0
var auto_mark := false
var rules_seen := false

var popup: Control
var popup_panel: Control
var popup_icon: TextureRect
var popup_title: Label
var popup_text: Label
var popup_primary: Button
var popup_secondary: Button
var popup_actions: Array = [Callable(), Callable()]

var win: Control
var win_panel: Control
var win_rays: Control
var win_view: CharacterView
var win_title: Label
var win_sub: Label
var win_stars: Control
var win_stats: Label
var win_unlock: Label
var win_bar: Control
var win_primary: Button
var win_replay: Button
var win_levels: Button
var win_star_count := 0
var win_star_anim := [0.0, 0.0, 0.0]
var win_unlock_frac := 0.0
var win_next: Callable
var win_double: Button
var win_chip_time: Label
var win_chip_miss: Label
var win_chip_best: Label
var win_record: Control
var win_is_record := false
var win_reward := ""


func _ready() -> void:
	get_tree().node_added.connect(_on_node_added)
	_load()
	_apply_quality()
	Pal.use(theme_id)
	for k in ["bg", "card", "ink", "soft", "accent", "accent_ink", "blue", "pink", "green", "red", "neutral", "gold"]:
		set(k.to_upper(), Pal.c(k))
	RenderingServer.set_default_clear_color(BG)
	_make_fonts()
	theme = _make_theme()
	var bg := ColorRect.new()
	bg.color = BG
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	backdrop = Control.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.draw.connect(_draw_backdrop)
	add_child(backdrop)
	var splash: Splash = null
	if reopen == "":       # first boot shows the splash while the 3D friends load
		splash = Splash.new(selected)
		add_child(splash)
		splash.start(["res://assets/characters/%s.glb" % selected])   # other friends load on demand
		await splash.loaded
	var builders := [_build_home, _build_levels, _build_shop, _build_daily, _build_settings, _build_game, _build_popup, _build_win]
	for i in builders.size():
		builders[i].call()
		if splash:
			splash.set_progress(0.9 + 0.1 * (i + 1) / builders.size())
			await get_tree().process_frame
	fx = Control.new()
	fx.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(fx)
	_apply_character()
	Sfx.set_music(Sfx.music_on)
	Ads.notice.connect(func(t: String): _float_text(t, get_viewport_rect().size * Vector2(0.5, 0.45), RED, 38))
	if gift_date != _today():   # small daily gift brings players back
		gift_date = _today()
		hints = mini(hints + 1, 9)
		_save()
		get_tree().create_timer(1.2).timeout.connect(_daily_gift_toast)
	match reopen:
		"settings": _go(settings, false)
		_: _go(home, false)
	reopen = ""
	if splash:
		move_child(splash, -1)
		splash.finish()
	is_booted = true
	_reset_frame_watch(4.0)     # let the first screen settle before judging the device
	booted.emit()


## First launch: Mochi teaches the rules on a guided 4×4 puzzle (playing == 0).
func _start_tutorial() -> void:
	rules_seen = true
	daily = false
	playing = 0
	tutorial = Tutorial.new(self)
	add_child(tutorial)
	tutorial.finished.connect(_on_tutorial_finished)
	tutorial.start()


func _on_tutorial_finished(skipped: bool) -> void:
	tutorial_done = true
	_save()
	if skipped:
		running = false
		if current == game:
			_go_home()


func _daily_gift_toast() -> void:
	Toast.show_on(fx, "Daily gift: +1 free hint!", GREEN)
	Sfx.play("unlock", 1.2, -6.0)


func _process(delta: float) -> void:
	bg_time += 0.0 if Tokens.reduced_motion or Tokens.tier() == 0 else delta
	if not is_booted:
		return
	_watch_frame_rate(delta)
	# parallax: device tilt on phones, the pointer on desktop
	var want := Vector2.ZERO
	var acc := Input.get_accelerometer()
	if acc.length() > 0.1:
		want = Vector2(clampf(acc.x / 9.8, -1.0, 1.0), clampf(-acc.y / 9.8 - 0.5, -1.0, 1.0)) * -18.0
	elif not OS.has_feature("mobile"):
		var vp := get_viewport_rect().size
		want = (get_viewport().get_mouse_position() - vp / 2.0) / vp * -24.0
	if Tokens.reduced_motion:
		want = Vector2.ZERO
	_parallax = _parallax.lerp(want, 1.0 - exp(-delta * 3.0))
	if current != game and Tokens.tier() > 0:
		backdrop.queue_redraw()
	if current == home:
		_update_daily()
	if running:
		elapsed += delta
		time_label.text = _fmt_time(elapsed) + _time_suffix()
	if not head_pop.is_empty():
		for k in head_pop.keys():
			head_pop[k] -= delta
			if head_pop[k] <= 0.0:
				head_pop.erase(k)
		heads.queue_redraw()
	if win.visible:
		win_rays.queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and is_booted:   # Android back button
		if popup.visible and current != game:
			popup.visible = false
		elif current == game or current == home:
			if current == home:
				get_tree().quit()
			else:
				_go_home()
		else:
			_go_home()


# ================================================================ look & feel

func _make_fonts() -> void:
	font_body = Tokens.font("ui", 650)          # Nunito: clean UI text
	font_bold = Tokens.font("display", 640)     # Fredoka: titles, buttons, big numbers


func _box(color: Color, radius := 28, shadow := true) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(radius)
	sb.corner_detail = 8
	sb.content_margin_left = 24
	sb.content_margin_right = 24
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	if shadow:
		sb.shadow_color = Color(0, 0, 0, 0.28) if Pal.dark() else Color(0.35, 0.2, 0.1, 0.14)
		sb.shadow_size = 8
		sb.shadow_offset = Vector2(0, 5)
	return sb


func _button_box(color: Color, radius: int) -> StyleBoxFlat:
	# chunky "candy" button: lighter face with a darker bottom lip
	var sb := _box(color, radius)
	sb.border_width_bottom = 7
	sb.border_color = color.darkened(0.22)
	return sb


func _make_theme() -> Theme:
	var t := Theme.new()
	t.default_font = font_body
	t.default_font_size = 34
	t.set_color("font_color", "Label", INK)
	t.set_font("font", "Button", font_bold)
	_theme_button(t, ACCENT)
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		t.set_color(c, "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color(1, 1, 1, 0.85))
	return t


func _theme_button(t: Theme, color: Color) -> void:
	t.set_stylebox("normal", "Button", _button_box(color, 30))
	t.set_stylebox("hover", "Button", _button_box(color.lightened(0.06), 30))
	var pressed := _button_box(color.darkened(0.06), 30)
	pressed.border_width_bottom = 2
	pressed.content_margin_top = 19
	t.set_stylebox("pressed", "Button", pressed)
	t.set_stylebox("disabled", "Button", _button_box(NEUTRAL.lerp(BG, 0.3), 30))


func _style_button(b: Button, color: Color, radius := 30) -> void:
	if b is CandyButton:
		(b as CandyButton).radius = radius
		(b as CandyButton).color = color
		return
	b.add_theme_stylebox_override("normal", _button_box(color, radius))
	b.add_theme_stylebox_override("hover", _button_box(color.lightened(0.06), radius))
	var pressed := _button_box(color.darkened(0.06), radius)
	pressed.border_width_bottom = 2
	pressed.content_margin_top = 19
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("disabled", _button_box(NEUTRAL.lerp(BG, 0.3), radius))


func _label(text: String, font_size := 34, color := INK, bold := false) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	if bold:
		l.add_theme_font_override("font", font_bold)
	return l


## Every button squishes when pressed, springs back, and clicks.
func _juice(b: Control, sound := true) -> void:
	b.resized.connect(func(): b.pivot_offset = b.size / 2.0)
	if b is BaseButton:
		(b as BaseButton).button_down.connect(func():
			if sound:
				Sfx.play("click", randf_range(0.95, 1.05), -3.0)
			create_tween().tween_property(b, "scale", Vector2(0.94, 0.94), 0.07))
		(b as BaseButton).button_up.connect(func():
			create_tween().tween_property(b, "scale", Vector2.ONE, 0.3) \
				.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT))


func _button(text: String, cb: Callable, color := Color(), height := 96) -> Button:
	var b := CandyButton.new(text, ACCENT if color == Color() else color, height)
	b.custom_minimum_size.x = 0
	b.add_theme_font_size_override("font_size", 34)
	b.pressed.connect(cb)
	return b


## Big button with a title and a smaller second line. Returns [button, title, subtitle].
func _big_button(title: String, sub: String, cb: Callable, color: Color, height := 128, title_size := 44) -> Array:
	var b := _button("", cb, color, height)
	_style_button(b, color, 36)
	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.offset_bottom = -6
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", -2)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var t := _label(title, title_size, Color.WHITE, true)
	_outline(t, color, 8)
	v.add_child(t)
	var s := _label(sub, 22, Color.WHITE)
	_outline(s, color, 6)
	v.add_child(s)
	b.add_child(v)
	b.accessibility_name = title
	return [b, t, s]


## White text on a candy colour gets a thin outline in a much darker shade of that colour,
## which keeps it readable (WCAG counts a thin outline as the letter's edge).
func _outline(l: Label, on: Color, px: int) -> void:
	l.add_theme_color_override("font_outline_color", on.darkened(0.55))
	l.add_theme_constant_override("outline_size", px)


## Round icon button: "back", "gear" or a single character.
func _icon_button(kind: String, cb: Callable, color := Color()) -> Button:
	var col := NEUTRAL if color == Color() else color
	var b := _button("", cb, col, 84)
	b.accessibility_name = {"back": "Back", "gear": "Settings", "?": "How to play"}.get(kind, kind)
	b.custom_minimum_size = Vector2(84, 84)
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_style_button(b, col, 42)
	b.draw.connect(_draw_icon_button.bind(b, kind, col))
	return b


func _draw_icon_button(b: Button, kind: String, col: Color) -> void:
	var c := b.size / 2.0 - Vector2(0, 3)
	match kind:
		"back":
			b.draw_polyline(PackedVector2Array([c + Vector2(8, -15), c + Vector2(-8, 0), c + Vector2(8, 15)]), Color.WHITE, 7.0, true)
		"gear":
			for k in 8:
				var a := TAU * k / 8.0
				b.draw_circle(c + Vector2(cos(a), sin(a)) * 17.0, 6.5, Color.WHITE)
			b.draw_circle(c, 17.0, Color.WHITE)
			b.draw_circle(c, 7.0, col)
		_:
			var w := font_bold.get_string_size(kind, HORIZONTAL_ALIGNMENT_LEFT, -1, 40).x
			b.draw_string(font_bold, c + Vector2(-w / 2.0, 14), kind, HORIZONTAL_ALIGNMENT_LEFT, -1, 40, Color.WHITE)


## Button showing a drawn icon (optionally with a short label and a corner badge).
func _glyph_button(kind: String, cb: Callable, color: Color, height := 96, label := "") -> Button:
	var b := _button("", cb, color, height)
	b.accessibility_name = label if label != "" else {"undo": "Undo", "redo": "Redo", "erase": "Clear all X marks",
		"bulb": "Hint", "replay": "Play this level again", "video": "Watch a video", "grid": "Level map"}.get(kind, kind)
	b.set_meta("glyph", kind)
	b.set_meta("label", label)
	b.set_meta("badge", "")
	b.draw.connect(_draw_glyph_button.bind(b))
	return b


func _draw_glyph_button(b: Button) -> void:
	var ctr := b.size / 2.0 - Vector2(0, 3)
	var s := minf(b.size.y * 0.5, 50.0)
	var label: String = b.get_meta("label")
	var col := Color(1, 1, 1, 0.55) if b.disabled else Color.WHITE
	if label == "":
		_draw_glyph(b, b.get_meta("glyph"), ctr, s, col)
	else:
		var fs := 30
		var tw := font_bold.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var x0 := ctr.x - (s + 12 + tw) / 2.0
		_draw_glyph(b, b.get_meta("glyph"), Vector2(x0 + s / 2.0, ctr.y), s, col)
		b.draw_string_outline(font_bold, Vector2(x0 + s + 12, ctr.y + 11), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 7, (b as CandyButton).color.darkened(0.55) if b is CandyButton else Color(0, 0, 0, 0.4))
		b.draw_string(font_bold, Vector2(x0 + s + 12, ctr.y + 11), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
	var badge: String = b.get_meta("badge")
	if badge != "":
		var bc := Vector2(b.size.x - 30, 18)
		b.draw_circle(bc, 21, RED if badge == "ad" else GOLD)
		b.draw_arc(bc, 21, 0, TAU, 24, Color.WHITE, 3.0, true)
		if badge == "ad":
			_draw_glyph(b, "play", bc, 22, Color.WHITE)
		else:
			var w := font_bold.get_string_size(badge, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
			b.draw_string_outline(font_bold, bc + Vector2(-w / 2.0, 9), badge, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, 6, GOLD.darkened(0.55))
			b.draw_string(font_bold, bc + Vector2(-w / 2.0, 9), badge, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color.WHITE)


func _arrow_head(c: CanvasItem, tip: Vector2, dir: Vector2, s: float, col: Color) -> void:
	var d := dir.normalized()
	var n := Vector2(-d.y, d.x)
	c.draw_colored_polygon(PackedVector2Array([tip, tip - d * s + n * s * 0.75, tip - d * s - n * s * 0.75]), col)


## Small icon set drawn in code, so it stays crisp at any size and follows the theme.
func _draw_glyph(c: CanvasItem, kind: String, ctr: Vector2, s: float, col: Color) -> void:
	var w := maxf(3.0, s * 0.14)
	match kind:
		"undo":
			var r := s * 0.34
			var o := ctr + Vector2(0.06 * s, 0.05 * s)
			c.draw_arc(o, r, PI * 1.05, PI * 2.3, 24, col, w, true)
			var a := PI * 1.05
			var p := o + Vector2(cos(a), sin(a)) * r
			_arrow_head(c, p + Vector2(0, s * 0.16), Vector2(-0.25, 1), s * 0.22, col)
		"redo":
			c.draw_set_transform(Vector2(ctr.x * 2.0, 0.0), 0.0, Vector2(-1, 1))
			_draw_glyph(c, "undo", ctr, s, col)
			c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		"replay":
			var r := s * 0.34
			c.draw_arc(ctr, r, PI * 0.35, PI * 1.85, 24, col, w, true)
			var a := PI * 1.85
			var tan := Vector2(-sin(a), cos(a))
			var p := ctr + Vector2(cos(a), sin(a)) * r
			_arrow_head(c, p + tan * s * 0.16, tan, s * 0.22, col)
		"erase":
			c.draw_set_transform(ctr - Vector2(0, s * 0.06), -0.65, Vector2.ONE)
			var sb := StyleBoxFlat.new()
			sb.set_corner_radius_all(int(s * 0.08))
			sb.bg_color = col
			c.draw_style_box(sb, Rect2(-s * 0.38, -s * 0.18, s * 0.76, s * 0.36))
			sb.bg_color = Color(col, 0.45)
			c.draw_style_box(sb, Rect2(-s * 0.38, -s * 0.18, s * 0.3, s * 0.36))
			c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			c.draw_line(ctr + Vector2(-s * 0.4, s * 0.4), ctr + Vector2(s * 0.4, s * 0.4), col, w * 0.7, true)
		"bulb":
			var b := ctr - Vector2(0, s * 0.1)
			c.draw_circle(b, s * 0.27, col)
			c.draw_rect(Rect2(ctr.x - s * 0.13, ctr.y + s * 0.1, s * 0.26, s * 0.2), col)
			c.draw_line(ctr + Vector2(-s * 0.1, s * 0.37), ctr + Vector2(s * 0.1, s * 0.37), col, w * 0.7, true)
			for k in 5:
				var a := PI + PI * k / 4.0
				var d := Vector2(cos(a), sin(a))
				c.draw_line(b + d * s * 0.36, b + d * s * 0.48, col, w * 0.6, true)
		"grid":
			var q := s * 0.2
			for r in 3:
				for k in 3:
					c.draw_rect(Rect2(ctr + Vector2((k - 1.5) * q * 1.3 + q * 0.15, (r - 1.5) * q * 1.3 + q * 0.15), Vector2(q, q)), col)
		"play":
			c.draw_colored_polygon(PackedVector2Array([ctr + Vector2(-s * 0.22, -s * 0.28), ctr + Vector2(s * 0.3, 0), ctr + Vector2(-s * 0.22, s * 0.28)]), col)
		"video":
			var sb := StyleBoxFlat.new()
			sb.set_corner_radius_all(int(s * 0.14))
			sb.draw_center = false
			sb.set_border_width_all(int(w * 0.8))
			sb.border_color = col
			c.draw_style_box(sb, Rect2(ctr - Vector2(s * 0.42, s * 0.3), Vector2(s * 0.84, s * 0.6)))
			_draw_glyph(c, "play", ctr + Vector2(s * 0.03, 0), s * 0.62, col)
		"coin":
			_draw_coin(c, ctr, s * 0.42)


func _draw_coin(c: CanvasItem, ctr: Vector2, r: float) -> void:
	c.draw_circle(ctr + Vector2(0, r * 0.12), r, GOLD.darkened(0.25))
	c.draw_circle(ctr, r, GOLD)
	c.draw_circle(ctr, r * 0.72, GOLD.lightened(0.18))
	_draw_star(c, ctr, r * 0.48, GOLD.darkened(0.12))


func _drawn(min_size: Vector2, painter: Callable) -> Control:
	var c := Control.new()
	c.custom_minimum_size = min_size
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.draw.connect(painter.bind(c))
	return c


func _pill(icon: String, value: String, into: Array) -> Control:
	var p := PanelContainer.new()
	var sb := _box(CARD, 40)
	sb.content_margin_left = 14
	sb.content_margin_right = 22
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	p.add_theme_stylebox_override("panel", sb)
	p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	if icon == "coin":
		h.add_child(_drawn(Vector2(40, 44), func(c: Control): _draw_coin(c, c.size / 2.0, 17.0)))
	else:
		h.add_child(_drawn(Vector2(40, 44), func(c: Control): _draw_star(c, c.size / 2.0, 18.0, GOLD)))
	var l := _label(value, 30, INK, true)
	l.add_theme_font_override("font", Tokens.font("num", 800))
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	h.add_child(l)
	p.add_child(h)
	into.append(l)
	return p


func _card(sep := 14) -> Array:
	var p := PanelContainer.new()
	var sb := _box(CARD, 30)
	sb.set_content_margin_all(22)
	p.add_theme_stylebox_override("panel", sb)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	p.add_child(v)
	return [p, v]


func _screen(separation := 18) -> VBoxContainer:
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 28)
	var inset := _safe_insets()
	margin.add_theme_constant_override("margin_top", int(maxf(64.0, inset.x + 22.0)))
	margin.add_theme_constant_override("margin_bottom", int(maxf(34.0, inset.y + 16.0)))
	margin.visible = false
	add_child(margin)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", separation)
	margin.add_child(v)
	return v


## Space taken by camera cut-outs / gesture bars, in UI units: (top, bottom).
func _safe_insets() -> Vector2:
	var screen := DisplayServer.screen_get_size()
	if not OS.has_feature("mobile") or screen.y <= 0:
		return Vector2.ZERO
	var safe := DisplayServer.get_display_safe_area()
	var k := get_viewport_rect().size.y / float(screen.y)
	return Vector2(safe.position.y * k, maxf(0.0, screen.y - safe.end.y) * k)


func _top_bar(title: String, back: Callable, right: Control = null) -> HBoxContainer:
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 14)
	top.add_child(_icon_button("back", back))
	var t := _label(title, 52, ACCENT_INK, true)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(t)
	if right:
		top.add_child(right)
	else:
		var gap := Control.new()
		gap.custom_minimum_size = Vector2(84, 0)
		top.add_child(gap)
	return top


# ================================================================ navigation

func _go(screen: Control, animate := true) -> void:
	if screen != game and is_instance_valid(tutorial) and not tutorial._ended:
		tutorial._end(true)
	for s in [home, levels_screen, shop, daily_screen, settings, game]:
		s.visible = s == screen
	current = screen
	popup.visible = false
	if screen == settings and ad_privacy_btn:
		ad_privacy_btn.visible = Ads.privacy_options_required()
	_reset_frame_watch(1.5)     # screen builds and first draws are slow; don't count them
	win.visible = false
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.modulate.a = 1.0
	backdrop.queue_redraw()
	if animate and not Tokens.reduced_motion:
		# slide via both offsets (never via position: that bakes the current size into the offsets)
		screen.modulate.a = 0.0
		screen.offset_top = 40.0
		screen.offset_bottom = 40.0
		var tw := create_tween().set_parallel()
		tw.tween_property(screen, "modulate:a", 1.0, 0.22)
		Tokens.settle(tw.tween_property(screen, "offset_top", 0.0, 0.34))
		Tokens.settle(tw.tween_property(screen, "offset_bottom", 0.0, 0.34))


func _go_home() -> void:
	running = false
	Sfx.set_intensity(0.0)
	_refresh_home()
	_go(home)


func _char() -> Dictionary:
	return Characters.get_info(selected)


func _apply_character() -> void:
	board.cat_tex = Characters.icon(selected)
	board.queue_redraw()
	popup_icon.texture = Characters.icon(selected)
	var animal: String = _char()["animal"]
	rule_labels["color"].text = "1 %s per colour" % animal
	rule_labels["line"].text = "1 %s per row & column" % animal
	rule_labels["touch"].text = "%ss can't touch" % animal.capitalize()
	if not hud_rule_labels.is_empty():
		hud_rule_labels["color"].text = "1 %s\nper color" % animal.capitalize()
		hud_rule_labels["line"].text = "1 %s per\nrow & col" % animal.capitalize()
		hud_rule_labels["touch"].text = "%ss can't\ntouch" % animal.capitalize()
	for k in rule_icons:
		rule_icons[k].queue_redraw()
	for k in hud_rule_icons:
		hud_rule_icons[k].queue_redraw()
	stage_view.show_character(selected)
	if companion:
		companion.show_character(selected)
	win_view.show_character(selected)
	stage.queue_redraw()
	_refresh_home()


# ================================================================ home

func _build_home() -> void:
	var v := _screen(14)
	home = v.get_parent() as Control

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	top.add_child(_pill("coin", str(points), point_labels))
	top.add_child(_pill("star", "0", star_labels))
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(gap)
	top.add_child(_icon_button("?", _show_rules, BLUE))
	top.add_child(_icon_button("gear", func(): _go(settings)))
	v.add_child(top)

	var title := _label("Whisker Grid", 84, ACCENT, true)
	title.add_theme_constant_override("outline_size", 14)
	title.add_theme_color_override("font_outline_color", CARD)
	v.add_child(title)
	home_greet = _label("", 26, SOFT)
	v.add_child(home_greet)

	stage = Control.new()
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage.custom_minimum_size = Vector2(0, 380)
	stage.draw.connect(_draw_stage)
	stage.gui_input.connect(_on_stage_input)
	stage_view = CharacterView.new(selected, false, 1.16)
	stage_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage_view.acted.connect(_on_friend_acted)
	stage.add_child(stage_view)
	v.add_child(stage)

	var name_row := HBoxContainer.new()
	name_row.alignment = BoxContainer.ALIGNMENT_CENTER
	name_row.add_theme_constant_override("separation", 14)
	stage_name = _label("", 34, INK, true)
	stage_name.autowrap_mode = TextServer.AUTOWRAP_OFF
	name_row.add_child(stage_name)
	var change := _button("Change", _open_shop, PINK, 60)
	change.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	change.add_theme_font_size_override("font_size", 24)
	_style_button(change, PINK, 30)
	name_row.add_child(change)
	v.add_child(name_row)

	var play: Array = _big_button("Play", "", _on_play, ACCENT, 140, 54)
	play_title = play[1]
	play_sub = play[2]
	v.add_child(play[0])

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	var lv: Array = _home_card("Levels", "map", _open_levels, GREEN)
	levels_sub = lv[1]
	levels_icon = lv[2]
	row.add_child(lv[0])
	var d: Array = _home_card("Daily", "calendar", _open_daily, BLUE)
	daily_btn = d[0]
	daily_sub = d[1]
	daily_badge = Badge.new("NEW", GOLD)
	daily_btn.add_child(daily_badge)
	daily_btn.resized.connect(daily_badge.place_top_right)
	row.add_child(daily_btn)
	var s: Array = _home_card("Friends", "paw", _open_shop, PINK)
	shop_sub = s[1]
	friends_badge = Badge.new("NEW")
	s[0].add_child(friends_badge)
	s[0].resized.connect(friends_badge.place_top_right)
	row.add_child(s[0])
	v.add_child(row)


## Secondary home card: icon on top, title, and a live status line. Returns [button, sub, icon].
func _home_card(title: String, icon: String, cb: Callable, color: Color) -> Array:
	var b := _button("", cb, color, 150)
	_style_button(b, color, 36)
	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.offset_bottom = -6
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 0)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ic := _drawn(Vector2(0, 46), _draw_card_icon.bind(icon))
	v.add_child(ic)
	var tl := _label(title, 30, Color.WHITE, true)
	_outline(tl, color, 7)
	v.add_child(tl)
	var sub := _label("", 20, Color.WHITE)
	sub.add_theme_font_override("font", Tokens.font("num", 750))
	_outline(sub, color, 6)
	v.add_child(sub)
	b.add_child(v)
	b.accessibility_name = title
	return [b, sub, ic]


func _draw_card_icon(c: Control, kind: String) -> void:
	var ctr := c.size / 2.0
	var w := Color.WHITE
	match kind:
		"map":    # progress ring through the current world
			var frac := clampf(float((level - 1) % Worlds.SIZE) / Worlds.SIZE, 0.0, 1.0)
			if level > PuzzleGenerator.LEVEL_COUNT:
				frac = 1.0
			c.draw_arc(ctr, 19.0, 0.0, TAU, 40, Color(1, 1, 1, 0.3), 6.0, true)
			if frac > 0.0:
				c.draw_arc(ctr, 19.0, -PI / 2.0, -PI / 2.0 + TAU * frac, 40, w, 6.0, true)
			_draw_star(c, ctr, 10.0, w)
		"calendar":
			var r := Rect2(ctr - Vector2(19, 15), Vector2(38, 34))
			var sb := StyleBoxFlat.new()
			sb.set_corner_radius_all(7)
			sb.bg_color = w
			c.draw_style_box(sb, r)
			c.draw_rect(Rect2(r.position + Vector2(0, 9), Vector2(r.size.x, 3)), Color(0, 0, 0, 0.12))
			for k in [-9, 9]:
				c.draw_line(ctr + Vector2(k, -20), ctr + Vector2(k, -11), w, 5.0, true)
			var day := str(int(Time.get_date_dict_from_system().day))
			var f := Tokens.font("num", 800)
			var tw := f.get_string_size(day, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
			c.draw_string(f, ctr + Vector2(-tw / 2.0, 15), day, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, BLUE.darkened(0.15))
		"paw":
			_draw_paw(c, ctr + Vector2(0, 2), 19.0, w)


## Local time of day drives the greeting and the sky tint on the home screen.
func _time_of_day() -> String:
	var h := int(Time.get_time_dict_from_system().hour)
	if h >= 5 and h < 11:
		return "morning"
	if h >= 11 and h < 17:
		return "day"
	if h >= 17 and h < 21:
		return "evening"
	return "night"


## Home stage: tap = random reaction, drag = spin the turntable, hover/touch = the friend
## looks at your finger (eyes lead, head follows).
var _stage_down := false
var _stage_dragged := false
var _stage_from := Vector2.ZERO


func _stage_look(pos: Vector2) -> void:
	var v := (pos / stage.size) * 2.0 - Vector2.ONE
	stage_view.look_at_screen(Vector2(v.x, -v.y * 1.3 + 0.35))


func _on_stage_input(e: InputEvent) -> void:
	var mb := e as InputEventMouseButton
	var mm := e as InputEventMouseMotion
	if mb and mb.button_index == MOUSE_BUTTON_LEFT:
		if mb.pressed:
			_stage_down = true
			_stage_dragged = false
			_stage_from = mb.position
			_stage_look(mb.position)
		else:
			_stage_down = false
			stage_view.release()
			if not _stage_dragged:
				_react_friend(mb.position)
			if DisplayServer.is_touchscreen_available():
				get_tree().create_timer(1.4).timeout.connect(stage_view.stop_looking)
	elif mm:
		_stage_look(mm.position)
		if _stage_down and (_stage_dragged or mm.position.distance_to(_stage_from) > 14.0):
			_stage_dragged = true
			stage_view.drag(mm.relative.x)


func _react_friend(pos: Vector2) -> void:
	var kind := stage_view.react()
	_voice()
	Sfx.vibrate(18)
	if kind == "hearts":
		_hearts(stage.get_global_transform() * pos)


## The selected friend's voice blip, pitch-randomised so it never sounds the same twice.
func _voice(id := "", volume_db := 0.0) -> void:
	var info := Characters.get_info(id if id != "" else selected)
	Sfx.play("voice_" + str(info.get("voice", "mew")), float(info.get("pitch", 1.0)) * randf_range(0.9, 1.1), volume_db)


func _on_friend_acted(action: String) -> void:
	if action == "yawn" and current == home:
		Sfx.play("voice_yawn", randf_range(0.95, 1.05), -4.0)


## Little burst of hearts (pooled per call, freed after its lifetime).
func _hearts(global_pos: Vector2) -> void:
	var p := CPUParticles2D.new()
	p.texture = _heart_texture()
	p.position = fx.get_global_transform().affine_inverse() * global_pos
	p.one_shot = true
	p.amount = Tokens.particles(14)
	p.lifetime = 1.3
	p.explosiveness = 0.85
	p.direction = Vector2.UP
	p.spread = 55.0
	p.gravity = Vector2(0, -120)
	p.initial_velocity_min = 180.0
	p.initial_velocity_max = 380.0
	p.damping_min = 120.0
	p.damping_max = 200.0
	p.scale_amount_min = 0.35
	p.scale_amount_max = 0.7
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.7, 1.0])
	fade.colors = PackedColorArray([Color("#FF6F91"), Color("#FF8FA8"), Color(1, 0.6, 0.7, 0.0)])
	p.color_ramp = fade
	fx.add_child(p)
	p.emitting = true
	get_tree().create_timer(1.6).timeout.connect(p.queue_free)


static var _heart_tex: Texture2D


static func _heart_texture() -> Texture2D:
	if _heart_tex:
		return _heart_tex
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var u := (x + 0.5) / n * 2.6 - 1.3
			var v := 1.25 - (y + 0.5) / n * 2.6
			var f := pow(u * u + v * v - 1.0, 3.0) - u * u * v * v * v
			img.set_pixel(x, y, Color(1, 1, 1, clampf(-f * 18.0, 0.0, 1.0)))
	_heart_tex = ImageTexture.create_from_image(img)
	return _heart_tex


func _refresh_home() -> void:
	if play_sub == null:
		return
	if level > PuzzleGenerator.LEVEL_COUNT:
		play_title.text = "All done!"
		play_sub.text = "Replay any level for more stars"
	else:
		var size := PuzzleGenerator.size_for_level(level)
		play_title.text = "Play"
		play_sub.text = "Level %d   ·   %d×%d   ·   %s" % [level, size, size, Worlds.info(level)["name"]]
	var c := _char()
	stage_name.text = "%s the %s" % [c["name"], c["animal"]]
	shop_sub.text = "%d / %d friends" % [owned.size(), Characters.LIST.size()]
	var w := Worlds.index_for(level)
	levels_sub.text = ("World %d  ·  %d/%d" % [w + 1, (level - 1) % Worlds.SIZE, Worlds.SIZE]) if level <= PuzzleGenerator.LEVEL_COUNT \
		else "%d / %d stars" % [_total_stars(), PuzzleGenerator.LEVEL_COUNT * 3]
	levels_icon.queue_redraw()
	var affordable := false
	for info in Characters.LIST:
		if not owned.has(info["id"]) and points >= int(info["price"]):
			affordable = true
	friends_badge.visible = affordable
	home_greet.text = {"morning": "Good morning! Fancy a puzzle?", "day": "Hello again! Find the hidden friends.",
		"evening": "Good evening! Time to unwind.", "night": "Night owl? One more puzzle!"}[_time_of_day()]
	_update_points_labels()
	for l in star_labels:
		(l as Label).text = str(_total_stars())
	_update_daily()


func _update_daily() -> void:
	var t := Time.get_time_dict_from_system()
	var left: int = 86400 - (int(t.hour) * 3600 + int(t.minute) * 60 + int(t.second))
	var clock := "%02d:%02d:%02d" % [left / 3600, (left / 60) % 60, left % 60]
	var done := daily_history.has(_today())
	var st := DailyScreen.streak(daily_history)
	daily_badge.visible = not done
	if done:
		daily_sub.text = ("Streak %d  ·  done" % st) if st > 1 else ("Next in " + clock)
	else:
		daily_sub.text = clock + " left"


func _total_stars() -> int:
	var total := 0
	for k in stars:
		total += int(stars[k])
	return total


# ================================================================ levels map

func _build_levels() -> void:
	levels_screen = Control.new()
	levels_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	levels_screen.visible = false
	add_child(levels_screen)
	level_map = LevelMap.new()
	level_map.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	level_map.level_pressed.connect(_play_level)
	levels_screen.add_child(level_map)
	# floating top bar over the full-bleed map
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 28)
	var top_m := int(maxf(52.0, _safe_insets().x + 20.0))
	margin.add_theme_constant_override("margin_top", top_m)
	var bar := _top_bar("Levels", _go_home, _pill("star", "0", star_labels))
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(bar)
	levels_screen.add_child(margin)
	level_map.top_inset = top_m + 100.0


func _spacer(h := 0) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if h == 0:
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return c


func _open_levels() -> void:
	win.visible = false
	level_map.refresh(level, stars, owned, selected)
	_refresh_home()
	_go(levels_screen)
	await get_tree().process_frame
	# start one step back and glide to the current level, so the map feels alive
	level_map.center_on(maxi(1, level - 2), false)
	level_map.center_on(level, true)


## Kept for tests and deep links: plays a level if it's unlocked.
func _on_level_tile(lv: int) -> void:
	if lv <= level:
		_play_level(lv)


# ================================================================ shop

func _build_shop() -> void:
	shop = FriendsScreen.new(self)
	add_child(shop)
	shop.build()


func _build_daily() -> void:
	daily_screen = DailyScreen.new(self)
	add_child(daily_screen)
	daily_screen.build()


func _open_daily(stamp := false) -> void:
	daily_screen.open()
	_go(daily_screen)
	if stamp:
		daily_screen.stamp_today()


## "Larger text": every Label / Button gets its font size scaled once, right after it is created.
func _on_node_added(n: Node) -> void:
	if Tokens.text_scale != 1.0 and (n is Label or n is Button):
		_scale_text.call_deferred(n)


func _scale_text(c: Control) -> void:
	if not is_instance_valid(c) or c.has_meta("text_scaled"):
		return
	c.set_meta("text_scaled", true)
	if c.has_theme_font_size_override("font_size"):
		c.add_theme_font_size_override("font_size", roundi(c.get_theme_font_size("font_size") * Tokens.text_scale))


var _perf_t := 0.0
var _perf_frames := 0
var _perf_slow := 0


## Quality tiers: anti-aliasing, render scale, particles and the animated backdrop.
## Battery saver forces the lowest tier and caps the game at 30 fps.
func _apply_quality() -> void:
	var t := Tokens.tier()
	get_viewport().msaa_2d = Viewport.MSAA_2X if t == 2 else Viewport.MSAA_DISABLED
	Engine.max_fps = 30 if Tokens.battery_saver else 0
	get_tree().call_group("character_views", "apply_quality")
	if is_instance_valid(backdrop):
		backdrop.queue_redraw()


## If the game keeps running under ~42 fps for two 3-second windows, step the quality down
## one tier (and remember it). It never steps back up on its own.
## Starts a fresh measuring window, ignoring the next `grace` seconds (loading, screen changes,
## building the daily puzzle) so a one-off hitch never lowers the quality for good.
func _reset_frame_watch(grace := 0.0) -> void:
	_perf_t = -grace
	_perf_frames = 0
	_perf_slow = 0


func _watch_frame_rate(delta: float) -> void:
	if Tokens.battery_saver or Tokens.quality == 0 or Engine.time_scale < 1.0:
		return
	if _perf_t < 0.0:      # still in a grace period
		_perf_t = minf(_perf_t + delta, 0.0)
		return
	_perf_t += delta
	_perf_frames += 1
	if _perf_t < 3.0:
		return
	var fps := _perf_frames / _perf_t
	_perf_t = 0.0
	_perf_frames = 0
	_perf_slow = _perf_slow + 1 if fps < 42.0 else 0
	if _perf_slow >= 2:
		_perf_slow = 0
		Tokens.quality -= 1
		print("Whisker Grid: frame rate %.0f, quality lowered to tier %d" % [fps, Tokens.quality])
		_apply_quality()
		_save()


func _time_suffix() -> String:
	return "" if playing == 0 and not daily else "  ·  " + cur_label


func _start_daily() -> void:
	await _on_daily()


func _open_shop(id := "") -> void:
	shop.open(id)
	_go(shop)


func _refresh_shop() -> void:
	shop.refresh()


func _set_points_text(v: float) -> void:
	for l in point_labels:
		(l as Label).text = str(int(v))


func _update_points_labels() -> void:
	_set_points_text(points)


# ================================================================ settings

func _build_settings() -> void:
	var v := _screen(18)
	settings = v.get_parent() as Control
	v.add_child(_top_bar("Settings", _go_home))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 18)
	scroll.add_child(list)

	# --- sound
	var c1: Array = _card(10)
	c1[1].add_child(_section_title("Sound"))
	c1[1].add_child(_slider_row("Music", Sfx.music_on, Sfx.music_vol, func(on: bool):
		Sfx.set_music(on)
		_save(), func(v: float): Sfx.set_music_volume(v)))
	c1[1].add_child(_slider_row("Effects", Sfx.sfx_on, Sfx.sfx_vol, func(on: bool):
		Sfx.sfx_on = on
		Sfx.play("click")
		_save(), func(v: float):
		Sfx.sfx_vol = v
		Sfx.play("pop", 1.0, -4.0)))
	c1[1].add_child(_toggle_row("Vibration", Sfx.vibe_on, func(on: bool):
		Sfx.vibe_on = on
		Sfx.vibrate(40)
		_save()))
	list.add_child(c1[0])

	# --- gameplay & comfort
	var cg: Array = _card(10)
	cg[1].add_child(_section_title("Gameplay & comfort"))
	cg[1].add_child(_toggle_row("Auto-mark × around friends", auto_mark, func(on: bool):
		auto_mark = on
		_save()))
	cg[1].add_child(_toggle_row("Colour-blind patterns", Tokens.colorblind, func(on: bool):
		Tokens.colorblind = on
		board.queue_redraw()
		_save()))
	cg[1].add_child(_toggle_row("Reduced motion", Tokens.reduced_motion, func(on: bool):
		Tokens.reduced_motion = on
		_save()))
	cg[1].add_child(_toggle_row("Larger text", Tokens.text_scale > 1.0, func(on: bool):
		Tokens.text_scale = 1.15 if on else 1.0
		_save()
		reopen = "settings"
		get_tree().reload_current_scene.call_deferred()))
	cg[1].add_child(_toggle_row("Battery saver", Tokens.battery_saver, func(on: bool):
		Tokens.battery_saver = on
		_apply_quality()
		_save()))
	list.add_child(cg[0])

	# --- theme picker (only changes when the player taps one)
	var c2: Array = _card(14)
	c2[1].add_child(_section_title("Theme"))
	var tg := GridContainer.new()
	tg.columns = 2
	tg.add_theme_constant_override("h_separation", 14)
	tg.add_theme_constant_override("v_separation", 14)
	for tid in Pal.THEMES:
		var b := Button.new()
		b.custom_minimum_size = Vector2(0, 150)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for st in ["normal", "hover", "pressed", "focus"]:
			b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
		b.draw.connect(_draw_theme_swatch.bind(b, tid))
		b.pressed.connect(_on_theme.bind(tid))
		_juice(b)
		tg.add_child(b)
	c2[1].add_child(tg)
	list.add_child(c2[0])

	# --- more
	var c3: Array = _card(14)
	c3[1].add_child(_section_title("Help & info"))
	c3[1].add_child(_button("How to play", _show_help, BLUE, 84))
	c3[1].add_child(_button("Replay the tutorial", func(): _start_tutorial(), GREEN, 84))
	c3[1].add_child(_button("Privacy policy", func(): OS.shell_open("https://rahul-verma28.github.io/whisker-grid/privacy.html"), NEUTRAL, 84))
	ad_privacy_btn = _button("Ad privacy choices", func(): Ads.show_privacy_options(), NEUTRAL, 84)
	ad_privacy_btn.visible = false     # shown only where the law requires it (see _go)
	c3[1].add_child(ad_privacy_btn)
	c3[1].add_child(_button("Reset progress", _confirm_reset, RED.lerp(NEUTRAL, 0.35), 84))
	list.add_child(c3[0])
	list.add_child(_label("Whisker Grid  v%s\nMade with Godot & Blender" % ProjectSettings.get_setting("application/config/version", "1.0"), 22, SOFT))


var _knob: Texture2D


## Label · volume slider · on/off switch (the switch mutes, the slider sets the level).
func _slider_row(text: String, on: bool, vol: float, on_cb: Callable, vol_cb: Callable) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", Tokens.S3)
	var l := _label(text, 30, INK)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	l.custom_minimum_size = Vector2(120, 0)
	h.add_child(l)
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.value = vol
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.custom_minimum_size = Vector2(0, 52)
	s.tooltip_text = text + " volume"
	s.editable = on
	s.modulate.a = 1.0 if on else 0.4
	var track := StyleBoxFlat.new()
	track.bg_color = NEUTRAL.lerp(Color.WHITE, 0.35)
	track.set_corner_radius_all(9)
	track.content_margin_top = 8
	track.content_margin_bottom = 8
	var fill := track.duplicate() as StyleBoxFlat
	fill.bg_color = ACCENT
	s.add_theme_stylebox_override("slider", track)
	s.add_theme_stylebox_override("grabber_area", fill)
	s.add_theme_stylebox_override("grabber_area_highlight", fill)
	for k in ["grabber", "grabber_highlight", "grabber_disabled"]:
		s.add_theme_icon_override(k, _knob_texture())
	s.value_changed.connect(func(v: float): vol_cb.call(v))
	s.drag_ended.connect(func(_changed: bool): _save())
	h.add_child(s)
	var sw := _toggle_row("", on, func(v: bool):
		s.editable = v
		s.modulate.a = 1.0 if v else 0.4
		on_cb.call(v))
	sw.size_flags_horizontal = Control.SIZE_SHRINK_END
	h.add_child(sw)
	return h


func _knob_texture() -> Texture2D:
	if _knob:
		return _knob
	var sz := 48
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var c := Vector2(sz / 2.0, sz / 2.0 - 1.5)
	for y in sz:
		for x in sz:
			var p := Vector2(x + 0.5, y + 0.5)
			var col := Color(0.3, 0.18, 0.1, clampf(20.0 - p.distance_to(c + Vector2(0, 3)), 0.0, 1.0) * 0.2)
			var d := p.distance_to(c)
			var a := clampf(19.0 - d, 0.0, 1.0)
			if a > 0.0:
				col = col.blend(Color(ACCENT if d > 14.5 else Color.WHITE, a))
			img.set_pixel(x, y, col)
	_knob = ImageTexture.create_from_image(img)
	return _knob


func _section_title(text: String) -> Label:
	var l := _label(text, 34, INK, true)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	return l


func _toggle_row(text: String, on: bool, cb: Callable) -> Control:
	var h := HBoxContainer.new()
	var l := _label(text, 30, INK)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(l)
	var sw := Button.new()
	sw.toggle_mode = true
	sw.button_pressed = on
	sw.custom_minimum_size = Vector2(112, 64)
	for st in ["normal", "hover", "pressed", "focus", "hover_pressed"]:
		sw.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	sw.set_meta("k", 1.0 if on else 0.0)
	sw.draw.connect(_draw_switch.bind(sw))
	sw.toggled.connect(_on_switch.bind(sw, cb))
	h.add_child(sw)
	return h


func _draw_switch(sw: Button) -> void:
	var k: float = sw.get_meta("k")
	var r := Rect2(Vector2(0, 8), Vector2(sw.size.x, sw.size.y - 16))
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(int(r.size.y / 2))
	sb.bg_color = NEUTRAL.lerp(GREEN, k)
	sw.draw_style_box(sb, r)
	var x := lerpf(r.position.x + r.size.y / 2.0, r.end.x - r.size.y / 2.0, k)
	sw.draw_circle(Vector2(x, r.get_center().y + 2), r.size.y / 2.0 - 5, Color(0, 0, 0, 0.12))
	sw.draw_circle(Vector2(x, r.get_center().y), r.size.y / 2.0 - 5, Color.WHITE)


func _on_switch(pressed: bool, sw: Button, cb: Callable) -> void:
	create_tween().tween_method(_set_switch.bind(sw), float(sw.get_meta("k")), 1.0 if pressed else 0.0, 0.18)
	cb.call(pressed)


func _set_switch(v: float, sw: Button) -> void:
	sw.set_meta("k", v)
	sw.queue_redraw()


func _draw_theme_swatch(b: Button, tid: String) -> void:
	var sel := tid == theme_id
	var r := Rect2(Vector2(4, 4), b.size - Vector2(8, 8))
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(24)
	sb.corner_detail = 8
	sb.bg_color = Pal.preview(tid, "bg")
	sb.border_color = ACCENT if sel else Pal.preview(tid, "neutral")
	sb.set_border_width_all(6 if sel else 2)
	b.draw_style_box(sb, r)
	var tiles: Array = Pal.THEMES[tid]["tiles"]
	for k in 4:
		var tr := Rect2(r.position + Vector2(18 + k * 40, 20), Vector2(34, 34))
		var tsb := StyleBoxFlat.new()
		tsb.set_corner_radius_all(9)
		tsb.bg_color = Color(tiles[k])
		b.draw_style_box(tsb, tr)
	b.draw_circle(r.position + Vector2(r.size.x - 34, 37), 17, Pal.preview(tid, "accent"))
	var name: String = Pal.THEMES[tid]["name"]
	b.draw_string(font_bold, r.position + Vector2(18, r.size.y - 26), name, HORIZONTAL_ALIGNMENT_LEFT, -1, 28, Pal.preview(tid, "ink"))
	if sel:
		b.draw_string(font_body, r.position + Vector2(18, r.size.y - 62), "In use", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Pal.preview(tid, "soft"))


func _on_theme(tid: String) -> void:
	if tid == theme_id:
		return
	theme_id = tid
	_save()
	reopen = "settings"
	get_tree().reload_current_scene.call_deferred()


func _show_help() -> void:
	var a: String = _char()["animal"]
	_show_popup("How to play",
		"Hide one %s in every row, every column and every colour.\n%ss can't touch - not even diagonally.\n\nTap = X    Double-tap = %s    Drag = paint X's\n\nNo mistakes, no hints and under par time = 3 stars.\nStars earn coins, and coins unlock friends!" % [a, a.capitalize(), a],
		"Got it!", func(): popup.visible = false)


func _confirm_reset() -> void:
	_show_popup("Reset progress?", "This clears your levels, stars, points and friends. It can't be undone.",
		"Keep my progress", func(): popup.visible = false,
		"Reset", func():
			level = 1
			points = 0
			stars = {}
			owned = ["cat"]
			selected = "cat"
			daily_done = ""
			daily_history = []
			daily_times = {}
			best_streak = 0
			best_times = {}
			hints = 3
			_save()
			_apply_character()
			popup.visible = false
			_go_home())


# ================================================================ game screen

func _build_game() -> void:
	var v := _screen(Tokens.S3)
	game = v.get_parent() as Control

	# --- top bar: back · level + time · coins · rules
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", Tokens.S3)
	top.add_child(_icon_button("back", _leave_game))
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", -6)
	var lrow := HBoxContainer.new()
	lrow.add_theme_constant_override("separation", Tokens.S2)
	level_title = _label("Level", 30, SOFT, true)
	level_title.autowrap_mode = TextServer.AUTOWRAP_OFF
	level_value = _label("1", 44, INK, true)
	level_value.autowrap_mode = TextServer.AUTOWRAP_OFF
	lrow.add_child(level_title)
	lrow.add_child(level_value)
	lv.add_child(lrow)
	time_label = _label("0:00", 26, SOFT, true)
	time_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	time_label.add_theme_font_override("font", Tokens.font("num", 800))
	time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	lv.add_child(time_label)
	top.add_child(lv)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(gap)
	coin_pill = _pill("coin", str(points), point_labels)
	coin_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(coin_pill)
	top.add_child(_icon_button("?", _show_rules, BLUE))
	v.add_child(top)

	# --- hearts pill (compact, centered above the rules strip)
	var hp := PanelContainer.new()
	var hsb := Tokens.box(CARD, Tokens.R_PILL, 1, 8)
	hsb.content_margin_left = 22
	hsb.content_margin_right = 22
	hp.add_theme_stylebox_override("panel", hsb)
	hp.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	hearts = _drawn(Vector2(168, 34), _draw_hearts)
	hp.add_child(hearts)
	v.add_child(hp)

	# --- small compact instructions card (matches reference layout; no talking cat bubble)
	var rules_card := PanelContainer.new()
	var rcsb := Tokens.box(CARD, Tokens.R_LG, 1, Tokens.S3)
	rules_card.add_theme_stylebox_override("panel", rcsb)
	var rcv := VBoxContainer.new()
	rcv.add_theme_constant_override("separation", 6)
	var rrow := HBoxContainer.new()
	rrow.add_theme_constant_override("separation", Tokens.S2)
	for kind in ["color", "line", "touch"]:
		var chip := PanelContainer.new()
		var csb := StyleBoxFlat.new()
		csb.bg_color = BG
		csb.set_corner_radius_all(Tokens.R_MD)
		csb.set_content_margin_all(8)
		chip.add_theme_stylebox_override("panel", csb)
		chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var ch := HBoxContainer.new()
		ch.add_theme_constant_override("separation", 8)
		ch.alignment = BoxContainer.ALIGNMENT_CENTER
		var icon := _drawn(Vector2(54, 54), _draw_rule_icon.bind(kind))
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		ch.add_child(icon)
		var l := _label("", 19, INK, true)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		ch.add_child(l)
		chip.add_child(ch)
		rrow.add_child(chip)
		hud_rule_icons[kind] = icon
		hud_rule_labels[kind] = l
	rcv.add_child(rrow)
	var ctrl_hint := _label("Tap = ×   ·   Double-tap = place   ·   Drag = cross many", 18, SOFT)
	rcv.add_child(ctrl_hint)
	rules_card.add_child(rcv)
	v.add_child(rules_card)

	# --- temporary hint banner (hidden during normal play; shown only when Hint is tapped)
	hint_banner = PanelContainer.new()
	var hbsb := Tokens.box(CARD, Tokens.R_MD, 1, Tokens.S3)
	hbsb.border_color = GOLD
	hbsb.set_border_width_all(3)
	hint_banner.add_theme_stylebox_override("panel", hbsb)
	hint_banner.visible = false
	hint_banner_label = _label("", 22, INK, true)
	hint_banner.add_child(hint_banner_label)
	v.add_child(hint_banner)

	# --- region chips: a swatch per colour that turns into a friend face when solved
	heads = _drawn(Vector2(0, 56), _draw_heads)
	v.add_child(heads)

	board = Board.new()
	board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	board.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	board.changed.connect(_refresh_hud)
	board.cat_placed.connect(_on_cat_placed)
	board.solved.connect(_on_solved)
	board.tapped.connect(_on_board_tapped)
	v.add_child(board)

	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", Tokens.S3)
	undo_btn = _glyph_button("undo", board.undo, BLUE)
	bottom.add_child(undo_btn)
	redo_btn = _glyph_button("redo", board.redo, BLUE)
	bottom.add_child(redo_btn)
	erase_btn = _glyph_button("erase", _on_clear_x, NEUTRAL)
	bottom.add_child(erase_btn)
	hint_button = _glyph_button("bulb", _on_hint, GREEN)
	bottom.add_child(hint_button)
	v.add_child(bottom)

	_build_rules_sheet()


## Rules live in a "?" sheet instead of permanently taking space on the HUD.
func _build_rules_sheet() -> void:
	rules_sheet = BottomSheet.new("How to play")
	rules_sheet.keep = true
	for kind in ["color", "line", "touch"]:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", Tokens.S4)
		var icon := _drawn(Vector2(84, 84), _draw_rule_icon.bind(kind))
		h.add_child(icon)
		var l := _label("", Tokens.T_LABEL - 2, INK, true)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(l)
		rules_sheet.body.add_child(h)
		rule_icons[kind] = icon
		rule_labels[kind] = l
	var how := _label("Tap a cell for ×   ·   Double-tap to place a friend\nDrag to mark many   ·   Pinch to zoom big boards", Tokens.T_BODY, SOFT)
	rules_sheet.body.add_child(how)
	rules_sheet.body.add_child(_button("Got it!", func(): rules_sheet.close(), ACCENT, 96))


func _show_rules() -> void:
	if rules_sheet.is_open():
		return
	rules_sheet.open(self)
	if not rules_seen:
		rules_seen = true
		_save()


## Hint explanation banner (shown only when the player taps Hint).
func _show_hint_banner(text: String, seconds := 4.0) -> void:
	if hint_banner == null:
		return
	_bubble_id += 1
	var my_id := _bubble_id
	hint_banner_label.text = text
	hint_banner.visible = true
	hint_banner.pivot_offset = hint_banner.size / 2.0
	hint_banner.scale = Vector2(0.94, 0.94)
	Tokens.pop(create_tween().tween_property(hint_banner, "scale", Vector2.ONE, Tokens.D_FAST))
	if seconds > 0.0:
		await get_tree().create_timer(seconds).timeout
		if my_id == _bubble_id and is_instance_valid(hint_banner):
			hint_banner.visible = false


## Kept as a compatibility stub for Tutorial; no idle chatter on the board.
func _say(_text: String, _seconds := 0.0) -> void:
	pass


func _on_board_tapped(idx: int) -> void:
	_look_companion_at(idx)


func _look_companion_at(idx: int) -> void:
	if companion == null:
		return
	var from := companion.get_global_rect().get_center()
	var to := board.cell_center_global(idx)
	var d := (to - from) / Vector2(360.0, 420.0)
	companion.look_at_screen(Vector2(clampf(d.x, -1.0, 1.0), clampf(-d.y, -1.0, 1.0)))


func _on_clear_x() -> void:
	board.clear_marks()
	Sfx.play("erase")


func _leave_game() -> void:
	if daily:
		_go_home()
	else:
		_open_levels()


# ================================================================ popup

func _build_popup() -> void:
	popup = ColorRect.new()
	(popup as ColorRect).color = Color(0.1, 0.07, 0.05, 0.5)
	popup.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	popup.visible = false
	add_child(popup)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	popup.add_child(center)
	var panel := PanelContainer.new()
	var pbox := _box(BG, 44)
	pbox.set_content_margin_all(40)
	panel.add_theme_stylebox_override("panel", pbox)
	panel.custom_minimum_size = Vector2(600, 0)
	center.add_child(panel)
	popup_panel = panel
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 18)
	panel.add_child(pv)
	popup_icon = TextureRect.new()
	popup_icon.custom_minimum_size = Vector2(0, 150)
	popup_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	popup_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pv.add_child(popup_icon)
	popup_title = _label("", 52, ACCENT_INK, true)
	pv.add_child(popup_title)
	popup_text = _label("", 28)
	pv.add_child(popup_text)
	popup_primary = _button("", func(): popup_actions[0].call())
	pv.add_child(popup_primary)
	popup_secondary = _button("", func(): popup_actions[1].call(), NEUTRAL, 76)
	popup_secondary.add_theme_font_size_override("font_size", 26)
	pv.add_child(popup_secondary)


func _show_popup(title: String, text: String, primary: String, action: Callable,
		secondary := "", action2 := Callable(), title_color := Color()) -> void:
	popup_title.text = title
	popup_title.add_theme_color_override("font_color", ACCENT_INK if title_color == Color() else title_color)
	popup_text.text = text
	popup_primary.text = primary
	popup_secondary.text = secondary
	popup_secondary.visible = secondary != ""
	popup_actions = [action, action2]
	popup.visible = true
	popup.modulate.a = 0.0
	create_tween().tween_property(popup, "modulate:a", 1.0, 0.18)
	popup_panel.pivot_offset = popup_panel.size / 2.0
	popup_panel.scale = Vector2(0.75, 0.75)
	create_tween().tween_property(popup_panel, "scale", Vector2.ONE, 0.4) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


# ================================================================ level complete celebration

func _build_win() -> void:
	win = ColorRect.new()
	(win as ColorRect).color = Color(0.1, 0.07, 0.05, 0.55)
	win.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	win.visible = false
	add_child(win)
	win_rays = Control.new()
	win_rays.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	win_rays.mouse_filter = Control.MOUSE_FILTER_IGNORE
	win_rays.draw.connect(_draw_rays)
	win.add_child(win_rays)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	win.add_child(center)
	var panel := PanelContainer.new()
	var pbox := _box(BG, 48)
	pbox.set_content_margin_all(34)
	pbox.content_margin_top = 10
	panel.add_theme_stylebox_override("panel", pbox)
	panel.custom_minimum_size = Vector2(620, 0)
	center.add_child(panel)
	win_panel = panel
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)
	win_view = CharacterView.new(selected, true, 1.25)
	win_view.custom_minimum_size = Vector2(0, 290)
	v.add_child(win_view)
	win_title = _label("", 64, ACCENT_INK, true)
	win_title.add_theme_constant_override("outline_size", 12)
	win_title.add_theme_color_override("font_outline_color", CARD)
	v.add_child(win_title)
	win_sub = _label("", 30, INK, true)
	v.add_child(win_sub)
	win_stars = _drawn(Vector2(0, 96), _draw_win_stars)
	v.add_child(win_stars)
	# "New best time!" ribbon, only shown on a record
	win_record = PanelContainer.new()
	var rsb := Tokens.box(GOLD, Tokens.R_PILL, 1, 6)
	rsb.content_margin_left = 22
	rsb.content_margin_right = 22
	win_record.add_theme_stylebox_override("panel", rsb)
	win_record.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	win_record.add_child(_label("New best time!", 26, Color.WHITE, true))
	v.add_child(win_record)
	var chips := HBoxContainer.new()
	chips.add_theme_constant_override("separation", 12)
	win_chip_time = _stat_chip(chips, "Time")
	win_chip_miss = _stat_chip(chips, "Mistakes")
	win_chip_best = _stat_chip(chips, "Best")
	v.add_child(chips)
	win_stats = _label("", 30, ACCENT_INK, true)
	win_stats.add_theme_font_override("font", Tokens.font("num", 800))
	v.add_child(win_stats)
	win_unlock = _label("", 22, SOFT)
	v.add_child(win_unlock)
	win_bar = _drawn(Vector2(0, 22), _draw_unlock_bar)
	v.add_child(win_bar)
	v.add_child(_spacer(4))
	win_primary = _button("Next level", func(): win_next.call(), ACCENT, 104)
	win_primary.add_theme_font_size_override("font_size", 40)
	v.add_child(win_primary)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	win_replay = _glyph_button("replay", func(): _play_level(playing), NEUTRAL, 84)
	win_replay.size_flags_stretch_ratio = 0.55
	row.add_child(win_replay)
	win_double = _glyph_button("video", _on_double, PINK, 84, "x2 coins")
	row.add_child(win_double)
	win_levels = _glyph_button("grid", _open_levels, BLUE, 84)
	win_levels.size_flags_stretch_ratio = 0.55
	row.add_child(win_levels)
	v.add_child(row)


## Small stat card on the results screen: a big number over a caption. Returns the value label.
func _stat_chip(row: HBoxContainer, caption: String) -> Label:
	var p := PanelContainer.new()
	var sb := Tokens.box(CARD, Tokens.R_MD, 0, 8)
	p.add_theme_stylebox_override("panel", sb)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", -4)
	var val := _label("", 34, INK, true)
	val.add_theme_font_override("font", Tokens.font("num", 800))
	v.add_child(val)
	var cap := _label(caption, 18, SOFT)
	val.set_meta("caption", cap)
	v.add_child(cap)
	p.add_child(v)
	row.add_child(p)
	return val


func _celebrate(title: String, sub: String, star_count: int, primary: String, next: Callable) -> void:
	win_title.text = title
	win_sub.text = sub
	win_star_count = star_count
	win_star_anim = [0.0, 0.0, 0.0]
	win_stats.text = "+0 coins"
	win_chip_time.text = _fmt_time(elapsed)
	(win_chip_time.get_meta("caption") as Label).text = "Time · par %s" % _fmt_time(cur_par)
	if star_count == 2 and over_par and mistakes + hints_used == 0:
		win_sub.text = sub + "\nUnder %s for all 3 stars!" % _fmt_time(cur_par)
	win_chip_miss.text = str(mistakes)
	var best: float = float(best_times.get(str(playing), elapsed)) if not daily else elapsed
	win_chip_best.text = _fmt_time(best)
	win_record.visible = win_is_record
	if win_is_record:
		win_record.pivot_offset = win_record.size / 2.0
		win_record.scale = Vector2.ZERO
		var rt := create_tween()
		rt.tween_interval(1.6)
		Tokens.bounce(rt.tween_property(win_record, "scale", Vector2.ONE, 0.6))
		rt.tween_callback(func(): Sfx.play("unlock", 1.3, -4.0))
	win_double.disabled = false
	win_double.set_meta("label", "x2 coins")
	win_double.queue_redraw()
	win_primary.text = primary
	win_next = next
	win_replay.visible = not daily and playing > 0
	win_levels.visible = not daily and playing > 0
	# progress towards the next friend
	win_unlock.text = ""
	win_unlock_frac = -1.0
	if win_reward.begins_with("friend:"):
		var f := Characters.get_info(win_reward.substr(7))
		win_unlock.text = "World complete! %s the %s joined your friends!" % [f["name"], f["animal"]]
	elif win_reward == "chest":
		win_unlock.text = "World complete! Treasure chest: +%d coins" % Worlds.CHEST_COINS
	elif win_reward.begins_with("streak_chest:"):
		win_unlock.text = "%s-day streak! Treasure chest: +%d coins, +1 hint" % [win_reward.get_slice(":", 1), DailyScreen.CHEST_COINS]
	elif win_reward.begins_with("streak:"):
		var n := int(win_reward.get_slice(":", 1))
		var to_chest := DailyScreen.CHEST_EVERY - n % DailyScreen.CHEST_EVERY
		win_unlock.text = "%d-day streak! %d more %s to the treasure chest." % [n, to_chest, "day" if to_chest == 1 else "days"]
	for info in Characters.LIST:
		if win_reward != "":
			break
		if not owned.has(info["id"]):
			var price: int = int(info["price"])
			win_unlock_frac = clampf(float(points) / price, 0.0, 1.0)
			win_unlock.text = ("%s the %s is ready to unlock!" % [info["name"], info["animal"]]) if points >= price \
				else ("Next friend: %s  ·  %d / %d coins" % [info["name"], points, price])
			break
	win_bar.visible = win_unlock_frac >= 0.0
	win.visible = true
	win.modulate.a = 0.0
	create_tween().tween_property(win, "modulate:a", 1.0, 0.25)
	win_panel.pivot_offset = win_panel.size / 2.0
	win_panel.scale = Vector2(0.6, 0.6)
	create_tween().tween_property(win_panel, "scale", Vector2.ONE, 0.55).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	win_view.dolly_in(0.9)
	Sfx.play("win")
	Sfx.vibrate(60)
	get_tree().create_timer(0.5).timeout.connect(func():
		Tokens.settle(create_tween()).tween_method(_show_win_coins, 0.0, float(earned), 1.0))
	get_tree().create_timer(1.9).timeout.connect(_fly_coins)
	var vp := get_viewport_rect().size
	_confetti(Vector2(vp.x * 0.2, vp.y * 0.55))
	_confetti(Vector2(vp.x * 0.8, vp.y * 0.55))
	get_tree().create_timer(0.45).timeout.connect(func(): _confetti(Vector2(vp.x * 0.5, vp.y * 0.35)))
	for k in 3:
		get_tree().create_timer(0.55 + k * 0.32).timeout.connect(_pop_star.bind(k))


func _pop_star(k: int) -> void:
	if not win.visible:
		return
	create_tween().tween_method(_set_star_anim.bind(k), 0.0, 1.0, 0.6)
	if k < win_star_count:
		get_tree().create_timer(0.27).timeout.connect(func():
			Sfx.play("star_land", 1.0 + k * 0.12)
			Sfx.vibrate(25))


func _show_win_coins(v: float) -> void:
	win_stats.text = "+%d coins" % int(round(v))


## Reward coins fly from the result card to the coin counter, then it counts up and bumps.
func _fly_coins() -> void:
	if not win.visible:
		return
	var from := win_stats.get_global_rect().get_center()
	var to := coin_pill.get_global_rect().get_center()
	var count := clampi(earned / 8, 5, 10)
	for i in count:
		var coin := _drawn(Vector2(44, 44), func(c: Control): _draw_coin(c, c.size / 2.0, 18.0))
		coin.position = fx.get_global_transform().affine_inverse() * from - Vector2(22, 22)
		coin.z_index = 20
		fx.add_child(coin)
		var ctrl := from + Vector2(randf_range(-220.0, 220.0), randf_range(-260.0, -120.0))
		var tw := create_tween()
		tw.tween_interval(i * 0.06)
		Tokens.move(tw.tween_method(_coin_path.bind(coin, from, ctrl, to), 0.0, 1.0, 0.65))
		tw.tween_callback(_coin_arrived.bind(coin, i == count - 1, i))


func _coin_path(t: float, coin: Control, a: Vector2, c: Vector2, b: Vector2) -> void:
	var p := a.lerp(c, t).lerp(c.lerp(b, t), t)          # quadratic bezier
	coin.position = fx.get_global_transform().affine_inverse() * p - coin.size / 2.0
	coin.scale = Vector2.ONE * (1.0 - 0.35 * t)


func _coin_arrived(coin: Control, last: bool, i: int) -> void:
	coin.queue_free()
	Sfx.play("coin", 1.0 + i * 0.04, -4.0)
	coin_pill.pivot_offset = coin_pill.size / 2.0
	coin_pill.scale = Vector2(1.16, 1.16)
	Tokens.pop(create_tween().tween_property(coin_pill, "scale", Vector2.ONE, 0.3))
	if last:
		_count_coins_to(points)


func _set_star_anim(t: float, k: int) -> void:
	win_star_anim[k] = t
	win_stars.queue_redraw()


# ================================================================ drawing

func _draw_backdrop() -> void:
	if current == home and not Pal.dark():
		_draw_sky()
	var step := 120.0
	var off := Vector2(fmod(bg_time * 10.0, step), fmod(bg_time * 6.0, step)) + _parallax
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(14)
	var tiles := Pal.tiles()
	var alpha := 0.09 if Pal.dark() else 0.13
	var cols := int(backdrop.size.x / step) + 2
	var rows := int(backdrop.size.y / step) + 2
	for r in range(-1, rows):
		for c in range(-1, cols):
			var k := posmod(r * 3 + c * 5, tiles.size())
			sb.bg_color = Color(tiles[k], alpha)
			var p := Vector2(c * step, r * step) + off + Vector2((r % 2) * step / 2.0, 0)
			backdrop.draw_style_box(sb, Rect2(p, Vector2(54, 54)))
	if Pal.dark():   # twinkling stars for the night theme
		for i in 40:
			var p := Vector2(fposmod(i * 197.3, backdrop.size.x), fposmod(i * 311.7, backdrop.size.y))
			var a := 0.25 + 0.25 * sin(bg_time * 1.5 + i)
			backdrop.draw_circle(p, 2.0 + (i % 3), Color(1, 1, 0.85, a))


## Soft sky tint at the top of the home screen that follows the local time of day.
func _draw_sky() -> void:
	var tint: Color = {"morning": Color("#FFD98A"), "day": Color("#BFE0FF"), "evening": Color("#FFB79C"), "night": Color("#B3AEEF")}[_time_of_day()]
	var w := backdrop.size.x
	var h := backdrop.size.y * 0.5
	backdrop.draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w, h), Vector2(0, h)]),
		PackedColorArray([Color(tint, 0.6), Color(tint, 0.6), Color(tint, 0.0), Color(tint, 0.0)]))
	if _time_of_day() == "night":
		for i in 18:
			var p := Vector2(fposmod(i * 197.3, w), fposmod(i * 89.7, h * 0.8)) + _parallax * 0.5
			backdrop.draw_circle(p, 1.5 + (i % 3), Color(1, 1, 1, 0.45 + 0.35 * sin(bg_time * 1.7 + i)))


func _draw_stage(_c: Control = null) -> void:
	var s := stage.size
	var col: Color = _char()["color"]
	var center := Vector2(s.x / 2.0, s.y * 0.52)
	var r := minf(s.x, s.y) * 0.44
	# soft spotlight disc behind the friend (the 3D view draws the real contact shadow)
	stage.draw_circle(center, r, Color(col, 0.16))
	stage.draw_circle(center, r * 0.8, Color(col, 0.16))
	stage.draw_circle(center + Vector2(0, -r * 0.08), r * 0.58, Color(1, 1, 1, 0.12))


func _draw_rays() -> void:
	var c := win_rays.size / 2.0 - Vector2(0, 230)
	var rot := bg_time * 0.25
	for k in 14:
		var a := rot + TAU * k / 14.0
		var w := 0.11
		var pts := PackedVector2Array([c, c + Vector2(cos(a - w), sin(a - w)) * 1400.0, c + Vector2(cos(a + w), sin(a + w)) * 1400.0])
		win_rays.draw_colored_polygon(pts, Color(GOLD, 0.16))


func _draw_win_stars(c: Control) -> void:
	for k in 3:
		var big := 40.0 if k == 1 else 32.0
		var p := Vector2(c.size.x / 2.0 + (k - 1) * 96, c.size.y / 2.0 + (0 if k == 1 else 10))
		_draw_star(c, p, big, NEUTRAL.lerp(BG, 0.35))
		var t: float = win_star_anim[k]
		if k < win_star_count and t > 0.0:
			# drop from above, land with a squash, settle (anticipation -> impact -> overshoot)
			var fall := clampf(t / 0.45, 0.0, 1.0)
			var y := -90.0 * pow(1.0 - fall, 2.0)
			var sq := 0.0
			if t > 0.45:
				sq = sin(clampf((t - 0.45) / 0.3, 0.0, 1.0) * PI) * exp(-(t - 0.45) * 3.0)
			c.draw_set_transform(p + Vector2(0, y + sq * 8.0), 0.0, Vector2(1.0 + 0.35 * sq, 1.0 - 0.3 * sq))
			_draw_star(c, Vector2.ZERO, big * (0.8 + 0.2 * fall), Color(GOLD, clampf(fall * 2.5, 0.0, 1.0)))
			_draw_star(c, Vector2(-big * 0.18, -big * 0.2), big * 0.26, Color(1, 1, 1, 0.55))
			c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_unlock_bar(c: Control) -> void:
	var r := Rect2(Vector2(40, 4), Vector2(c.size.x - 80, 14))
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(7)
	sb.bg_color = NEUTRAL.lerp(BG, 0.5)
	c.draw_style_box(sb, r)
	sb.bg_color = PINK
	c.draw_style_box(sb, Rect2(r.position, Vector2(maxf(14.0, r.size.x * win_unlock_frac), r.size.y)))


func _draw_lock(c: CanvasItem, ctr: Vector2, s: float, col: Color) -> void:
	c.draw_arc(ctr + Vector2(0, -s * 0.5), s * 0.75, PI, TAU, 16, col, s * 0.35, true)
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(int(s * 0.3))
	sb.bg_color = col
	c.draw_style_box(sb, Rect2(ctr + Vector2(-s, -s * 0.5), Vector2(s * 2, s * 1.5)))


func _draw_paw(c: Control, center: Vector2, r: float, col: Color) -> void:
	c.draw_circle(center + Vector2(0, r * 0.28), r * 0.48, col)
	for k in 4:
		var a := deg_to_rad(-150 + k * 40)
		c.draw_circle(center + Vector2(cos(a), sin(a)) * r * 0.62 + Vector2(0, r * 0.1), r * 0.2, col)


func _draw_star(c: CanvasItem, center: Vector2, r: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for k in 10:
		var a := -PI / 2.0 + TAU * k / 10.0
		var rr := r if k % 2 == 0 else r * 0.48
		pts.append(center + Vector2(cos(a), sin(a)) * rr)
	c.draw_colored_polygon(pts, col)


func _draw_hearts(c: Control) -> void:
	var r := 15.0
	var spacing := 52.0
	var start := c.size.x / 2.0 - spacing * (MAX_LIVES - 1) / 2.0
	for i in MAX_LIVES:
		var center := Vector2(start + i * spacing, c.size.y / 2.0)
		var col := RED if i < lives else NEUTRAL.lerp(BG, 0.4)
		var pts := PackedVector2Array()
		for k in 32:
			var t := TAU * k / 32.0
			var x := 16.0 * pow(sin(t), 3)
			var y := 13.0 * cos(t) - 5.0 * cos(2 * t) - 2.0 * cos(3 * t) - cos(4 * t)
			pts.append(center + Vector2(x, -y) * (r / 16.0))
		c.draw_colored_polygon(pts, col)


func _draw_rule_icon(c: Control, kind: String) -> void:
	var tex := Characters.icon(selected)
	var cells := 3
	var gap := 2.0
	var s := c.size.x / cells
	var tile_col := NEUTRAL.lerp(BG, 0.52)
	var x_col := Color("#C98E6B")
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(maxi(3, int(s * 0.16)))
	for r in cells:
		for k in cells:
			var rect := Rect2(Vector2(k, r) * s + Vector2(gap * 0.5, gap * 0.5), Vector2(s - gap, s - gap))
			var is_main := false
			var is_x := false
			if kind == "color":
				is_main = (r == 1 and k == 1)
				is_x = (r == 0 or (r == 1 and k == 0) or (r == 2 and k == 0))
			elif kind == "line":
				is_main = (r == 0 and k == 1)
				is_x = (r == 0 or k == 1) and not is_main
			else:
				is_main = (r == 1 and k == 1)
				is_x = not is_main
			sb.bg_color = x_col if is_x else tile_col
			c.draw_style_box(sb, rect)
			if is_main:
				c.draw_texture_rect(tex, rect.grow(2), false)
			elif is_x:
				var d := s * 0.19
				var ctr := rect.get_center()
				var lw := maxf(1.8, s * 0.11)
				c.draw_line(ctr - Vector2(d, d), ctr + Vector2(d, d), Color.WHITE, lw, true)
				c.draw_line(ctr + Vector2(-d, d), ctr + Vector2(d, -d), Color.WHITE, lw, true)


func _draw_heads(c: Control) -> void:
	if board == null or board.state.is_empty():
		return
	var tex := Characters.icon(selected)
	var n := board.n
	var d := minf(54.0, (c.size.x - 8.0 * (n - 1)) / n)
	var spacing := d + 8.0
	var start := c.size.x / 2.0 - spacing * (n - 1) / 2.0
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(int(d * 0.3))
	sb.anti_aliasing_size = 1.0
	for reg in n:
		var center := Vector2(start + reg * spacing, c.size.y / 2.0)
		var col := board.region_color(reg)
		var found := board.found_regions.has(reg)
		var k := 1.0
		if head_pop.has(reg):
			k += sin(head_pop[reg] / 0.35 * PI) * 0.35
		var r := Rect2(center - Vector2(d, d) * k / 2.0, Vector2(d, d) * k)
		sb.bg_color = Tokens.lip(col)
		c.draw_style_box(sb, Rect2(r.position + Vector2(0, 4), r.size))
		sb.bg_color = col if found else col.lerp(BG, 0.25)
		c.draw_style_box(sb, r)
		c.draw_texture_rect(board.region_pattern(reg), r.grow(-d * 0.12), false, Color(1, 1, 1, 0.3))
		if found:
			var sz := Vector2(d, d) * 1.2 * k
			c.draw_texture_rect(tex, Rect2(center - sz / 2.0 - Vector2(0, 2), sz), false)


# ================================================================ game flow

func _on_play() -> void:
	if level > PuzzleGenerator.LEVEL_COUNT:
		_open_levels()
	else:
		_play_level(level)


func _play_level(lv: int) -> void:
	daily = false
	playing = lv
	_begin(PuzzleGenerator.campaign_level(lv), lv)


## Today's puzzle: the same for everyone (seeded by the date). A few candidates are built,
## one per frame so the screen never freezes, and the one closest to the day's mood wins.
func _on_daily() -> void:
	daily = true
	var date := _today()
	var seed_value := DailyScreen.seed_for(date)
	if not daily_cache.has(date):
		var info := DailyScreen.today_info()
		var size := int(info["size"])
		var target := float(info["target"])
		Toast.show_on(fx, "Shuffling today's puzzle...", BLUE)
		await get_tree().process_frame
		var best := {}
		for k in (4 if size <= 7 else 3):
			var p := generator.generate_rated(size, seed_value + k * 7, target, 1)
			if not p.is_empty() and (best.is_empty() or absf(float(p["rating"]) - target) < absf(float(best["rating"]) - target)):
				best = p
			await get_tree().process_frame
		daily_cache[date] = best
	_reset_frame_watch(1.5)
	_begin((daily_cache[date] as Dictionary).duplicate(true), seed_value)


func _begin(puzzle: Dictionary, color_seed: int) -> void:
	_round += 1
	board.setup(puzzle, color_seed)
	var n: int = int(puzzle["size"])
	board.accessibility_name = "Puzzle board, %d by %d" % [n, n]
	board.accessibility_description = "Tap a cell to mark it with an X. Double-tap to place a friend."
	cur_rating = float(puzzle["rating"]) if puzzle.has("rating") else PuzzleGenerator.rating(PuzzleRater.rate(n, puzzle["regions"]), n)
	cur_par = PuzzleGenerator.par_seconds(n, cur_rating)
	cur_label = PuzzleGenerator.label_for(cur_rating)
	cur_spike = bool(puzzle.get("spike", false)) and not daily
	board.auto_mark = auto_mark
	streak = 0
	Sfx.set_intensity(0.0)
	if hint_banner:
		hint_banner.visible = false
	if companion:
		companion.set_mood("idle")
	lives = MAX_LIVES
	revived = false
	doubled = false
	hints_used = 0
	mistakes = 0
	earned = 0
	elapsed = 0.0
	last_find_time = 0.0
	running = true
	level_title.text = "Daily" if daily else ("Learn" if playing == 0 else "Level")
	level_value.text = _today().substr(5) if daily else ("" if playing == 0 else str(playing))
	shown_points = points
	_update_points_labels()
	time_label.text = "0:00" + _time_suffix()
	_refresh_hud()
	_go(game)
	board.pivot_offset = board.size / 2.0
	board.scale = Vector2(0.9, 0.9)
	board.modulate.a = 0.0
	var tw := create_tween().set_parallel()
	tw.tween_property(board, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(board, "modulate:a", 1.0, 0.25)


func _restart() -> void:
	if daily:
		_on_daily()
	else:
		_play_level(playing)


func _refresh_hud() -> void:
	hint_button.set_meta("badge", str(hints) if hints > 0 else "ad")
	hint_button.queue_redraw()
	if undo_btn:
		undo_btn.disabled = not board.can_undo()
		redo_btn.disabled = not board.can_redo()
		erase_btn.disabled = board.locked or not board.has_marks()
	hearts.queue_redraw()
	heads.queue_redraw()


func _on_cat_placed(idx: int, correct: bool, rule: String) -> void:
	var pos := board.cell_center_global(idx)
	_look_companion_at(idx)
	if correct:
		last_find_time = elapsed
		streak += 1
		# combo: every correct friend in a row is a semitone higher
		Sfx.play("place", Sfx.semitones(streak - 1))
		Sfx.play("shimmer", Sfx.semitones(streak - 1), -8.0)
		Sfx.set_intensity(float(board.cat_count()) / board.n)
		head_pop[board.regions[idx]] = 0.35
		if hinting:
			pass
		elif streak >= 3:
			_float_text("Combo x%d!" % streak, pos + Vector2(0, -74), ACCENT, 52)
			if companion:
				companion.play("hop")
		else:
			_float_text(PRAISE.pick_random(), pos + Vector2(0, -74), ACCENT, 48)
			if companion:
				companion.play("nod")
	elif playing == 0:      # tutorial: mistakes are free
		streak = 0
		Sfx.play("wrong")
		_float_text("Not here!", pos + Vector2(0, -50), RED, 40)
		if companion:
			companion.play("sad")
	else:
		streak = 0
		lives -= 1
		mistakes += 1
		Sfx.play("wrong")
		Sfx.play("heart_break", 1.0, -3.0)
		Sfx.vibrate(60)
		_heart_shatter(lives)
		var msg := {"touch": "Too close!", "line": "Row / column taken!", "color": "Colour taken!"}
		_float_text(msg.get(rule, "Not here!"), pos + Vector2(0, -50), RED, 40)
		if companion:
			companion.play("sad")
		var tw := create_tween()
		tw.tween_property(hearts, "position:x", hearts.position.x + 10, 0.05)
		tw.tween_property(hearts, "position:x", hearts.position.x - 10, 0.08)
		tw.tween_property(hearts, "position:x", hearts.position.x, 0.05)
		if lives <= 0:
			running = false
			board.locked = true
			await get_tree().create_timer(0.7).timeout
			Sfx.play("lose")
			if not revived:
				_show_popup("Out of hearts", "Watch a short video to get 1 heart\nand keep your progress.", "Keep going (+1 heart)",
					_revive, "Start over", _restart, RED)
			else:
				_show_popup("Out of hearts", "Those friends are good at hiding.\nHave another go!", "Try again", _restart,
					"Home" if daily else "Levels", _go_home if daily else _open_levels, RED)
	_refresh_hud()


## The lost heart breaks into shards.
func _heart_shatter(index: int) -> void:
	var spacing := 52.0
	var start := hearts.size.x / 2.0 - spacing * (MAX_LIVES - 1) / 2.0
	var at := hearts.get_global_transform() * Vector2(start + clampi(index, 0, MAX_LIVES - 1) * spacing, hearts.size.y / 2.0)
	var p := CPUParticles2D.new()
	p.position = fx.get_global_transform().affine_inverse() * at
	p.one_shot = true
	p.amount = Tokens.particles(14)
	p.lifetime = 0.8
	p.explosiveness = 1.0
	p.direction = Vector2.UP
	p.spread = 120.0
	p.gravity = Vector2(0, 900)
	p.initial_velocity_min = 140.0
	p.initial_velocity_max = 320.0
	p.angular_velocity_min = -500.0
	p.angular_velocity_max = 500.0
	p.scale_amount_min = 5.0
	p.scale_amount_max = 9.0
	p.color = RED
	fx.add_child(p)
	p.emitting = true
	get_tree().create_timer(1.0).timeout.connect(p.queue_free)


func _on_hint() -> void:
	if board.locked:
		return
	if hints > 0:
		hints -= 1
		_save()
		_give_hint()
		return
	_show_popup("Need a hint?", "Watch a short video for a free hint,\nor spend %d coins." % HINT_COST,
		"Watch video", _hint_from_video,
		("Use %d coins" % HINT_COST) if points >= HINT_COST else "Not now", _hint_from_coins)


func _hint_from_video() -> void:
	popup.visible = false
	if await Ads.rewarded("hint"):
		_give_hint()


func _hint_from_coins() -> void:
	popup.visible = false
	if points < HINT_COST:
		return
	_add_points(-HINT_COST, false)
	_give_hint()


## Hints teach: the companion explains the deduction and points at the cell first.
func _give_hint() -> void:
	hints_used += 1
	var h := HintCoach.find(board)
	var idx: int = h["idx"]
	Sfx.play("hint")
	var group: Array = h.get("group", [])
	board.show_hint(idx, group)
	_look_companion_at(idx)
	if companion:
		companion.play("wave")
	var long_hint := str(h["text"]).length() > 70
	_show_hint_banner(h["text"], 5.0 if long_hint else 3.5)
	_refresh_hud()
	var my_round := _round
	await get_tree().create_timer(2.6 if long_hint else 1.3).timeout
	if my_round != _round or current != game:     # the player left or started another puzzle
		return
	board.clear_hint()
	if board.locked or board.state[idx] == Board.CAT:
		return
	hinting = true
	board.try_cat(idx)
	hinting = false
	_refresh_hud()


func _revive() -> void:
	popup.visible = false
	if await Ads.rewarded("revive"):
		revived = true
		lives = 1
		board.locked = false
		running = true
		Sfx.play("unlock")
		_refresh_hud()
	else:   # no video: fall back to the normal out-of-hearts choice
		revived = true
		_show_popup("Out of hearts", "Those friends are good at hiding.
Have another go!", "Try again", _restart,
			"Home" if daily else "Levels", _go_home if daily else _open_levels, RED)


func _add_points(pts: int, count_earned := true, animate := true) -> void:
	points = maxi(0, points + pts)
	if count_earned:
		earned += pts
	if animate:
		_count_coins_to(points)
	_save()


func _count_coins_to(value: int) -> void:
	Tokens.settle(create_tween()).tween_method(_set_points_text, shown_points, float(value), 0.6)
	shown_points = value


func _on_solved() -> void:
	var my_round := _round
	running = false
	Sfx.set_intensity(1.0)
	if hint_banner:
		hint_banner.visible = false
	if companion:
		companion.play("celebrate")
	# slow-motion beat on the final friend, then back to normal speed
	Engine.time_scale = 1.0 if Tokens.reduced_motion else 0.3
	await get_tree().create_timer(0.4, true, false, true).timeout
	Engine.time_scale = 1.0
	var penalty := mistakes + hints_used
	var got := 3 if penalty == 0 else (2 if penalty <= 2 else 1)
	over_par = playing != 0 and elapsed > cur_par
	if got == 3 and over_par:
		got = 2
	win_is_record = false
	win_reward = ""
	if playing == 0 and not daily:     # end of the tutorial
		tutorial_done = true
		_add_points(50, true, false)
		_save()
		await get_tree().create_timer(1.1).timeout
		if my_round != _round or current != game:
			return
		_celebrate("You're ready!", "Tutorial complete  ·  welcome gift", 3, "Play level 1", _play_level.bind(1))
		return
	if not daily:
		var prev := float(best_times.get(str(playing), 0.0))
		win_is_record = prev > 0.0 and elapsed < prev - 0.5
		if prev <= 0.0 or elapsed < prev:
			best_times[str(playing)] = elapsed
	if daily:
		level_reward = 60 + got * 10
		_add_points(level_reward, true, false)
		daily_done = _today()
		if not daily_history.has(daily_done):
			daily_history.append(daily_done)
			if daily_history.size() > 800:
				daily_history = daily_history.slice(-800)
		daily_times[daily_done] = elapsed
		var st := DailyScreen.streak(daily_history)
		best_streak = maxi(best_streak, st)
		win_reward = "streak:%d" % st
		if st % DailyScreen.CHEST_EVERY == 0:
			_add_points(DailyScreen.CHEST_COINS, true, false)
			hints = mini(hints + 1, 9)
			win_reward = "streak_chest:%d" % st
		_save()
		await get_tree().create_timer(1.1).timeout
		if my_round != _round or current != game:
			return
		_celebrate("Daily done!", "%s's puzzle  ·  %s" % [DailyScreen.today_info()["day"], DailyScreen.today_info()["theme"]],
			got, "Calendar", _open_daily.bind(true))
		return
	var first := playing >= level
	level_reward = (20 + got * 10) if first else (5 + got * 5)
	_add_points(level_reward, true, false)
	if first and Worlds.is_world_end(playing):
		# the end of a world: its friend joins you, or a coin chest if you already have it
		var f: String = Worlds.info(playing)["friend"]
		if f != "" and not owned.has(f):
			owned.append(f)
			win_reward = "friend:" + f
		else:
			_add_points(Worlds.CHEST_COINS, true, false)
			win_reward = "chest"
	Ads.level_completed()
	stars[str(playing)] = maxi(got, int(stars.get(str(playing), 0)))
	if first:
		level = playing + 1
	_save()
	await get_tree().create_timer(1.1).timeout
	if my_round != _round or current != game:
		return
	if win_reward.begins_with("friend:"):
		await shop.reveal(win_reward.substr(7))
	if playing >= PuzzleGenerator.LEVEL_COUNT:
		_celebrate("Champion!", "You beat all 100 levels!", got, "Levels", _open_levels)
	else:
		_celebrate(_char()["win"], "Level %d complete" % playing, got, "Next level", _next_level)


## Next level, with a break ad only when the frequency rules allow it.
func _next_level() -> void:
	win.visible = false
	await Ads.maybe_interstitial(playing + 1)
	_play_level(playing + 1)


func _on_double() -> void:
	if doubled:
		return
	if await Ads.rewarded("double"):
		doubled = true
		_add_points(level_reward)
		win_stats.text = "+%d coins  (doubled!)" % earned
		win_double.disabled = true
		win_double.set_meta("label", "Doubled")
		win_double.queue_redraw()
		Sfx.play("unlock")
		_confetti(win_double.get_global_rect().get_center())


func _float_text(text: String, global_pos: Vector2, color: Color, font_size: int) -> void:
	var l := _label(text, font_size, color, true)
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	l.add_theme_constant_override("outline_size", 12)
	l.add_theme_color_override("font_outline_color", CARD)
	fx.add_child(l)
	l.reset_size()
	var local := fx.get_global_transform().affine_inverse() * global_pos
	l.position = local - l.size / 2.0
	l.position.x = clampf(l.position.x, 8.0, maxf(8.0, fx.size.x - l.size.x - 8.0))
	l.pivot_offset = l.size / 2.0
	l.scale = Vector2(0.6, 0.6)
	var tw := create_tween().set_parallel()
	tw.tween_property(l, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "position:y", l.position.y - 90.0, 1.1).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, 0.4).set_delay(0.7)
	tw.chain().tween_callback(l.queue_free)


func _confetti(global_pos: Vector2) -> void:
	var p := CPUParticles2D.new()
	p.position = fx.get_global_transform().affine_inverse() * global_pos
	p.one_shot = true
	p.amount = Tokens.particles(90)
	p.lifetime = 1.8
	p.explosiveness = 0.95
	p.direction = Vector2.UP
	p.spread = 65.0
	p.initial_velocity_min = 500.0
	p.initial_velocity_max = 950.0
	p.gravity = Vector2(0, 1100)
	p.angular_velocity_min = -400.0
	p.angular_velocity_max = 400.0
	p.scale_amount_min = 7.0
	p.scale_amount_max = 14.0
	var tiles := Pal.tiles()
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.2, 0.4, 0.6, 0.8, 1.0])
	grad.colors = PackedColorArray([tiles[0], tiles[2], tiles[3], tiles[1], tiles[4], GOLD])
	p.color_initial_ramp = grad
	fx.add_child(p)
	p.emitting = true
	get_tree().create_timer(2.2).timeout.connect(p.queue_free)


# ================================================================ helpers

func _today() -> String:
	var d := Time.get_date_dict_from_system()
	return "%04d-%02d-%02d" % [d.year, d.month, d.day]


func _fmt_time(t: float) -> String:
	var s := int(t)
	return "%d:%02d" % [s / 60, s % 60]


func _load() -> void:
	Tokens.quality = 1 if OS.has_feature("web") else 2
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		level = int(cfg.get_value("progress", "level", 1))
		points = int(cfg.get_value("progress", "score", 0))
		stars = cfg.get_value("progress", "stars", {})
		daily_done = str(cfg.get_value("progress", "daily_done", ""))
		daily_history = cfg.get_value("progress", "daily_history", [])
		daily_times = cfg.get_value("progress", "daily_times", {})
		best_streak = int(cfg.get_value("progress", "best_streak", 0))
		owned = cfg.get_value("progress", "owned", ["cat"])
		selected = str(cfg.get_value("progress", "selected", "cat"))
		theme_id = str(cfg.get_value("settings", "theme", "cream"))
		hints = int(cfg.get_value("progress", "hints", 3))
		var settings_ver := int(cfg.get_value("settings", "version", 1))
		auto_mark = false if settings_ver < 2 else bool(cfg.get_value("settings", "auto_mark", false))
		Sfx.music_vol = float(cfg.get_value("settings", "music_vol", 1.0))
		Sfx.sfx_vol = float(cfg.get_value("settings", "sfx_vol", 1.0))
		Tokens.colorblind = bool(cfg.get_value("settings", "colorblind", false))
		Tokens.reduced_motion = bool(cfg.get_value("settings", "reduced_motion", false))
		Tokens.battery_saver = bool(cfg.get_value("settings", "battery_saver", false))
		Tokens.text_scale = 1.15 if bool(cfg.get_value("settings", "large_text", false)) else 1.0
		Tokens.quality = clampi(int(cfg.get_value("settings", "quality", 1 if OS.has_feature("web") else 2)), 0, 2)
		rules_seen = bool(cfg.get_value("settings", "rules_seen", false))
		tutorial_done = bool(cfg.get_value("settings", "tutorial_done", false))
		best_times = cfg.get_value("progress", "best_times", {})
		gift_date = str(cfg.get_value("progress", "gift_date", ""))
		Sfx.music_on = bool(cfg.get_value("settings", "music", true))
		Sfx.sfx_on = bool(cfg.get_value("settings", "sfx", true))
		Sfx.vibe_on = bool(cfg.get_value("settings", "vibration", true))
	level = clampi(level, 1, PuzzleGenerator.LEVEL_COUNT + 1)
	if daily_done != "" and not daily_history.has(daily_done):     # saves from before the calendar
		daily_history.append(daily_done)
		best_streak = maxi(best_streak, 1)
	if level > 1:
		tutorial_done = true      # players from before the tutorial existed skip it
	if not owned.has(selected):
		selected = "cat"


func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("progress", "level", level)
	cfg.set_value("progress", "score", points)
	cfg.set_value("progress", "stars", stars)
	cfg.set_value("progress", "daily_done", daily_done)
	cfg.set_value("progress", "daily_history", daily_history)
	cfg.set_value("progress", "daily_times", daily_times)
	cfg.set_value("progress", "best_streak", best_streak)
	cfg.set_value("progress", "owned", owned)
	cfg.set_value("progress", "selected", selected)
	cfg.set_value("progress", "hints", hints)
	cfg.set_value("progress", "gift_date", gift_date)
	cfg.set_value("settings", "version", 2)
	cfg.set_value("settings", "theme", theme_id)
	cfg.set_value("settings", "auto_mark", auto_mark)
	cfg.set_value("settings", "music_vol", Sfx.music_vol)
	cfg.set_value("settings", "sfx_vol", Sfx.sfx_vol)
	cfg.set_value("settings", "colorblind", Tokens.colorblind)
	cfg.set_value("settings", "reduced_motion", Tokens.reduced_motion)
	cfg.set_value("settings", "battery_saver", Tokens.battery_saver)
	cfg.set_value("settings", "large_text", Tokens.text_scale > 1.0)
	cfg.set_value("settings", "quality", Tokens.quality)
	cfg.set_value("settings", "rules_seen", rules_seen)
	cfg.set_value("settings", "tutorial_done", tutorial_done)
	cfg.set_value("progress", "best_times", best_times)
	cfg.set_value("settings", "music", Sfx.music_on)
	cfg.set_value("settings", "sfx", Sfx.sfx_on)
	cfg.set_value("settings", "vibration", Sfx.vibe_on)
	cfg.save(SAVE_PATH)
